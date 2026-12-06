locals {
  # Shown by authenticator apps next to the code.
  totp_issuer = "OpenBao homelab"

  # seireitei namespaces that read OpenBao through External Secrets. Each gets
  # its own SecretStore, service account and role, so a namespace reads only
  # its own paths (policies/eso-<namespace>.hcl).
  eso_namespaces = toset(["cert-manager", "cfgate-edge", "thalesmachado-net"])

  # Docker hosts with a bao-agent, and the LAN address their AppRole is bound to.
  docker_hosts = {
    urahara  = "192.168.15.215"
    zangetsu = "192.168.15.214"
  }
}
