# bao-agent on zangetsu: its own secrets and the shared ones its services use.
# Add a kv/shared/* entry here only when a zangetsu service needs it.
path "kv/data/hosts/zangetsu/*" {
  capabilities = ["read"]
}

# Shared on purpose: the human admin login (docs/conventions/env.md).
path "kv/data/shared/admin" {
  capabilities = ["read"]
}

# Shared before the segregation rule; to be split (docs/backlog.md).
path "kv/data/shared/db" {
  capabilities = ["read"]
}

# Evolution API issues a single global key to its callers.
path "kv/data/shared/evolution-api" {
  capabilities = ["read"]
}

# n8n's webhook secret, which Grafana signs with.
path "kv/data/shared/n8n-webhook" {
  capabilities = ["read"]
}

# Watchtower notification URL (the Docker Hub token is per host, kv/hosts/<host>/watchtower).
path "kv/data/shared/watchtower" {
  capabilities = ["read"]
}

# Each host's Watchtower API token, which Homepage on zangetsu reads for both.
path "kv/data/shared/watchtower-api" {
  capabilities = ["read"]
}

# The single homelab Cloudflare token, by decision (docs/conventions/env.md).
path "kv/data/shared/cloudflare" {
  capabilities = ["read"]
}

# urahara's database credentials, for the jobs on zangetsu that reach those
# databases over the network: postgres-backup and postgres-exporter
# (templates ops-postgres.env and postgres_exporter.yml).
path "kv/data/hosts/urahara/paperless-ngx" {
  capabilities = ["read"]
}

path "kv/data/hosts/urahara/evolution-api" {
  capabilities = ["read"]
}
path "kv/data/hosts/urahara/immich-db" {
  capabilities = ["read"]
}
path "kv/data/hosts/urahara/tandoor-db" {
  capabilities = ["read"]
}

# OIDC client secrets of urahara apps: Terraform (terraform/authentik) sets
# them on Authentik.
path "kv/data/hosts/urahara/immich-oidc" {
  capabilities = ["read"]
}

path "kv/data/hosts/urahara/paperless-oidc" {
  capabilities = ["read"]
}

path "kv/data/hosts/urahara/tandoor-oidc" {
  capabilities = ["read"]
}

path "kv/data/hosts/urahara/stirling-oidc" {
  capabilities = ["read"]
}
