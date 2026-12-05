locals {
  # Shown by authenticator apps next to the code.
  totp_issuer = "OpenBao homelab"

  # Docker hosts with a bao-agent, and the LAN address their AppRole is bound to.
  docker_hosts = {
    urahara  = "192.168.15.215"
    zangetsu = "192.168.15.214"
  }
}
