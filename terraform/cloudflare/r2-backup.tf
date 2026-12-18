# Off-site copy of the Restic repositories (docs/operations/backup.md).
# The NAS holds the primary repositories; this bucket holds a weekly copy, one
# prefix per host, so a fire, theft or ransomware that takes the house still
# leaves the backups.

# No South America location exists; enam (eastern North America) is the
# closest hint to the hosts.
resource "cloudflare_r2_bucket" "backup" {
  account_id = var.cloudflare_account_id
  name       = local.backup_bucket
  location   = "enam"
}

# Restic deletes its own objects on prune, so the only lifecycle rule is
# cleaning multipart uploads a dropped connection left behind: they are billed
# as storage and restic never sees them.
resource "cloudflare_r2_bucket_lifecycle" "backup" {
  account_id  = var.cloudflare_account_id
  bucket_name = cloudflare_r2_bucket.backup.name
  rules = [
    {
      id      = "abort-stale-multipart"
      enabled = true
      conditions = {
        prefix = ""
      }
      abort_multipart_uploads_transition = {
        condition = {
          max_age = 86400
          type    = "Age"
        }
      }
    }
  ]
}

# Object read/write on this bucket only: the hosts' copy jobs cannot list,
# create or delete any other bucket, and cannot touch the Terraform state.
resource "cloudflare_account_token" "backup" {
  account_id = var.cloudflare_account_id
  name       = "homelab-backup-restic"
  policies = [
    {
      effect = "allow"
      permission_groups = [
        {
          id = data.cloudflare_account_api_token_permission_groups_list.r2_object_write.result[0].id
        }
      ]
      resources = jsonencode({
        "com.cloudflare.edge.r2.bucket.${var.cloudflare_account_id}_default_${local.backup_bucket}" = "*"
      })
    }
  ]
}
