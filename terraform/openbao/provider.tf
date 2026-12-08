terraform {
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.14"
    }
  }
}

# VAULT_ADDR/VAULT_TOKEN from tf() (short-lived admin token). Never a secret
# value here: anything Terraform writes lands in the state in clear text.
provider "vault" {}
