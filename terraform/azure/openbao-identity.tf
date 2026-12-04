# Identity OpenBao uses to reach the unseal key, with no static secret: Entra ID
# trusts tokens of one Kubernetes service account in seireitei through a
# federated credential (Workload Identity Federation). Plan item 08, test stage:
# it points at a throwaway key until the federation is proven.
#
# The federated credential can only be applied after the cluster publishes the
# OIDC issuer in local.seireitei_oidc_issuer (terraform/cloudflare and the
# kube-apiserver flag in k8s/cluster/kubeadm-config.yaml); before that Entra ID
# cannot validate any token.
resource "azurerm_user_assigned_identity" "openbao" {
  name                = "id-openbao"
  location            = data.azurerm_resource_group.homelab.location
  resource_group_name = data.azurerm_resource_group.homelab.name
}

resource "azurerm_federated_identity_credential" "openbao_test" {
  name                      = "seireitei-openbao-wif-test"
  user_assigned_identity_id = azurerm_user_assigned_identity.openbao.id
  issuer                    = local.seireitei_oidc_issuer
  subject                   = "system:serviceaccount:${local.openbao_test_namespace}:openbao"
  audience                  = ["api://AzureADTokenExchange"]
}

# Throwaway key for the test. Purge protection keeps it in the vault for 90 days
# after deletion.
resource "azurerm_key_vault_key" "openbao_unseal_test" {
  name         = "openbao-unseal-test"
  key_vault_id = azurerm_key_vault.homelab.id
  key_type     = "RSA"
  key_size     = 3072
  key_opts     = ["wrapKey", "unwrapKey"]

  depends_on = [time_sleep.crypto_officer_propagation]
}

resource "azurerm_role_assignment" "openbao_test_crypto_user" {
  scope                = azurerm_key_vault_key.openbao_unseal_test.resource_versionless_id
  role_definition_name = "Key Vault Crypto User"
  principal_id         = azurerm_user_assigned_identity.openbao.principal_id
}
