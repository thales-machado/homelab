# bao-agent on urahara (docker/services/platform/security/bao-agent/). One
# template per migrated service; the rest of env/ still comes from
# scripts/setup/split-env.sh, which skips any service with a template here.
vault {
  address = "https://bao.lan.thalespm.me"
}

auto_auth {
  method "approle" {
    namespace = "homelab"
    config = {
      role_id_file_path                   = "/auth/role_id"
      secret_id_file_path                 = "/auth/secret_id"
      remove_secret_id_file_after_reading = false
    }
  }
}

template_config {
  # Keep serving the files already on disk if OpenBao is down at start.
  exit_on_retry_failure         = false
  static_secret_render_interval = "5m"
}

template {
  source      = "/config/templates/stirling-pdf.env.ctmpl"
  destination = "/env/stirling-pdf.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/rclone.env.ctmpl"
  destination = "/env/rclone.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/pi-hole.env.ctmpl"
  destination = "/env/pi-hole.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/qbittorrent.env.ctmpl"
  destination = "/env/qbittorrent.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/crowdsec.env.ctmpl"
  destination = "/env/crowdsec.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/dockflare-agent.env.ctmpl"
  destination = "/env/dockflare-agent.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/tailscale.env.ctmpl"
  destination = "/env/tailscale.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/immich.env.ctmpl"
  destination = "/env/immich.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/tandoor.env.ctmpl"
  destination = "/env/tandoor.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/paperless-ngx.env.ctmpl"
  destination = "/env/paperless-ngx.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/evolution-api.env.ctmpl"
  destination = "/env/evolution-api.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/n8n.env.ctmpl"
  destination = "/env/n8n.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/watchtower.env.ctmpl"
  destination = "/env/watchtower.env"
  perms       = "0600"
}
