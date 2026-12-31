#!/bin/sh
# Compares the pinned digests of the Wolf stack (wolf, wolf-ui, retroarch,
# es-de, wolf-den) with the current digest of each tag on GHCR, and the age of
# the RetroArch cores pinned to a nightly, and alerts via Healthchecks when a
# digest changed or a core is older than CORE_MAX_DAYS. Updates nothing: the
# pins are deliberate and bumping them requires the tests in
# docs/services/wolf/updating.md.
# The "wolf-image-check" check is declared in terraform/healthchecks; this
# script only pings it, through HC_PING_URL from the DAG. It used to create
# the check itself over the API on every run, which silently reverted whatever
# Terraform had applied. DRY_RUN=1 only compares and prints, without
# contacting Healthchecks.
set -eu

REPO_DIR="${REPO_DIR:-/opt/homelab}"
PING_URL="${HC_PING_URL:-}"
DRY_RUN="${DRY_RUN:-0}"
CORE_MAX_DAYS="${CORE_MAX_DAYS:-90}"
ACCEPT="application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"

on_exit() {
  status=$?
  if [ "$status" -ne 0 ] && [ -n "$PING_URL" ]; then
    curl -fsS -m 10 -o /dev/null --data-raw "error checking images (see the DAG log)" "$PING_URL/fail" || true
  fi
}
trap on_exit EXIT

if [ "$DRY_RUN" != "1" ] && [ -z "$PING_URL" ]; then
  echo "Error: HC_PING_URL is not set (see the wolf-image-check DAG)"
  exit 1
fi

updates=""
# image name | tracked tag | file where the digest is pinned
while read -r name tag file; do
  [ -z "$name" ] && continue
  pinned="$(grep -oE "games-on-whales/${name}@sha256:[0-9a-f]{64}" "$REPO_DIR/$file" | head -1 | sed 's/.*@//')"
  token="$(curl -fsS "https://ghcr.io/token?service=ghcr.io&scope=repository:games-on-whales/${name}:pull" | jq -r .token)"
  latest="$(curl -fsSI -H "Authorization: Bearer $token" -H "Accept: $ACCEPT" \
    "https://ghcr.io/v2/games-on-whales/${name}/manifests/${tag}" \
    | tr -d '\r' | awk -F': ' 'tolower($1)=="docker-content-digest"{print $2}')"
  if [ -z "$pinned" ] || [ -z "$latest" ]; then
    echo "Error: could not resolve the digest of ${name}:${tag} (pinned='${pinned}', current='${latest}')"
    exit 1
  fi
  if [ "$pinned" = "$latest" ]; then
    echo "ok: ${name}:${tag} up to date"
  else
    echo "NEW: ${name}:${tag} pinned=${pinned} current=${latest}"
    updates="$updates ${name}:${tag}"
  fi
done <<EOF
wolf stable docker/services/media-player/wolf/wolf.yaml
wolf-ui main scripts/setup/setup-wolf-config.sh
retroarch fedora scripts/setup/setup-wolf-config.sh
es-de fedora scripts/setup/setup-wolf-config.sh
wolf-den stable docker/services/media-player/wolf-den/wolf-den.yaml
EOF

# By age, not by "is there a newer one": the buildbot has a new nightly daily.
cores="$(grep -oE '[a-z0-9_]+_libretro-nightly-[0-9]{4}-[0-9]{2}-[0-9]{2}' "$REPO_DIR/scripts/setup/setup-wolf-retroarch.sh" | sort -u)"
if [ -z "$cores" ]; then
  echo "Error: no nightly core found in setup-wolf-retroarch.sh"
  exit 1
fi
for pin in $cores; do
  core="${pin%%_libretro*}"
  day="${pin##*nightly-}"
  age=$(( ($(date +%s) - $(date -d "$day" +%s)) / 86400 ))
  if [ "$age" -gt "$CORE_MAX_DAYS" ]; then
    echo "OLD: core ${core} is from ${day} (${age} days)"
    updates="$updates core-${core}(${age}d)"
  else
    echo "ok: core ${core} is from ${day} (${age} days)"
  fi
done

[ "$DRY_RUN" = "1" ] && exit 0

if [ -n "$updates" ]; then
  curl -fsS -m 10 -o /dev/null --data-raw "Updates for Wolf (docs/services/wolf/updating.md, test before and after):$updates" "$PING_URL/fail"
else
  curl -fsS -m 10 -o /dev/null "$PING_URL"
fi
