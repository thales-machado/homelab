locals {
  # Authentik expression policies, one Python file each in policies/.
  superuser_from_internet = file("${path.module}/policies/superuser-from-internet.py")
}
