# hosts/

Everything about one machine lives in `hosts/<host>/`:

- `compose.yaml`: the Docker entry point. Its `include:` list is what runs on
  the host; the other `*.yaml` files are host-only overrides and the separate
  Komodo projects (`komodo-periphery.yaml`, `komodo-core.yaml`).
- `.env.example`: variable names only. The real `.env` sits next to it on the
  host (`/opt/homelab/hosts/<host>/.env`) and is never committed.
- `rootfs/`: configuration outside Docker (systemd units and drop-ins, sysctl,
  kernel modules, NIC naming, network and Docker daemon settings).
- `README.md`: the host inventory.

The path inside `hosts/<host>/rootfs/` is the real path on that host. The repo
is the source of truth: change the file here, then install it on the host.

## Install: copy, never symlink

Files are copied to the host by `hosts/apply.sh`, run on the host itself from
the checkout at `/opt/homelab`:

```bash
sudo bash hosts/apply.sh --check   # read-only: list drift, exit 1 if any
sudo bash hosts/apply.sh --apply   # install changed files, daemon-reload, sysctl --system
```

A symlink into `/opt/homelab` would let every push that Komodo pulls change
what systemd reads without anyone noticing. With a copy, a push changes the
repo; the host changes only when `--apply` runs.

`--check` also lists unit files in `/etc/systemd/system` that the repo does
not know about. `--apply` never restarts Docker or a running unit; it prints
what needs a restart or reboot. Files under `/boot` are only checked, never
installed.

## Conventions

- `.mount` units are versioned under a readable name (`mnt-games-4tb.mount`)
  because a Windows checkout cannot hold the backslash of the real name
  (`mnt-games\x2d4tb.mount`). `apply.sh` derives the installed name from
  `Where=` with `systemd-escape`.
- A unit whose `ExecStart=` points to `/opt/homelab/scripts/...` needs that
  script committed executable.
- Secrets never live here. They stay in the host's `.env` and are rendered by
  a setup script (see each host's README).

## Hosts

- [zangetsu](zangetsu/README.md): Raspberry Pi 5, platform core.
- [urahara](urahara/README.md): Ryzen 7, apps and the `seireitei` cluster.
