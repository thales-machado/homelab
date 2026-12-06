# External Secrets in seireitei's thalesmachado-net namespace: the site's GHCR
# pull secret and its Komodo API key.
path "kv/data/seireitei/thalesmachado-net/*" {
  capabilities = ["read"]
}

# Shared before the segregation rule; to be split (docs/backlog.md).
path "kv/data/shared/komodo-api" {
  capabilities = ["read"]
}
