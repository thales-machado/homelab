# The human admin, once the root token is revoked. Full rights: anything less
# would be undone by an admin who can rewrite policies anyway. A new root token
# needs the recovery keys (bao operator generate-root), which no policy grants.
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo", "patch"]
}
