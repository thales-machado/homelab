#!/bin/sh
# Monthly restore test of one host's Restic repository.
#
# Proves what Healthchecks on the backup DAGs cannot: that the data comes back.
#   1. Repository integrity: `restic check --read-data-subset=M/12` (M = month),
#      so the whole repository is read once a year, 1/12 at a time over CIFS.
#   2. Restore: the db-backup/ folders from the latest snapshot of this host.
#   3. Usable: newest SQLite snapshot per database passes PRAGMA integrity_check
#      and has tables; newest Postgres dump per database is readable by
#      pg_restore --list; newest OpenBao raft snapshot unpacks and matches its
#      own SHA256SUMS.
#   4. Fresh: the newest restored dump is younger than MAX_AGE_H hours, which
#      catches "Restic ran but copied a dump that stopped being refreshed".
#
# Runs in postgres:17-alpine (the postgres-backup runner image): pg_restore must
# be the same major as or newer than the pg_dump that wrote the dumps.
#
# With --offsite it tests the weekly copy in Cloudflare R2 instead
# (scripts/backup/offsite-copy.sh): credentials from ENV_FILE, and a freshness
# limit that allows for the week between copies. The check subset is read over
# the internet, which R2 does not bill.
#
# Usage: restore-test.sh <host-tag>
#        ENV_FILE=<host .env> restore-test.sh <host-tag> --offsite
set -eu
HOST_TAG="${1:?usage: restore-test.sh <host-tag> [--offsite]}"
WHERE=""
if [ "${2:-}" = "--offsite" ]; then
  # shellcheck source=offsite-env.sh
  . "$(dirname "$0")/offsite-env.sh"
  export RESTIC_REPOSITORY="$OFFSITE_REPO"
  MAX_AGE_H="${MAX_AGE_H:-200}"
  WHERE=" (off-site)"
else
  export RESTIC_REPOSITORY="/repo"
  MAX_AGE_H="${MAX_AGE_H:-26}"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

MONTH="$(date +%m | sed 's/^0//')"
echo "== 1/4 restic check, data subset ${MONTH}/12"
restic check --read-data-subset="${MONTH}/12" || fail "restic check"

echo "== 2/4 restore db-backup/ from the latest '${HOST_TAG}' snapshot"
SNAP="$(restic snapshots latest --host "$HOST_TAG" --compact | awk 'NR==3 {print $1, $2, $3}')"
echo "snapshot: ${SNAP:-none}"
[ -n "$SNAP" ] || { fail "no snapshot for host ${HOST_TAG}"; exit 1; }
restic restore latest --host "$HOST_TAG" --target "$WORK" --include '/source/opt/apps/*/db-backup' >/dev/null \
  || fail "restic restore"

echo "== 3/4 validate the newest file of each database"
newest_per_db() {
  # $1 = extension. Prints the newest file for each <name>-YYYYmmdd-HHMMSS.<ext> prefix.
  find "$WORK" -path '*/db-backup/*' -name "*.$1" | sort -r | awk -v ext="$1" '{
    base = $0; sub("-[0-9]{8}-[0-9]{6}\\." ext "$", "", base)
    if (!(base in seen)) { seen[base] = 1; print }
  }'
}

SQLITE_OK=0; DUMP_OK=0
for f in $(newest_per_db sqlite3); do
  check="$(sqlite3 "$f" 'PRAGMA integrity_check;' 2>&1)"
  tables="$(sqlite3 "$f" "SELECT count(*) FROM sqlite_master WHERE type='table';" 2>&1)"
  if [ "$check" = "ok" ] && [ "${tables:-0}" -gt 0 ] 2>/dev/null; then
    SQLITE_OK=$((SQLITE_OK + 1))
  else
    fail "sqlite ${f#"$WORK"}: integrity=${check} tables=${tables}"
  fi
done
for f in $(newest_per_db dump); do
  entries="$(pg_restore --list "$f" 2>/dev/null | grep -c 'TABLE DATA' || true)"
  if [ "${entries:-0}" -gt 0 ]; then
    DUMP_OK=$((DUMP_OK + 1))
  else
    fail "dump ${f#"$WORK"}: pg_restore --list found no table data"
  fi
done
SNAP_OK=0
for f in $(newest_per_db snap); do
  d="$(mktemp -d -p "$WORK")"
  if tar -xzf "$f" -C "$d" 2>/dev/null && (cd "$d" && sha256sum -c SHA256SUMS >/dev/null 2>&1) && [ -s "$d/state.bin" ]; then
    SNAP_OK=$((SNAP_OK + 1))
  else
    fail "raft snapshot ${f#"$WORK"}: does not unpack or checksums do not match"
  fi
done
[ $((SQLITE_OK + DUMP_OK + SNAP_OK)) -gt 0 ] || fail "no database snapshot restored"

echo "== 4/4 freshness"
NEWEST="$(find "$WORK" -path '*/db-backup/*' \( -name '*.sqlite3' -o -name '*.dump' -o -name '*.snap' \) -exec stat -c '%Y' {} + | sort -n | tail -1)"
AGE_H=$(( ( $(date +%s) - ${NEWEST:-0} ) / 3600 ))
[ "$AGE_H" -lt "$MAX_AGE_H" ] || fail "newest restored dump is ${AGE_H}h old (limit ${MAX_AGE_H}h)"

echo "restore-test ${HOST_TAG}${WHERE}: snapshot ${SNAP}; check subset ${MONTH}/12; sqlite ok ${SQLITE_OK}; pg dumps ok ${DUMP_OK}; raft snapshots ok ${SNAP_OK}; newest dump ${AGE_H}h old; result $([ $FAIL -eq 0 ] && echo OK || echo FAIL)"
exit $FAIL
