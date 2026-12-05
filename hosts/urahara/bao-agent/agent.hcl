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
