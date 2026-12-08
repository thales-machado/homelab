terraform {
  required_providers {
    authentik = {
      source  = "goauthentik/authentik"
      version = "~> 2026.11.0"
    }
  }
}

# AUTHENTIK_URL/AUTHENTIK_TOKEN from tf() (the bootstrap token rendered by
# bao-agent); the API is reached inside the Docker network, never the tunnel.
provider "authentik" {}
