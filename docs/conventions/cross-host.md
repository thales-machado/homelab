# Cross-host services (IP:port pattern)

Traefik, VictoriaMetrics, postgres-exporter, Dozzle and Nebula Sync run only on zangetsu, and Docker name resolution does not cross hosts. When something on zangetsu must reach a service on urahara:

- The urahara service publishes its port **bound to urahara's LAN IP only**, e.g. `"192.168.15.215:7007:7007"`, never `0.0.0.0`.
- The consumer on zangetsu targets `192.168.15.215:<port>` instead of a container name.
- Private HTTP routing does not use Traefik labels (Traefik only discovers containers on its own host). Add a router + service pointing to `http://<host-ip>:<port>` in `docker/services/platform/networking/traefik/config/dynamic/cross-host.yml`, and point the `pihole-dns.yaml` entry to the real host IP.
  The deploy does not apply that file: Traefik reads a copy in `/opt/apps/traefik/dynamic/`, made by `scripts/setup/setup-traefik-config.sh` (hot reload, no restart). Run it on zangetsu after the push ([incident 2026-12-08](../incidents/2026-12-08-n8n-webhooks-behind-access.md)).
- If the fragment is host-agnostic (included on more than one host), never put `ports:` in it. Add a small override in `hosts/<host>/`, included after the fragment, containing only that host's `ports:` (examples: `hosts/urahara/observability-ports.yaml`, `hosts/urahara/pi-hole-network.yaml`).
- An `include:` override merges lists (`ports:`, `environment:`) but **not** nested maps such as `networks: <net>: ipv4_address:`; the base value always wins. For a per-host static IP use `${VAR:-default}` in the base fragment and set the variable in that host's `.env` (see `PIHOLE_STATIC_IP`).

The same pattern covers HTTP routing, metrics scraping, Postgres access and agent connections.
