#!/bin/bash
# Generates hosts/<host>/env/<service>.env from the host's .env.
#
# Each env/<service>.env.example lists the keys that service needs; the values
# are copied verbatim from the .env and never printed. Every key is checked
# before anything is written, so a missing one changes no file.
#
# A service with a template in hosts/<host>/bao-agent/templates/ is skipped:
# its file is rendered from OpenBao by bao-agent (plan item 08, phase 7).
#
# Usage: split-env.sh <host> --check|--apply

set -euo pipefail

HOST="${1:?usage: split-env.sh <host> --check|--apply}"
MODE="${2:?usage: split-env.sh <host> --check|--apply}"
[ "$MODE" = "--check" ] || [ "$MODE" = "--apply" ] || { echo "unknown mode: $MODE" >&2; exit 1; }

HOST_DIR="$(cd "$(dirname "$0")/../../hosts/$HOST" && pwd)"
SRC="${ENV_FILE:-$HOST_DIR/.env}"
[ -r "$SRC" ] || { echo "not readable: $SRC" >&2; exit 1; }

umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0

for example in "$HOST_DIR"/env/*.env.example; do
  name="$(basename "$example" .example)"
  if [ -f "$HOST_DIR/bao-agent/templates/$name.ctmpl" ]; then
    echo "openbao $name"
    continue
  fi
  : > "$TMP/$name"
  while IFS= read -r key; do
    # last match wins, as in Compose
    line="$(grep "^${key}=" "$SRC" | tail -n 1)" || true
    if [ -z "$line" ]; then
      echo "MISSING $name: $key" >&2
      FAIL=1
      continue
    fi
    printf '%s\n' "$line" >> "$TMP/$name"
  done < <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*' "$example")
done
[ "$FAIL" -eq 0 ] || exit 1

for new in "$TMP"/*.env; do
  name="$(basename "$new")"
  dest="$HOST_DIR/env/$name"
  if [ -f "$dest" ] && cmp -s "$new" "$dest"; then
    echo "same    $name"
  elif [ "$MODE" = "--check" ]; then
    echo "differs $name"
  else
    install -m 600 "$new" "$dest"
    echo "written $name"
  fi
done
