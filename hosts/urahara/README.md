# urahara

GMKtec K8 (Ryzen 7 8845HS), Debian 13. Content and media apps, replica
Pi-hole, and the `seireitei` Kubernetes node.

| File | Why it exists | How it takes effect |
|---|---|---|
| `etc/environment` | `HOMELAB_ENV` points shared scripts and units to this host's `.env` | next login or unit start |
| `etc/network/interfaces` | Static IP `192.168.15.215` on `eth0`; `eth1` unused | reboot |
| `etc/systemd/network/10-eth{0,1}.link` | Names the two RTL8125B NICs by MAC. Swapped MACs here were the root cause of the 2026-10-27 boot with 31 containers and no network | reboot |
| `etc/systemd/system/docker-network-delay.service` + `docker.service.d/network-delay-urahara.conf` | Docker waits until the gateway answers (max 120 s): `network-online.target` is reached before the 2.5GbE link negotiates | boot |
| `etc/systemd/system/mnt-*.mount` | NAS (CIFS) mounts for Immich, Paperless, Restic and downloads, plus the local 4 TB games disk. The CIFS ones wait for `docker-network-delay.service` (incident 2026-12-30) | `scripts/setup/setup-nas-mounts.sh` |
| `etc/systemd/system/notify-*-mount-failure.service` | `OnFailure=` of each mount, alerts through n8n | on mount failure |
| `etc/systemd/system/docker.service.d/nas-mounts.conf` | Docker waits for the NAS mounts (`RequiresMountsFor=`). Not for `/mnt/games-4tb`: without that disk only Wolf, Samba and qBittorrent fail (`docs/services/wolf/README.md`) | daemon-reload |
| `etc/systemd/system/host-update-survey.{service,timer}` | Read-only survey of pending apt updates, published as node-exporter textfile metrics (`docs/operations/host-update.md`) | timer, daily 06:30 |
| `etc/systemd/system/tailscale-forward.{service,timer}` | Reapplies the `DOCKER-USER` rules for `tailscale0` on every Docker start, timer as a safety net | Docker start, every 5 min |
| `etc/sysctl.d/90-kubernetes.conf` + `etc/modules-load.d/kubernetes.conf` | Bridge netfilter and IP forwarding required by kubeadm | `sysctl --system`, reboot for modules |
| `etc/sysctl.d/99-inotify.conf` | inotify limits for containers that watch many files | `sysctl --system` |

## Outside the repo

- apt holds: `docker-ce` and `containerd.io`, plus `kubeadm`, `kubelet` and `kubectl` (`apt-mark showhold`). The host-update survey blocks a round and alerts when one is missing.
- `/etc/.nas-credentials`: CIFS credentials, generated from `QNAP_USER` and
  `QNAP_PASSWORD` in the `.env` by `scripts/setup/setup-nas-mounts.sh` (mode 600).
- `/etc/sysctl.d/99-zzz-override_cilium.conf`: written by Cilium itself
  (`rp_filter=0`); managed by the cluster, not by this repo.
- Wi-Fi (`wlp3s0`): kept as a backup way into the host. Not configured in the repo.

## Boot network delay

- **Boot network delay (urahara)**: the original cause was a pair of systemd `.link` files (`hosts/urahara/rootfs/etc/systemd/network/10-eth0.link`/`10-eth1.link`) with the two RTL8125B MACs swapped, so udev failed to rename `eth0`↔`eth1` at boot. Even after fixing them, `network-online.target` was reached before the 2.5GbE link was physically up, and Docker started 31 containers with no network attached. `docker-network-delay.service` (oneshot, `Before=docker.service`, waits until the default gateway answers, at most 120 s, then lets Docker start anyway) plus the `docker.service.d/network-delay-urahara.conf` drop-in, both in `hosts/urahara/rootfs/`, delay Docker until the link has negotiated. Recovery lesson: `docker restart` does not reattach a container to its network or redo its port publish; only `docker compose up -d --force-recreate <service>` does.
