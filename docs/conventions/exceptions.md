# Intentional exceptions

## Public services without `dockflare.access.group`

Services where Cloudflare Access (MFA) would break normal use. Do not add an access group to them without revisiting the reason:

- `immich`: used from the mobile app by several people.
- `vaultwarden`: shared password vault used by several people from native clients.
- `it-tools`: stateless tools, nothing to protect.
- `tandoor`: used from a mobile app (kitshn) and by non-admin accounts; protected by native login rate limiting (Tandoor 2.6.1+) and strong per-account passwords instead of platform MFA.
- `thalesmachado-net`: public portfolio site, must be reachable without login.
- `n8n` `/webhook` and `/webhook-test`: the only public routes of n8n (the editor is LAN only, split horizon); n8n validates each webhook with its own token/path.
- `komodo` `/listener`: the only public route of Komodo (UI is LAN only); CI's deploy webhook, authenticated by its HMAC signature.

Rule: a public service is never given `homelab-admin` by assumption. If no access group is chosen, the label is omitted and the service is added to this list.

## Network exceptions

Each of these replaces `networks:` with something else for a hardware/protocol reason. Do not copy the pattern without an equivalent need.

- `pi-hole`: map-format `networks:` with a fixed `ipv4_address` (`${PIHOLE_STATIC_IP:-...}`), because DNS needs a static IP.
- `keepalived`: `network_mode: host`. VRRP (multicast + gratuitous ARP) needs the physical interface, which the `cloudflare-net` bridge does not expose.
- `bao-agent`: `network_mode: host`. It only talks to OpenBao through the seireitei Gateway (`192.168.15.241`), which a Docker bridge on urahara, the node announcing that address, cannot reach (`no route to host`).
- `tailscale`: `network_mode: host`, as recommended for subnet routers, to avoid double NAT (tailscaled's SNAT followed by Docker's masquerade).
- `home-assistant`: `network_mode: host`. Local device discovery (mDNS/SSDP for HomeKit, Chromecast, etc.) needs multicast/broadcast on the physical interface. Since Home Assistant 2026.8, reverse-proxy trust can only be set in the UI (Settings → System → Network → HTTP server); the `http: trusted_proxies` block in `configuration.yaml` validates but has no effect. Until it is set, every request through Traefik returns 400, so onboarding is done directly at `192.168.15.215:8123`.
- `wolf`: `network_mode: host`. It publishes fixed Moonlight ports (47984/47989/48010 TCP, 47999/48100/48200 UDP), announces itself via mDNS, and Moonlight clients connect straight to the host IP.

## Docker socket exceptions

The default is `docker-socket-proxy` (Homepage, Watchtower, Autoheal, DockFlare). These services mount `/var/run/docker.sock` directly, each for a stated reason; read-only wherever the service only reads:

- `traefik` (`:ro`): Docker provider for label-based routing.
- `dozzle` and `dozzle-agent` (`:ro`): Dozzle's agent mode does not work behind the socket proxy, per its official docs.
- `grafana-alloy` (`:ro`): container discovery and log collection.
- `dagu`: runs `docker.run` steps in its DAGs, which need to create containers.
- `komodo-periphery`: deploys, starts and stops stacks, so it needs full read-write control.
- `wolf`: creates and removes an app container per streaming session, and `WOLF_DOCKER_SOCKET` only supports a unix socket, not TCP.

A new service gets the socket directly only with a reason of the same kind, written as a comment next to the mount.
