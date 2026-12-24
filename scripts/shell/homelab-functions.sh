# shellcheck shell=bash
# Interactive shell helpers, sourced from ~/.bashrc on every host:
#   source /opt/homelab/scripts/shell/homelab-functions.sh
# Not executable on purpose: it defines functions, it does not run anything.

HOMELAB_ROOT="${HOMELAB_ROOT:-/opt/homelab}"

# docker compose for this host's own stack, from anywhere.
hlab() {
  local dir
  dir="$HOMELAB_ROOT/hosts/$(hostname -s)"
  local sub="$1"
  if [ "$sub" = "up" ] || [ "$sub" = "down" ]; then
    shift
    (cd "$dir" && docker compose "$sub" --remove-orphans "$@")
  else
    (cd "$dir" && docker compose "$@")
  fi
}

if command -v docker >/dev/null 2>&1; then
  eval "$(docker completion bash)"

  _hlab_completion() {
    local file
    file="$HOMELAB_ROOT/hosts/$(hostname -s)/compose.yaml"
    local prefix="docker compose -f $file "
    local rest="${COMP_LINE:5}"
    COMP_POINT=$(( COMP_POINT - 5 + ${#prefix} ))
    COMP_LINE="${prefix}${rest}"
    COMP_WORDS=(docker compose -f "$file" "${COMP_WORDS[@]:1}")
    COMP_CWORD=$((COMP_CWORD + 3))
    __start_docker
  }
  complete -o default -F _hlab_completion hlab
fi

# Config that is copied to /opt/apps/ instead of bind-mounted from the repo.
# Absolute paths: this has to work from any cwd, not only from the repo root.
homelab-cp() {
  cp "$HOMELAB_ROOT"/icons/* /opt/apps/homepage/icons/ &&
  cp "$HOMELAB_ROOT"/docker/services/utilities/homepage/config/* /opt/apps/homepage/ &&
  cp "$HOMELAB_ROOT"/docker/services/observability/metrics/victoriametrics/prometheus.yml \
     /opt/apps/victoriametrics/prometheus.yml
}

# terraform in a container, on cloudflare-net so it can reach private services.
# Usage: tf <project> <terraform args...>   e.g.  tf healthchecks plan
tf() {
  local proj="$1"; shift
  local envf="${HOMELAB_ENV:?HOMELAB_ENV is not set on this host}"
  local account
  local extra=()

  # The S3 backend talks to Cloudflare R2, whose endpoint carries the account id.
  # backend.tf reads it from the environment so the id stays out of git.
  account=$(grep '^CF_ACCOUNT_ID=' "$envf" | cut -d= -f2-)
  [ -n "$account" ] || { echo "tf: CF_ACCOUNT_ID missing from $envf" >&2; return 1; }

  # One credential per project: a run never carries a secret it has no use for.
  case "$proj" in
    authentik)
      # Service account "terraform" (bao-agent renders its token); the API is
      # reached on the Docker network, never through the tunnel.
      local akenv="${envf%/.env}/env/ops-authentik.env"
      extra+=(-e "AUTHENTIK_URL=http://authentik-server:9000"
              -e "AUTHENTIK_TOKEN=$(grep '^AUTHENTIK_TF_TOKEN=' "$akenv" | cut -d= -f2-)")
      local tfvar
      while IFS= read -r tfvar; do extra+=(-e "$tfvar"); done < <(grep '^TF_VAR_' "$akenv") ;;
    healthchecks)
      extra+=(-e "HEALTHCHECKSIO_API_KEY=$(grep '^HEALTHCHECKS_API_KEY=' "$envf" | cut -d= -f2-)") ;;
    cloudflare)
      extra+=(-e "CLOUDFLARE_API_TOKEN=$(grep '^CF_API_TOKEN=' "$envf" | cut -d= -f2-)"
              -e "TF_VAR_cloudflare_account_id=$account") ;;
    azure)
      # The service principal signs in with a certificate kept next to the .env
      # (gitignored, backed up with /opt); docs/operations/azure.md.
      local cert
      cert=$(grep '^AZURE_TF_CERT_PATH=' "$envf" | cut -d= -f2-)
      [ -r "$cert" ] || { echo "tf: AZURE_TF_CERT_PATH missing or unreadable in $envf" >&2; return 1; }
      extra+=(-e "ARM_TENANT_ID=$(grep '^AZURE_TENANT_ID=' "$envf" | cut -d= -f2-)"
              -e "ARM_SUBSCRIPTION_ID=$(grep '^AZURE_SUBSCRIPTION_ID=' "$envf" | cut -d= -f2-)"
              -e "ARM_CLIENT_ID=$(grep '^AZURE_TF_CLIENT_ID=' "$envf" | cut -d= -f2-)"
              -e "ARM_CLIENT_CERTIFICATE_PATH=/run/secrets/azure-tf.pfx"
              -e "ARM_CLIENT_CERTIFICATE_PASSWORD=$(grep '^AZURE_TF_CERT_PASSWORD=' "$envf" | cut -d= -f2-)"
              -v "$cert:/run/secrets/azure-tf.pfx:ro") ;;
    openbao)
      # A short-lived admin token: from BAO_TOKEN in the caller's environment,
      # else OPENBAO_TF_TOKEN in the .env (for runs without a terminal), else
      # asked for, so nothing is written to disk; docs/services/openbao/README.md.
      local token="${BAO_TOKEN:-}"
      [ -n "$token" ] || token=$(grep '^OPENBAO_TF_TOKEN=' "$envf" | cut -d= -f2-)
      if [ -z "$token" ] && [ -t 0 ]; then
        read -rsp "OpenBao token: " token; echo
      fi
      [ -n "$token" ] || { echo "tf: no OpenBao token (BAO_TOKEN, OPENBAO_TF_TOKEN or a terminal; see docs/services/openbao/README.md)" >&2; return 1; }
      extra+=(-e "VAULT_ADDR=https://bao.lan.thalespm.me"
              -e "VAULT_TOKEN=$token"
              -e "TF_VAR_admin_username=$(grep '^ADMIN_USER=' "$envf" | cut -d= -f2-)") ;;
    *)
      echo "tf: unknown project '$proj'" >&2; return 1 ;;
  esac

  docker run --rm -it \
    --network cloudflare-net \
    "${extra[@]}" \
    -v "$HOMELAB_ROOT/terraform/$proj:/workspace" -w /workspace \
    -e AWS_ENDPOINT_URL_S3="https://${account}.r2.cloudflarestorage.com" \
    -e AWS_ACCESS_KEY_ID="$(grep '^R2_ACCESS_KEY_ID=' "$envf" | cut -d= -f2-)" \
    -e AWS_SECRET_ACCESS_KEY="$(grep '^R2_SECRET_ACCESS_KEY=' "$envf" | cut -d= -f2-)" \
    hashicorp/terraform:latest "$@"
}
