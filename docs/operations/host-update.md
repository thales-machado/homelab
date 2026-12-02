---
runbook: host-update
hosts: [urahara, zangetsu]
agent:
  survey: free          # read-only, any host, any time
  upgrade: approval     # apt full-upgrade of one host, Docker engine and Kubernetes held
  reboot: approval      # only when the survey says a reboot is pending
  docker-engine: approval   # its own round, see below
  kubernetes: never     # kubeadm procedure in k8s/README.md, never apt
---

# Host OS update

How Debian packages are updated on zangetsu and urahara. Nothing updates them
on its own: `unattended-upgrades` is not installed on either host (checked
2026-12-02), so this round is the only way patches arrive.

## What starts a round

`host-update-survey.timer` runs `scripts/monitoring/host-update-survey.sh
--refresh --textfile /var/lib/node-exporter/textfile` every day at 06:30 on
both hosts. It only refreshes the package lists and reads. Its metrics feed
four Grafana alerts (`shortname: HOST-UPDATE`), which reach WhatsApp through
the usual contact point:

| Alert | Fires when | Means |
|---|---|---|
| Host update round is due | packages pending and the last `apt upgrade` was over 35 days ago | do a normal round |
| Security updates pending on a host | a `-security` package has been pending for 7 days | do a round now, do not wait for the monthly one |
| Kubernetes or Docker engine packages not on hold | one of the five held packages lost its hold | `apt-mark hold` it before any apt command |
| Host update survey is stale | no survey for 2 days | the alerts above are blind for that host |

The survey classifies every upgradable package:

| Class | Packages | In the normal round |
|---|---|---|
| `other` | everything else | yes |
| `reboot` | kernel, Pi firmware, microcode | yes, then a reboot with approval |
| `docker` | `docker-ce`, `containerd.io` and the Docker CLI/plugins | no: held, its own round |
| `k8s` | `kubeadm`, `kubelet`, `kubectl`, `kubernetes-cni`, `cri-tools` | never: `k8s/README.md` |

Its last line is the summary to read:

```
host-update-survey urahara: 23 upgradable (security 4, docker 2, reboot 1, other 16; k8s 0); reboot pending no; blockers 0; result READY
```

`READY` means there is work and nothing blocks it, `UP-TO-DATE` that there is
nothing outside `k8s`, `BLOCKED` that the lines above it list what to fix
first: stale package lists, a held package off hold, failed units, unhealthy
or restarting containers, root filesystem 90% full, or drift from
`hosts/<host>/rootfs`.

## Rules

- **One host at a time, urahara first, zangetsu last.** zangetsu runs the
  primary Pi-hole, Komodo Core, Dagu and Healthchecks; urahara is the DNS
  replica that takes the VIP `192.168.15.248` while zangetsu is down. Never
  start zangetsu until urahara's post-check is green.
- `docker-ce` and `containerd.io` stay on hold permanently, like `kubeadm`,
  `kubelet` and `kubectl`. A new engine restarts every container, and on
  urahara the same containerd runs the Kubernetes pods.
- Any step that does not match this runbook stops the round. The second host
  is not touched, and the finding is reported before anything else.

## Normal round, per host

1. **Pre-check.**
   - Survey says `READY` on this host:
     `sudo /opt/homelab/scripts/monitoring/host-update-survey.sh --refresh`
   - The other host is healthy: its survey has no blockers except stale lists.
   - Last night's backups of this host are green in Healthchecks.
   - No deploy running: last CI run on `main` finished, Komodo shows no
     update in progress.
2. **Plan.** `sudo apt-get -s full-upgrade | grep -E '^(Inst|Remv)'`. A `Remv`
   line stops the round: ask before removing anything.
3. **Upgrade** (approval): `sudo apt-get full-upgrade -y`.
4. **Post-check.**
   - Survey again: `other` and `reboot` are 0, `blockers 0`.
   - `docker ps --filter health=unhealthy` and `--filter status=restarting` are
     empty, `systemctl --failed` is empty.
   - `findmnt -t cifs` lists the host's NAS mounts (urahara also
     `findmnt /mnt/games-4tb`, a local ext4 disk).
   - DNS: `dig +short grafana.lan.thalespm.me @192.168.15.248` and
     `@<host IP>` both answer `192.168.15.214`.
   - `docker exec tailscale tailscale status` shows the host online (Tailscale
     runs as a container, there is no host binary).
   - urahara: `kubectl get nodes` is `Ready` and
     `kubectl get pods -A | grep -v -E 'Running|Completed'` lists only the
     header.
5. **Reboot**, only when the survey says `reboot pending yes` (approval).
   urahara: Docker waits for the gateway through `docker-network-delay`
   (~27 s), then the NAS mounts. zangetsu: the VIP moves to urahara and back,
   Komodo, Dagu and Healthchecks are down until it returns. Repeat step 4.
6. **Log** a line in the table below.

Then the same for zangetsu.

## Docker engine round

When the survey shows `docker` above 0, as its own round and window (approval),
urahara first:

```bash
sudo apt-mark unhold docker-ce containerd.io
sudo apt-get install --only-upgrade -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo apt-mark hold docker-ce containerd.io
```

Every container restarts; on urahara the pods restart too. Post-check as in
step 4 of the normal round. A container that came back without its network
needs `docker compose up -d --force-recreate <service>`, not `docker restart`
(see `hosts/urahara/README.md`).

## Kubernetes

Never in this runbook. `kubeadm` upgrades follow `k8s/README.md`.

## Log

| Date | Host | Pending before → after | Notable | Reboot | Problems |
|---|---|---|---|---|---|
| 2026-12-02 | urahara | 97 → 2 (docker held) + 3 k8s | kernel 6.12.101 → 6.12.118, 41 security (util-linux, xz-utils, zlib1g, vim, zstd) | yes | none. First round; previous upgrade 2026-08-07 |
| 2026-12-02 | zangetsu | 61 → 2 (docker held) | kernel 6.12 → 6.18.65+rpt-rpi-2712, rpi-eeprom, 10 security; `libcamera0.6` removed (replaced by the newer libcamera) | yes | `NetworkManager-wait-online` failed at boot: Wi-Fi backup could not join `lemon` (802.11r). Moved to `lemon-legacy`, see `hosts/zangetsu/README.md` |
