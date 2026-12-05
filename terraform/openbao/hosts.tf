# The Docker hosts' bao-agent (docker/services/platform/security/bao-agent/)
# logs in with one AppRole per host, in the homelab namespace. The secret_id
# does not expire, so a host comes back alone after a reboot, and is bound to the
# host's LAN address: copied anywhere else it does not log in. The address is
# the real client because the listener trusts X-Forwarded-For from the
# Gateway (k8s/argocd/applications/openbao.yaml).
resource "vault_auth_backend" "homelab_approle" {
  namespace = vault_namespace.homelab.path
  type      = "approle"
  path      = "approle"
}

resource "vault_policy" "homelab_host" {
  for_each  = local.docker_hosts
  namespace = vault_namespace.homelab.path
  name      = "host-${each.key}"
  policy    = file("${path.module}/policies/host-${each.key}.hcl")
}

resource "vault_approle_auth_backend_role" "homelab_host" {
  for_each              = local.docker_hosts
  namespace             = vault_namespace.homelab.path
  backend               = vault_auth_backend.homelab_approle.path
  role_name             = each.key
  token_policies        = [vault_policy.homelab_host[each.key].name]
  secret_id_ttl         = 0
  secret_id_num_uses    = 0
  secret_id_bound_cidrs = ["${each.value}/32"]
  token_bound_cidrs     = ["${each.value}/32"]
  token_ttl             = 3600
  token_max_ttl         = 14400
}
