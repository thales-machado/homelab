#!/usr/bin/env bash
# Usage (on zangetsu): authentik-basic-auth.sh APP AUTHENTIK_USER [ENV_NAME]
# Copies ADMIN_USER/ADMIN_PASSWORD of env/ENV_NAME.env (default APP) to the
# user's attributes APP_username/APP_password. See docs/services/authentik/.
set -euo pipefail

app=${1:?app}
ak_user=${2:?authentik username}
root=/opt/homelab/hosts/zangetsu
app_env=$root/env/${3:-$app}.env
token=$(grep '^AUTHENTIK_TF_TOKEN=' "$root/env/ops-authentik.env" | cut -d= -f2-)
app_user=$(grep '^ADMIN_USER=' "$app_env" | cut -d= -f2-)
app_pass=$(grep '^ADMIN_PASSWORD=' "$app_env" | cut -d= -f2-)

api() {
  curl -fsS -K <(printf 'header = "Authorization: Bearer %s"\n' "$token") \
    --resolve auth.thalespm.me:443:127.0.0.1 -H 'Content-Type: application/json' \
    "$@"
}

user=$(api "https://auth.thalespm.me/api/v3/core/users/?username=$ak_user" | jq -e '.results[0]')
pk=$(jq -r .pk <<<"$user")
# PATCH replaces the whole attributes object: merge into what the user has.
jq -n --argjson attrs "$(jq .attributes <<<"$user")" --arg app "$app" \
  --arg u "$app_user" --arg p "$app_pass" \
  '{attributes: ($attrs + {($app + "_username"): $u, ($app + "_password"): $p})}' |
  api -X PATCH --data @- "https://auth.thalespm.me/api/v3/core/users/$pk/" >/dev/null
echo "$ak_user: ${app}_username and ${app}_password set"
