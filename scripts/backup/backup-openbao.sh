#!/bin/sh
# Consistent backup of OpenBao: a raft snapshot through the API, never a copy
# of the live raft files (/opt/seireitei is excluded from Restic). Runs on
# urahara as keydrop via ssh.run (DAG openbao-backup-urahara), before Restic
# picks up the db-backup/ folder.
#
# No stored credential: kubectl mints a 10-minute token for the service
# account openbao-backup, which the kubernetes auth role of the same name trades
# for an OpenBao token that can only read sys/storage/raft/snapshot.
#
# The snapshot is a gzipped tar (meta.json, state.bin, SHA256SUMS); it is
# checked here and again by restore-test.sh. Restore: docs/services/openbao/README.md.

set -eu

ADDR="${BAO_ADDR:-https://bao.lan.thalespm.me}"
DIR=/opt/apps/openbao/db-backup
KEEP=7
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="${DIR}/openbao-${STAMP}.snap"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$DIR"
chmod 700 "$DIR"

jwt="$(kubectl -n openbao create token openbao-backup --duration=10m)"
token="$(jq -n --arg jwt "$jwt" '{role: "openbao-backup", jwt: $jwt}' \
  | curl -sf --data @- "${ADDR}/v1/auth/kubernetes/login" | jq -r '.auth.client_token')"
[ -n "$token" ] && [ "$token" != "null" ] || { echo "ERROR: OpenBao login failed"; exit 1; }

# The token goes through stdin, so it never shows in the process list.
printf 'header = "X-Vault-Token: %s"\n' "$token" \
  | curl -sf -K - -o "${WORK}/snap" "${ADDR}/v1/sys/storage/raft/snapshot" \
  || { echo "ERROR: snapshot request failed"; exit 1; }

tar -xzf "${WORK}/snap" -C "$WORK" || { echo "ERROR: snapshot is not a gzipped tar"; exit 1; }
(cd "$WORK" && sha256sum -c SHA256SUMS >/dev/null) || { echo "ERROR: snapshot checksums do not match"; exit 1; }
[ -s "${WORK}/state.bin" ] || { echo "ERROR: snapshot has no state.bin"; exit 1; }

install -m 600 "${WORK}/snap" "$OUT"
ls -1t "${DIR}"/openbao-*.snap 2>/dev/null | tail -n +$((KEEP + 1)) | xargs -r rm -f

echo "$(date -Is) backup OK: ${OUT} ($(du -h "$OUT" | cut -f1))"
