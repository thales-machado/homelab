# Key Vault holding the key that auto-unseals OpenBao (plan item 08). OpenBao
# only asks the vault to wrap/unwrap its root key; the key never leaves Azure.
# Access is Azure RBAC only (no access policies).
resource "azurerm_key_vault" "homelab" {
  name                       = local.key_vault_name
  location                   = data.azurerm_resource_group.homelab.location
  resource_group_name        = data.azurerm_resource_group.homelab.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true

  # Losing the unseal key loses every secret in OpenBao: under auto-unseal the
  # recovery keys cannot decrypt the barrier. Purge protection keeps a deleted
  # vault or key recoverable for the retention window, and it can never be
  # turned off once enabled.
  soft_delete_retention_days = 90
  purge_protection_enabled   = true

  # urahara reaches it from a dynamic home IP, so no IP allow-list yet; every
  # call still needs an Entra ID token and a role on this vault.
  public_network_access_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

# The Terraform identity needs data-plane rights to create and rotate the key.
resource "azurerm_role_assignment" "terraform_crypto_officer" {
  scope                = azurerm_key_vault.homelab.id
  role_definition_name = "Key Vault Crypto Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# A new role assignment takes a while to reach the Key Vault data plane; the
# key creation fails with 403 without this pause.
resource "time_sleep" "crypto_officer_propagation" {
  create_duration = "90s"
  depends_on      = [azurerm_role_assignment.terraform_crypto_officer]
}

# No expiry and no rotation policy for now: rotating it changes how OpenBao
# unwraps its root key, so the procedure goes into the OpenBao runbook first.
resource "azurerm_key_vault_key" "openbao_unseal" {
  name         = "openbao-unseal"
  key_vault_id = azurerm_key_vault.homelab.id
  key_type     = "RSA"
  key_size     = 3072
  key_opts     = ["wrapKey", "unwrapKey"]

  depends_on = [time_sleep.crypto_officer_propagation]

  lifecycle {
    prevent_destroy = true
  }
}
