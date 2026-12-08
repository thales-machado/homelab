# DNS records

## Ordering rules

`pihole-dns.yaml` is organized by category banners mirroring `docker/services/` (e.g. `# --- Content ---`):

- Banners and the header at the top of the file are protected: never remove or reorder them.
- Within a category, entries are in alphabetical order by domain.
- Every record is `domain` + `ip` only, the domain ends in `.lan.thalespm.me`, and the IP is in `192.168.15.0/24` outside the DHCP pool. `scripts/checks/check-pihole-dns.py` enforces all of it before the sync runs.
- Exception, split horizon: a public name that must also work inside the house through Traefik, while the Cloudflare Tunnel exposes only part of it. Today `n8n.thalespm.me`: the editor is LAN-only (and Tailscale), only `/webhook` and `/webhook-test` are public, and the name stays the same so the OAuth callbacks registered at the providers do not change. Each such name is listed in `SPLIT_HORIZON` in the check script and gets a Traefik router for that host.

Private routing has no central file; routes live in each service's Traefik labels (or `cross-host.yml`).
