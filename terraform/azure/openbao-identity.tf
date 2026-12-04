# Identity OpenBao uses to reach the unseal key, with no static secret: Entra ID
# trusts tokens of one Kubernetes service account in seireitei through a
# federated credential (Workload Identity Federation). Proven on 2026-12-04 with
# a throwaway pod and key before this one.
#
# Entra ID validates the token against the cluster's public OIDC issuer
# (terraform/cloudflare/oidc-issuer.tf and the kube-apiserver flags in
# k8s/cluster/kubeadm-config.yaml). It fetches the JWKS from Azure datacenters
# outside Brazil, so the zone's geo-block rule keeps an exception for that host.
resource "azurerm_user_assigned_identity" "openbao" {
  name                = "id-openbao"
  location            = data.azurerm_resource_group.homelab.location
  resource_group_name = data.azurerm_resource_group.homelab.name
}

resource "azurerm_federated_identity_credential" "openbao" {
  name                      = "seireitei-openbao"
  user_assigned_identity_id = azurerm_user_assigned_identity.openbao.id
  issuer                    = local.seireitei_oidc_issuer
  subject                   = "system:serviceaccount:${local.openbao_namespace}:${local.openbao_service_account}"
  audience                  = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "openbao_crypto_user" {
  scope                = azurerm_key_vault_key.openbao_unseal.resource_versionless_id
  role_definition_name = "Key Vault Crypto User"
  principal_id         = azurerm_user_assigned_identity.openbao.principal_id
}
