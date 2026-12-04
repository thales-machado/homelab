output "resource_group_id" {
  value = data.azurerm_resource_group.homelab.id
}

# OpenBao's seal "azurekeyvault" stanza needs the vault and the key name.
output "key_vault_name" {
  value = azurerm_key_vault.homelab.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.homelab.vault_uri
}

output "openbao_unseal_key_name" {
  value = azurerm_key_vault_key.openbao_unseal.name
}

# The OpenBao pod needs it as AZURE_CLIENT_ID; not a secret.
output "openbao_client_id" {
  value = azurerm_user_assigned_identity.openbao.client_id
}

output "openbao_unseal_test_key_name" {
  value = azurerm_key_vault_key.openbao_unseal_test.name
}
