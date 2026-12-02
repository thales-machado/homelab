# zangetsu

Raspberry Pi 5, Debian 13 (Raspberry Pi kernel). Platform core: Traefik,
Komodo Core, primary Pi-hole, observability.

| File | Why it exists | How it takes effect |
|---|---|---|
| `etc/environment` | `HOMELAB_ENV` points shared scripts and units to this host's `.env` | next login or unit start |
| `etc/docker/daemon.json` | Docker engine metrics on `:9323`, scraped by VictoriaMetrics | Docker restart |
| `etc/sysctl.d/90-tailscale.conf` | IP forwarding for the Tailscale subnet router, independent of Docker | `sysctl --system` |
| `etc/sysctl.d/99-inotify.conf` | inotify limits for containers that watch many files | `sysctl --system` |
| `etc/systemd/system/mnt-backup-zangetsu.mount` | Restic repository on the NAS (CIFS) | `scripts/setup/setup-nas-mounts.sh` |
| `etc/systemd/system/notify-backup-zangetsu-mount-failure.service` | `OnFailure=` of the mount above, alerts through n8n | on mount failure |
| `etc/systemd/system/docker.service.d/nas-mounts.conf` | Docker waits for the mount (`RequiresMountsFor=`) | next Docker restart |
| `etc/systemd/system/healthchecks-textfile.{service,timer}` | Publishes Healthchecks states as node-exporter textfile metrics | timer, every 5 min |
| `etc/systemd/system/host-update-survey.{service,timer}` | Read-only survey of pending apt updates, published as node-exporter textfile metrics (`docs/operations/host-update.md`) | timer, daily 06:30 |
| `etc/systemd/system/tailscale-forward.{service,timer}` | Reapplies the `DOCKER-USER` rules for `tailscale0` on every Docker start, timer as a safety net | Docker start, every 5 min |
| `boot/firmware/cmdline.txt` | cgroup flags required by Docker resource limits | reboot, copied by hand |

## Outside the repo

- apt holds: `docker-ce` and `containerd.io` (`apt-mark showhold`). The host-update survey blocks a round and alerts when one is missing.
- `/etc/.nas-credentials`: CIFS credentials, generated from `QNAP_USER` and
  `QNAP_PASSWORD` in the `.env` by `scripts/setup/setup-nas-mounts.sh` (mode 600).
- Wi-Fi (`wlan0`, netplan via NetworkManager, profile `netplan-wlan0-lemon`):
  kept as a backup way into the host when Ethernet fails. The password stays
  only on the host. It joins `lemon-legacy` (WPA2, MAC filter, this host's MAC
  allowed in UniFi, reserved at `192.168.15.213`) with
  `cloned-mac-address permanent`, never `lemon`: that SSID
  has Fast Roaming (802.11r) and the Pi's `brcmfmac` cannot negotiate FT
  (`FT: Invalid key management type`, association rejected). While it failed,
  NetworkManager held startup past 60 s and `NetworkManager-wait-online` failed
  on every boot (found 2026-12-02, first host-update round).
