# bao-agent on zangetsu: its own secrets and the shared ones its services use.
# Add a kv/shared/* entry here only when a zangetsu service needs it.
path "kv/data/hosts/zangetsu/*" {
  capabilities = ["read"]
}

path "kv/data/shared/admin" {
  capabilities = ["read"]
}

path "kv/data/shared/db" {
  capabilities = ["read"]
}

path "kv/data/shared/evolution-api" {
  capabilities = ["read"]
}

path "kv/data/shared/n8n-webhook" {
  capabilities = ["read"]
}

path "kv/data/shared/watchtower" {
  capabilities = ["read"]
}

path "kv/data/shared/watchtower-api" {
  capabilities = ["read"]
}
