# One KV v2 mount for everything: kv/<host|shared>/<service>, so a policy is a
# path and every secret keeps its versions.
resource "vault_mount" "kv" {
  path        = "kv"
  type        = "kv"
  options     = { version = "2" }
  description = "Homelab secrets: kv/<host|shared>/<service>"
}
