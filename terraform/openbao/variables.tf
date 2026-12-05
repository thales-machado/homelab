# The human account's name stays out of the public repository, as everywhere in
# the homelab: tf() passes ADMIN_USER from the host's .env.
variable "admin_username" {
  type        = string
  description = "Username of the human admin login (userpass)."
}
