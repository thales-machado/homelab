# DNS records

## Ordering rules

`pihole-dns.yaml` is organized by category banners mirroring `docker/services/` (e.g. `# --- Content ---`):

- Banners and the header at the top of the file are protected: never remove or reorder them.
- Within a category, entries are in alphabetical order by domain.

Private routing has no central file; routes live in each service's Traefik labels (or `cross-host.yml`).
