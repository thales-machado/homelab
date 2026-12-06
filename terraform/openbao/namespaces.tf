# Root holds what belongs to the server: the admin login, audit, the raft
# backup. Each use of the server gets its own namespace, with its own mounts,
# auth methods and policies, so a future one (another project, work) sees
# nothing of the homelab. The admin policy in root reaches every namespace.
resource "vault_namespace" "homelab" {
  path = "homelab"
}

# One KV v2 mount for the homelab: kv/<seireitei|host|shared>/<service>, so a
# policy is a path and every secret keeps its versions.
resource "vault_mount" "homelab_kv" {
  namespace   = vault_namespace.homelab.path
  path        = "kv"
  type        = "kv"
  options     = { version = "2" }
  description = "Homelab secrets: kv/<seireitei|host|shared>/<service>"
}

# seireitei's workloads (External Secrets now, more later).
resource "vault_auth_backend" "homelab_kubernetes" {
  namespace = vault_namespace.homelab.path
  type      = "kubernetes"
  path      = "kubernetes"
}

resource "vault_kubernetes_auth_backend_config" "homelab_seireitei" {
  namespace       = vault_namespace.homelab.path
  backend         = vault_auth_backend.homelab_kubernetes.path
  kubernetes_host = "https://kubernetes.default.svc"
}

# One role per namespace: the namespace's SecretStore (k8s, next to its
# ExternalSecrets) logs in with that namespace's service account
# "openbao-reader", and the role's policy covers only what it consumes.
resource "vault_policy" "homelab_eso" {
  for_each  = local.eso_namespaces
  namespace = vault_namespace.homelab.path
  name      = "eso-${each.key}"
  policy    = file("${path.module}/policies/eso-${each.key}.hcl")
}

resource "vault_kubernetes_auth_backend_role" "homelab_eso" {
  for_each                         = local.eso_namespaces
  namespace                        = vault_namespace.homelab.path
  backend                          = vault_auth_backend.homelab_kubernetes.path
  role_name                        = "eso-${each.key}"
  bound_service_account_names      = ["openbao-reader"]
  bound_service_account_namespaces = [each.key]
  token_policies                   = [vault_policy.homelab_eso[each.key].name]
  token_ttl                        = 900
  token_max_ttl                    = 3600
}
