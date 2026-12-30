# Human login. The user and its password are created by hand (the password would
# otherwise sit in the state); here only the method, the identity that carries
# the policy, and the MFA that login demands.
resource "vault_auth_backend" "userpass" {
  type = "userpass"
  path = "userpass"

  tune {
    default_lease_ttl = "8h"
    max_lease_ttl     = "24h"
  }
}

resource "vault_identity_entity" "admin" {
  name     = var.admin_username
  policies = [vault_policy.admin.name]
}

resource "vault_identity_entity_alias" "admin_userpass" {
  name           = var.admin_username
  mount_accessor = vault_auth_backend.userpass.accessor
  canonical_id   = vault_identity_entity.admin.id
}

resource "vault_identity_mfa_totp" "admin" {
  issuer    = local.totp_issuer
  period    = 30
  algorithm = "SHA256"
  digits    = 6
  key_size  = 20
}

resource "vault_identity_mfa_login_enforcement" "userpass" {
  name                  = "userpass-totp"
  mfa_method_ids        = [vault_identity_mfa_totp.admin.method_id]
  auth_method_accessors = [vault_auth_backend.userpass.accessor]
}

# Root namespace: only server-level jobs (raft backup); workloads use the mount
# in namespaces.tf. Tokens are reviewed with OpenBao's own service account.
resource "vault_auth_backend" "kubernetes" {
  type = "kubernetes"
  path = "kubernetes"
}

resource "vault_kubernetes_auth_backend_config" "seireitei" {
  backend         = vault_auth_backend.kubernetes.path
  kubernetes_host = "https://kubernetes.default.svc"
}

# The backup logs in with a token of this service account
# (k8s/platform/openbao/backup.yaml), minted by kubectl on urahara for the run:
# no secret is stored anywhere.
resource "vault_kubernetes_auth_backend_role" "openbao_backup" {
  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = "openbao-backup"
  bound_service_account_names      = ["openbao-backup"]
  bound_service_account_namespaces = ["openbao"]
  token_policies                   = [vault_policy.raft_snapshot.name]
  token_ttl                        = 300
  token_max_ttl                    = 600
}

# Daily human login through Authentik (ADR 0003); userpass + TOTP above stays
# as break-glass. auth/oidc/config holds the client secret, so it is written by
# hand (docs/services/openbao/README.md, "OIDC login"), never by Terraform.
resource "vault_auth_backend" "oidc" {
  type = "oidc"
  path = "oidc"

  tune {
    default_lease_ttl  = "8h"
    max_lease_ttl      = "24h"
    listing_visibility = "unauth"
  }
}

resource "vault_jwt_auth_backend_role" "oidc_admin" {
  backend         = vault_auth_backend.oidc.path
  role_name       = "admin"
  role_type       = "oidc"
  user_claim      = "email"
  groups_claim    = "groups"
  bound_audiences = ["openbao"]
  bound_claims = {
    groups = "homelab-admins"
  }
  oidc_scopes = ["openid", "profile", "email"]
  allowed_redirect_uris = [
    "https://bao.lan.thalespm.me/ui/vault/auth/oidc/oidc/callback",
    "http://localhost:8250/oidc/callback",
  ]
  token_policies = [vault_policy.admin.name]
  token_ttl      = 28800
  token_max_ttl  = 86400
}
