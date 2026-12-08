# Network

## Edge: dual-path

- **LAN (`*.lan.thalespm.me`)**: Pi-hole resolves `*.lan.thalespm.me` to the host IP (split-horizon, no public A record). Traefik terminates HTTPS with a public Let's Encrypt wildcard certificate (DNS-01 via Cloudflare). Details: `docs/architecture/ingress.md`.
- **Internet (`*.thalespm.me`)**: DockFlare turns Docker labels into Cloudflare Tunnel routes. Only apps meant for the internet are public (Immich, Vaultwarden, Tandoor, the site, it-tools, OpenSpeedTest), plus single paths of LAN-only services (n8n `/webhook`, Komodo `/listener`). Cloudflare Access is not used since 2026-12-08; SSO comes with Authentik (plan item 09). A public name that also works inside the house (split horizon) is listed in [dns.md](../conventions/dns.md).

Every network is declared **only** in the host's `compose.yaml` (`name`, `subnet`, `gateway`, `driver`). A service fragment only references the network by name.

- **`cloudflare-net`**: main network for all services. Subnet and gateway differ per host.
- **`dockflare-internal`**: isolates `docker-socket-proxy`, which is not on `cloudflare-net`. Only services that need `DOCKER_HOST=tcp://docker-socket-proxy:2375` join it. Services that only query the Docker API go through the proxy; the few that cannot are listed in [Docker socket exceptions](../conventions/exceptions.md#docker-socket-exceptions).

## LAN addressing

`192.168.15.0/24`. The router serves one contiguous DHCP range per network, so the
pool can only grow upward and whatever sits directly above it is what would have to
be renumbered. The pool is sized once, at 100 addresses, to avoid that.

| Range | Purpose | Notes |
|---|---|---|
| `.1` - `.19` | Network gear | switch, APs, room for more |
| `.20` - `.119` | DHCP pool | 100 dynamic addresses |
| `.120` - `.199` | DHCP reservation by MAC | TV, desktops, printer, predictable IoT |
| `.200` - `.209` | Storage | address set on the device: `.200` NAS |
| `.210` - `.219` | Hosts | a pair per host, cable on the device and Wi-Fi as a reservation by MAC: `.213` zangetsu Wi-Fi, `.214` zangetsu, `.215` urahara, `.216` kept for urahara's second interface |
| `.220` - `.239` | free | infrastructure growth |
| `.240` - `.247` | Service addresses | `seireitei` LoadBalancer pool, `192.168.15.240/29` |
| `.248` | Pi-hole VIP | keepalived |
| `.250` | Gateway | fixed |

`.249` and `.251`-`.254` are free.

The dividing rule is that **only what must work without DHCP gets its address set on
the device**: the NAS, both hosts, the VIP and the gateway. Everything else
predictable is a reservation by MAC, which is still DHCP answering the same address
every time, and stays under the router's control. `.240`-`.247` holds no machines at
all: Cilium owns those addresses and announces them over L2, so they must never fall
inside the DHCP pool.

## DNS (Pi-hole)

Records are versioned in `docker/services/platform/networking/pi-hole/config/pihole-dns.yaml` and applied by `scripts/networking/sync-pihole-dns.sh`, or by GitHub Actions on commit (`.github/workflows/sync-pihole-dns.yaml`). Every new private service adds a `domain`/`ip` entry there. Ordering rules: see [Ordering rules](../conventions/dns.md#ordering-rules).

A **wildcard** cannot go in that file: Pi-hole's Local DNS records do not support one, only a raw dnsmasq line (`FTLCONF_misc_dnsmasq_lines=address=/<domain>/<ip>` in `pi-hole.yaml`). It also has to be repeated in the replica's override (`hosts/urahara/pi-hole-network.yaml`), because the Pi-hole v6 API rejects that key with a 400 and Nebula Sync cannot propagate it: left out, its `FULL_SYNC` aborts before `RUN_GRAVITY`. There is no wildcard today: `*.lab.thalespm.me` was removed on 2026-11-19 with the lab cluster. `seireitei` needs none, because each migrated application keeps its own `*.lan.thalespm.me` record, pointed at the cluster address one line at a time.

- **Pi-hole DNS reload**: `docker compose exec pi-hole pihole reloaddns` (`restartdns reload` no longer exists in Pi-hole v6).

## Pi-hole HA

- **Pi-hole HA**: zangetsu is primary, urahara the replica. `keepalived` (containerized, see [Network exceptions](../conventions/exceptions.md#network-exceptions)) holds the VIP `192.168.15.248`. Config lives in `scripts/setup/keepalived/keepalived-<host>.conf` with a `__VRRP_PASS__` placeholder; `bash scripts/setup/setup-keepalived.sh` renders it from `.env` (`KEEPALIVED_VRRP_PASS`, same on both hosts), then force-recreate `keepalived`. Pi-hole binds port 53 on `0.0.0.0`, so it answers on the VIP wherever it lands. Config sync uses Nebula Sync (Orbital Sync and Gravity Sync are archived and do not support Pi-hole v6); the replica needs `FTLCONF_webserver_api_app_sudo=true`. VRRP tracks the local Pi-hole: `vrrp_script chk_pihole` runs `scripts/networking/keepalived-check-pihole.sh` (installed next to the config by the same setup script) every 5s against `127.0.0.1:53`, and the instance goes FAULT after 3 failures, releasing the VIP to the peer. Before that it tracked only the host and the interface, so a dead Pi-hole container on a live host kept the VIP and `.248` answered nothing, which is the one failure the VIP exists to cover. The script fails open when the image has no DNS client, because a check that cannot run would fault both nodes at once and take the VIP off the LAN. Two log lines at startup are expected and need no action: `Script user 'keepalived_script' does not exist` and `SECURITY VIOLATION - scripts are being executed but script_security not enabled`. keepalived prefers to drop privileges for scripts; that user does not exist in the image, so the script runs as root and it warns. Enabling `script_security` would make keepalived refuse to run the script if any component of its path were writable by non-root, and a refused script faults the node, so the warning is the cheaper outcome.

Router DHCP hands out `192.168.15.248` as DNS 1, `192.168.15.215` (the replica, direct) as DNS 2 and a public resolver as DNS 3. The replica comes before any public resolver on purpose: a public resolver answers `REFUSED` for `*.lan.thalespm.me` and filters nothing, so a fallback breaks every internal name and all blocking at once. An ISP resolver is disqualified as a secondary ([incident 2026-11-22](../incidents/2026-11-22-isp-dns-refused.md)): the secondary is only reached when the primary dies and every client in the house switches at the same moment, which is exactly the burst that trips the rate limit, and `REFUSED` is a valid answer the client accepts rather than a timeout it retries elsewhere.

## Tailscale

- **Tailscale**: containerized with `network_mode: host` as a subnet router for `192.168.15.0/24` on both hosts (native multi-router failover). `TS_EXTRA_ARGS` must include `--accept-dns=false`, or tailscaled rewrites the host's `/etc/resolv.conf`. Because `tailscale0` sits outside Docker's bridges, the host `FORWARD` policy (`DROP`) silently drops traffic to other LAN hosts; `scripts/networking/tailscale-forward-rules.sh` inserts `ACCEPT` rules in `DOCKER-USER`, re-applied on every Docker start or restart by `tailscale-forward.service` (`WantedBy=docker.service`, in each host's `rootfs/`), with a 5-minute timer as a safety net. The node is tagged `tag:no-interactive-login`, and the tailnet ACL auto-approves that tag's advertised routes (`autoApprovers.routes`, outside this repo), so a new node needs no manual approval. State persists in `/opt/apps/tailscale/state`, so recreating the container needs no new auth key. On zangetsu (RPi, no legacy `ip_tables` in the kernel, only native nftables) two extra things are needed, both set per host: `TS_DEBUG_FIREWALL_MODE=nftables`, because the default iptables backend fails to create tailscaled's own chains including SNAT; and a read-only `/lib/modules` mount, without which tailscaled cannot configure any of its netfilter at boot (`modprobe: can't change directory to '/lib/modules'`). Both failures look the same from outside: the subnet router accepts the inbound packet but the reply never comes back, because the LAN target receives the original `100.x` source address and has no route to it. urahara (x86) needs neither; leave the variable empty there. That override has a cost outside Tailscale: tailscaled then writes its rules natively with nft, and `iptables-nft` treats any table holding them as incompatible, so anything else on zangetsu that manages netfilter through iptables cannot. Calico had to move to its nftables dataplane for this reason (PM-0002), and Cilium hit it again as a total loss of pod egress on that node (PM-0009 in `platform-engineering-labs`). Check this before adding any component to zangetsu that writes iptables rules. The lab cluster worked around it with a hand-written nft table holding the pod SNAT rule that Cilium could not install on that node; the script and its unit were removed on 2026-11-19 with the lab, and `seireitei` runs on urahara, where the problem does not exist.
