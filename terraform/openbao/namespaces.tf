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

resource "vault_policy" "homelab_external_secrets" {
  namespace = vault_namespace.homelab.path
  name      = "external-secrets"
  policy    = file("${path.module}/policies/external-secrets.hcl")
}

# The External Secrets controller (k8s/argocd/applications/external-secrets.yaml)
# logs in with its own service account, named by the ClusterSecretStore.
resource "vault_kubernetes_auth_backend_role" "homelab_external_secrets" {
  namespace                        = vault_namespace.homelab.path
  backend                          = vault_auth_backend.homelab_kubernetes.path
  role_name                        = "external-secrets"
  bound_service_account_names      = ["external-secrets"]
  bound_service_account_namespaces = ["external-secrets"]
  token_policies                   = [vault_policy.homelab_external_secrets.name]
  token_ttl                        = 900
  token_max_ttl                    = 3600
}
