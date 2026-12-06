# External Secrets in seireitei's cfgate-edge namespace: cfgate's Cloudflare
# credential. The single homelab Cloudflare token, by decision
# (docs/conventions/env.md).
path "kv/data/shared/cloudflare" {
  capabilities = ["read"]
}
