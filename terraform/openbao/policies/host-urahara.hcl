# bao-agent on urahara: its own secrets and the shared ones its services use.
# Add a kv/shared/* entry here only when a urahara service needs it.
path "kv/data/hosts/urahara/*" {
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
