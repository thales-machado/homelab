#!/bin/bash
# Sets Argo CD's local admin account from the host's .env. Every other cluster
# Secret now comes from OpenBao through External Secrets (ExternalSecret objects
# next to each app's manifests). Argo stays here on purpose: the tool that
# repairs the cluster cannot depend on OpenBao, which Argo itself deploys
# (ADR 0001, "what you use to fix cannot depend on what broke").
# Idempotent: rerun after rotating ADMIN_PASSWORD, or after a helm upgrade of
# the argo-cd chart.
set -euo pipefail

# sudo does not inherit /etc/environment, same as setup-keepalived.sh.
ENV_FILE="${HOMELAB_ENV:-}"
if [ -z "$ENV_FILE" ] && [ -r /etc/environment ]; then
  ENV_FILE=$(grep -E '^HOMELAB_ENV=' /etc/environment | tail -1 | cut -d= -f2- | tr -d '"')
fi
: "${ENV_FILE:?HOMELAB_ENV is not set and not present in /etc/environment}"

# kubectl under sudo has no kubeconfig of its own, and root can read the admin
# one. Without this the checks below fail for lack of credentials and look like
# a missing namespace.
if [ -z "${KUBECONFIG:-}" ] && [ "$(id -u)" -eq 0 ] && [ -r /etc/kubernetes/admin.conf ]; then
  export KUBECONFIG=/etc/kubernetes/admin.conf
fi

if ! kubectl get --raw=/healthz >/dev/null 2>&1; then
  echo "Error: kubectl cannot reach the cluster (KUBECONFIG=${KUBECONFIG:-unset})" >&2
  exit 1
fi

read_env() {
  local val
  val=$(grep -E "^${1}=" "$ENV_FILE" | tail -1 | cut -d= -f2-)
  [ -n "$val" ] || { echo "Error: $1 not found in $ENV_FILE" >&2; return 1; }
  printf '%s' "$val"
}

echo "==> argocd"
if kubectl get namespace argocd >/dev/null 2>&1; then
  command -v htpasswd >/dev/null 2>&1 \
    || { echo "  Error: htpasswd not found (apache2-utils)" >&2; exit 1; }

  user=$(read_env ADMIN_USER)
  pass=$(read_env ADMIN_PASSWORD)
  # password over stdin, never argv. $2y is what htpasswd emits and what Go's
  # bcrypt refuses, so Argo needs it rewritten to $2a.
  hash=$(printf '%s\n' "$pass" | htpasswd -niBC 10 "" | tr -d ':\n')
  hash=${hash/'$2y'/'$2a'}
  unset pass
  mtime=$(date -u +%Y-%m-%dT%H:%M:%SZ)

  # merge patch, not apply: apply would drop server.secretkey and log everyone out
  kubectl -n argocd patch secret argocd-secret --type merge -p "{\"stringData\":{
    \"admin.password\": \"${hash}\",
    \"admin.passwordMtime\": \"${mtime}\",
    \"accounts.${user}.password\": \"${hash}\",
    \"accounts.${user}.passwordMtime\": \"${mtime}\"}}" >/dev/null

  # a local account can log in but has no rights until RBAC grants them
  kubectl -n argocd patch configmap argocd-cm --type merge \
    -p "{\"data\":{\"accounts.${user}\":\"apiKey,login\"}}" >/dev/null
  kubectl -n argocd patch configmap argocd-rbac-cm --type merge \
    -p "{\"data\":{\"policy.csv\":\"g, ${user}, role:admin\"}}" >/dev/null

  echo "  ok  argocd/local account + password"
  echo "  note: a helm upgrade of the argo-cd chart rewrites argocd-cm and"
  echo "        argocd-rbac-cm. Rerun this script after one."
else
  echo "  skipped: namespace argocd does not exist" >&2
fi
