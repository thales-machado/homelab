# Looked up by name so the zone id stays out of a public repo.
data "cloudflare_zone" "thalesmachado_net" {
  filter = {
    name = "thalesmachado.net"
  }
}

# Homelab zone (thalespm.me); thalesmachado.net is the professional site.
data "cloudflare_zone" "thalespm_me" {
  filter = {
    name = "thalespm.me"
  }
}

# Permission group of the off-site backup token (r2-backup.tf).
data "cloudflare_account_api_token_permission_groups_list" "r2_object_write" {
  account_id = var.cloudflare_account_id
  name       = "Workers R2 Storage Bucket Item Write"
}
