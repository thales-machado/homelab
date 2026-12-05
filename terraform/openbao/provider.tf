terraform {
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.14"
    }
  }
}

# OpenBao speaks the Vault API. VAULT_ADDR and VAULT_TOKEN come from tf(): the
# token is a short-lived admin token a human puts in the host's .env
# (OPENBAO_TF_TOKEN), never a static credential; docs/services/openbao/README.md.
#
# Only how the vault works lives here (mounts, auth, policies, MFA). Secret
# values never do: anything Terraform writes ends up in the state in clear text.
provider "vault" {}
