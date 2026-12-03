# R2's S3 credentials are derived from the token: the access key id is the
# token id and the secret is the SHA-256 of the token value. Both go into each
# host's .env as RESTIC_R2_ACCESS_KEY_ID / RESTIC_R2_SECRET_ACCESS_KEY:
#   tf cloudflare output -raw backup_r2_secret_access_key
output "backup_r2_access_key_id" {
  value = cloudflare_account_token.backup.id
}

output "backup_r2_secret_access_key" {
  value     = sha256(cloudflare_account_token.backup.value)
  sensitive = true
}
