# Overview: hosts and roles

| Host | Hardware | LAN IP | Path | Role |
|---|---|---|---|---|
| `zangetsu` | Raspberry Pi 5 | `192.168.15.214` | `docker/hosts/zangetsu/` | Platform core: Traefik, DockFlare master, primary Pi-hole, observability, Dagu, Komodo Core |
| `urahara` | GMKtec K8 (Ryzen 7 8845HS) | `192.168.15.215` | `docker/hosts/urahara/` | Content and media: Immich, Paperless, n8n, Home Assistant, Wolf, replica Pi-hole |

Other fixed addresses: `192.168.15.248` is the Pi-hole VIP (keepalived), `192.168.15.200` the NAS. Full plan in [LAN addressing](network.md#lan-addressing).

- Each host's entry point is `docker/hosts/<host>/compose.yaml`, whose `include:` list points to fragments in `docker/services/`. Run Compose commands from inside `docker/hosts/<host>/`.
- The repo is checked out at `/opt/homelab` on each host. Each host's real `.env` lives at `/opt/homelab/docker/hosts/<host>/.env` and is never committed (see `docker/hosts/<host>/.env.example`).
- Both hosts are reached over SSH as `keydrop` (`ssh keydrop@<ip>`), for anything that needs the real host (`systemctl`, `docker exec`, editing the real `.env`).
- When adding a host, register it in this table.
