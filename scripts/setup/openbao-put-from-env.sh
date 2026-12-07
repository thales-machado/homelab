#!/bin/bash
# Copies values from the host's .env into one KV v2 secret of the OpenBao
# namespace homelab (BAO_NAMESPACE to change it), without
# printing them: plan item 08, moving secrets out of .env. Run by a human on the
# host that holds the .env; it asks for an OpenBao token (log in to the UI and
# create one with `write auth/token/create policies=admin ttl=15m` in the
# console), or takes it from BAO_TOKEN so a batch asks only once (see
# docs/services/openbao/README.md). Values and token never travel in argv.
#
# Usage: bash scripts/setup/openbao-put-from-env.sh [--patch] <path under kv/> <field>=<ENV_NAME|-> [...]
#   bash scripts/setup/openbao-put-from-env.sh shared/cloudflare api_token=CF_API_TOKEN
#   bash scripts/setup/openbao-put-from-env.sh hosts/zangetsu/new-app api_key=-
# "-" asks for the value instead of reading the .env: a new secret never has to
# pass through the .env first.
#
# Without --patch it writes a new version of the whole secret: list every field
# it should hold. With --patch it changes only the fields given and keeps the
# rest (the secret must already exist):
#   bash scripts/setup/openbao-put-from-env.sh --patch hosts/zangetsu/homepage immich_api_key=-
set -euo pipefail

ADDR="${BAO_ADDR:-https://bao.lan.thalespm.me}"
NS="${BAO_NAMESPACE:-homelab}"
ENV_FILE="${HOMELAB_ENV:-}"
method=POST
ctype=application/json
if [ "${1:-}" = "--patch" ]; then
  method=PATCH
  ctype=application/merge-patch+json
  shift
fi
path="${1:?usage: openbao-put-from-env.sh <path> <field>=<ENV_NAME> [...]}"
shift
[ $# -gt 0 ] || { echo "no fields given" >&2; exit 1; }

data='{}'
for pair in "$@"; do
  field="${pair%%=*}"
  name="${pair#*=}"
  if [ "$name" = "-" ]; then
    read -rsp "value for ${field}: " val; echo
    [ -n "$val" ] || { echo "empty value for ${field}" >&2; exit 1; }
  else
    [ -n "$ENV_FILE" ] || { echo "HOMELAB_ENV is not set (needed for ${field}=${name})" >&2; exit 1; }
    val=$(grep -E "^${name}=" "$ENV_FILE" | tail -1 | cut -d= -f2-)
    [ -n "$val" ] || { echo "${name} not found or empty in ${ENV_FILE}" >&2; exit 1; }
  fi
  # through the environment, not --arg: argv is readable by anyone via ps
  data=$(V="$val" jq -c --arg f "$field" '. + {($f): env.V}' <<<"$data")
done
unset val

token="${BAO_TOKEN:-}"
if [ -z "$token" ]; then
  read -rsp "OpenBao token: " token
  echo
fi
[ -n "$token" ] || { echo "no token given, nothing written" >&2; exit 1; }

resp=$(jq -c '{data: .}' <<<"$data" \
  | curl -s -w '\n%{http_code}' -X "$method" -H "Content-Type: ${ctype}" \
      -K <(printf 'header = "X-Vault-Token: %s"\nheader = "X-Vault-Namespace: %s"\n' "$token" "$NS") \
      --data @- "${ADDR}/v1/kv/data/${path}")
unset token data
code="${resp##*$'\n'}"
body="${resp%$'\n'*}"
if [ "$code" != "200" ]; then
  case "$code" in
    403) hint="token expired or without the admin policy" ;;
    404) hint="kv/${path} does not exist yet: run again without --patch" ;;
    *)   hint="see the OpenBao log" ;;
  esac
  echo "write failed (HTTP ${code}): $(jq -r '.errors // [] | join("; ")' <<<"$body" 2>/dev/null) - ${hint}; nothing written" >&2
  exit 1
fi
jq -r --arg p "$path" --arg n "$NS" '"\($n)/kv/\($p): version \(.data.version)"' <<<"$body"
