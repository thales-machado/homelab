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

# Pods log in with their service-account token. OpenBao runs in the cluster, so
# it reviews tokens with its own service account (the chart's auth-delegator
# binding); no reviewer JWT here. This mount, in the root namespace, serves only
# server-level jobs (the raft backup); the homelab's workloads use the one in
# namespaces.tf.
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
