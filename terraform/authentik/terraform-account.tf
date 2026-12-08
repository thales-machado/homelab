# Service account Terraform runs as. Its API token is created once through the
# API and kept in OpenBao, never here: a token Terraform made would sit in state.
resource "authentik_user" "terraform" {
  username = "terraform"
  name     = "Terraform"
  type     = "service_account"
  path     = "services"
}

resource "authentik_group" "terraform" {
  name         = "terraform"
  is_superuser = true
  users        = [authentik_user.terraform.id]
}
