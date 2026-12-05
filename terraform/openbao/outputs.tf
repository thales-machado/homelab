# Needed once, to enrol the authenticator:
# bao write identity/mfa/method/totp/admin-generate method_id=<id> entity_id=<id>
output "admin_entity_id" {
  value = vault_identity_entity.admin.id
}

output "totp_method_id" {
  value = vault_identity_mfa_totp.admin.method_id
}

output "userpass_accessor" {
  value = vault_auth_backend.userpass.accessor
}
