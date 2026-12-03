# shellcheck shell=sh
# Sourced by offsite-copy.sh and restore-test.sh --offsite: reads the R2
# credentials from the host's .env (ENV_FILE) and points restic at the
# off-site repository of HOST_TAG, one prefix per host in one bucket.
: "${ENV_FILE:?ENV_FILE is unset}"
: "${HOST_TAG:?HOST_TAG is unset}"
env_get() { grep -m1 "^$1=" "$ENV_FILE" | cut -d= -f2-; }

ACCOUNT=$(env_get CF_ACCOUNT_ID)
AWS_ACCESS_KEY_ID=$(env_get RESTIC_R2_ACCESS_KEY_ID)
AWS_SECRET_ACCESS_KEY=$(env_get RESTIC_R2_SECRET_ACCESS_KEY)
if [ -z "$ACCOUNT" ] || [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
  echo "CF_ACCOUNT_ID, RESTIC_R2_ACCESS_KEY_ID or RESTIC_R2_SECRET_ACCESS_KEY missing from $ENV_FILE" >&2
  exit 1
fi
[ -n "${RESTIC_PASSWORD:-}" ] || RESTIC_PASSWORD=$(env_get RESTIC_PASSWORD)
[ -n "$RESTIC_PASSWORD" ] || { echo "RESTIC_PASSWORD missing from $ENV_FILE" >&2; exit 1; }

OFFSITE_REPO="${OFFSITE_REPO:-s3:https://${ACCOUNT}.r2.cloudflarestorage.com/${OFFSITE_BUCKET:-homelab-backup}/${HOST_TAG}}"
AWS_DEFAULT_REGION=auto
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_DEFAULT_REGION RESTIC_PASSWORD
