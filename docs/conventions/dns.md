# DNS records

## Ordering rules

`pihole-dns.yaml` is organized by category banners mirroring `docker/services/` (e.g. `# --- Content ---`):

- Banners and the header at the top of the file are protected: never remove or reorder them.
- Within a category, entries are in alphabetical order by domain.
- Every record is `domain` + `ip` only, the domain ends in `.lan.thalespm.me`, and the IP is in `192.168.15.0/24` outside the DHCP pool. `scripts/checks/check-pihole-dns.py` enforces all of it before the sync runs.

Private routing has no central file; routes live in each service's Traefik labels (or `cross-host.yml`).
