# Access to the homelab's admin tools (not Authentik superuser: that stays akadmin).
resource "authentik_group" "homelab_admins" {
  name  = "homelab-admins"
  users = [data.authentik_user.keydrop.id]
}
