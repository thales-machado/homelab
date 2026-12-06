# External Secrets Operator in seireitei: read what the cluster consumes.
# kv/seireitei/* is cluster-only; kv/shared/* entries are added one by one, so a
# secret only the Docker hosts use stays out of the cluster's reach.
path "kv/data/seireitei/*" {
  capabilities = ["read"]
}

# The single homelab Cloudflare token, by decision (docs/conventions/env.md).
path "kv/data/shared/cloudflare" {
  capabilities = ["read"]
}

# Shared before the segregation rule; to be split (docs/backlog.md).
path "kv/data/shared/komodo-api" {
  capabilities = ["read"]
}
