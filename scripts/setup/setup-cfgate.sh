#!/usr/bin/env bash
# Applies the tunnel, which carries the account id from the host .env and so
# cannot live in this public repo. The cfgate credential Secret comes from
# OpenBao (k8s/platform/cfgate/external-secret.yaml).
# Run on the cluster host (urahara) after Argo has created cfgate-edge.
set -euo pipefail

: "${HOMELAB_ENV:?HOMELAB_ENV is unset}"
[ -f "$HOMELAB_ENV" ] || { echo "env file not found: $HOMELAB_ENV" >&2; exit 1; }

# Reading one value instead of sourcing the whole file, like the other scripts
# here: nothing else from .env belongs in this process.
CF_ACCOUNT_ID=$(grep '^CF_ACCOUNT_ID=' "$HOMELAB_ENV" | cut -d= -f2-)
[ -n "$CF_ACCOUNT_ID" ] || { echo "CF_ACCOUNT_ID is empty in $HOMELAB_ENV" >&2; exit 1; }

SRC="$(cd "$(dirname "$0")" && pwd)/cfgate"

kubectl get namespace cfgate-edge >/dev/null 2>&1 || {
  echo "namespace cfgate-edge does not exist yet; let Argo sync cfgate-config first" >&2
  exit 1
}

sed "s|__CF_ACCOUNT_ID__|${CF_ACCOUNT_ID}|" "$SRC/tunnel.yaml" | kubectl apply -f -

kubectl wait cloudflaretunnel/seireitei -n cfgate-edge --for=condition=Ready --timeout=300s
