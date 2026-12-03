#!/bin/sh
# Weekly off-site copy of one host's Restic repository to Cloudflare R2
# (bucket homelab-backup, terraform/cloudflare/r2-backup.tf).
#
# The NAS repository (/repo) stays the primary. This copies its latest
# snapshot of <host-tag> to the bucket and applies the off-site retention, so
# a fire, theft or ransomware that takes the NAS and the hosts together still
# leaves a copy. It opens with the same RESTIC_PASSWORD, which therefore has
# to live outside the house too (docs/operations/backup.md).
#
# Size guard: R2 bills per GB stored. Nothing is copied while the source
# repository is above OFFSITE_MAX_GB, and the run fails if the off-site one is
# still above it after prune, so growth stops at a Healthchecks alert, never
# at an invoice.
#
# Usage: ENV_FILE=<host .env> [OFFSITE_MAX_GB=40] offsite-copy.sh <host-tag>
set -eu
HOST_TAG="${1:?usage: offsite-copy.sh <host-tag>}"
MAX_GB="${OFFSITE_MAX_GB:-40}"
SOURCE_REPO="${SOURCE_REPO:-/repo}"
# shellcheck source=offsite-env.sh
. "$(dirname "$0")/offsite-env.sh"

# Bytes of the blobs the snapshots reference, rounded up to whole GB.
size_gb() {
  restic -r "$1" stats --mode raw-data --json \
    | sed -n 's/.*"total_size":\([0-9]*\).*/\1/p' \
    | awk '{ printf "%d", ($1 + 1073741823) / 1073741824 }'
}

src=$(size_gb "$SOURCE_REPO")
echo "== source $SOURCE_REPO: ${src} GB (limit ${MAX_GB} GB)"
if [ "$src" -gt "$MAX_GB" ]; then
  echo "offsite-copy $HOST_TAG: source repository is ${src} GB, above OFFSITE_MAX_GB=${MAX_GB}; nothing copied; result FAIL"
  exit 1
fi

export RESTIC_REPOSITORY="$OFFSITE_REPO"
export RESTIC_FROM_PASSWORD="$RESTIC_PASSWORD"
# Same chunker parameters as the source, or every copied blob would be cut
# differently and nothing would deduplicate between the two.
if ! restic cat config >/dev/null 2>&1; then
  echo "== first run: initializing the off-site repository"
  restic init --from-repo "$SOURCE_REPO" --copy-chunker-params
fi

echo "== copy the latest '$HOST_TAG' snapshot"
restic copy --from-repo "$SOURCE_REPO" --host "$HOST_TAG" latest

echo "== off-site retention"
restic forget --host "$HOST_TAG" --keep-weekly 8 --keep-monthly 6 --prune

dst=$(size_gb "$OFFSITE_REPO")
if [ "$dst" -gt "$MAX_GB" ]; then
  echo "offsite-copy $HOST_TAG: off-site repository is ${dst} GB after prune, above OFFSITE_MAX_GB=${MAX_GB}; result FAIL"
  exit 1
fi
echo "offsite-copy $HOST_TAG: source ${src} GB, off-site ${dst} GB, limit ${MAX_GB} GB; result OK"
