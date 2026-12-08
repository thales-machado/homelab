terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.29"
    }
  }
}

# CLOUDFLARE_API_TOKEN from tf() (the homelab's CF_API_TOKEN); its permissions
# are listed in docs/operations/terraform.md.
provider "cloudflare" {}
