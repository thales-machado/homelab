# External Secrets in seireitei's cert-manager namespace: the DNS-01 token.
# The single homelab Cloudflare token, by decision (docs/conventions/env.md).
path "kv/data/shared/cloudflare" {
  capabilities = ["read"]
}
