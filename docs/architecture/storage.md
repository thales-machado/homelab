# Storage

- **NAS topology** (QNAP, after the 12TB migration in 10/2026): three top-level shared folders, each on its own volume (Snapshot Shared Folder, classic QTS, so quotas work per folder), all with "hide network drive" on:
  - `lemon-drive`: owner only, synced to OneDrive.
  - `nas-drive`: owner only, not synced (Restic repositories and downloads).
  - a third share used by other people in the house, with fine-grained per-subfolder ACLs. **Before changing any permission on it, read the QNAP runbook in the private repo**: editing the share-level permission screen resets the fine ACL of the share root.
- **NAS media (synced share)**: `<share>/media/<app>/<purpose>` (e.g. `media/immich/upload`, `media/paperless/consume`), mounted at `/mnt/media/<app>/` with **one fixed CIFS `.mount` per app**. The share is synced off-site by the NAS, so it is out of Restic's scope.
- **Bind the whole `media/<app>/` dir, not a subdir of it.** Binding only a subdirectory (e.g. just `.../consume`) lets Docker silently create an anonymous volume shadowing the rest on the next recreate, and files already there appear to vanish.
- **Remote storage via rclone**: `/mnt/remote/<name>`, data that already has its own backup at the source. It does not follow `media/<app>/` and is out of Restic's scope.
- **Transient downloads (qBittorrent)**: `nas-drive/downloads/`, outside `media/<app>/` (mixed content, not one app's library) and outside `lemon-drive` (in-progress or uncurated downloads should not sync to the cloud). Out of Restic's scope. Fixed mount `mnt-downloads-qbittorrent\x2dgeral.mount` → `/mnt/downloads/qbittorrent-geral` (category "geral"); the "games" category is local, on `games-4tb`. `downloads/software/iso/` (reinstallable installers) follows the same rule.
- **Local game disk (urahara)**: `/mnt/games-4tb` (local ext4 by UUID, `hosts/urahara/rootfs/etc/systemd/system/mnt-games-4tb.mount`, `WantedBy=local-fs.target`), layout `retro/roms/<system>/` and `retro/bios/<system>/` with ES-DE system names. Wolf saves and states live in `/opt/apps/wolf` (Restic), not on this disk. Docker does not wait for it, and the bare mount point is immutable (`docs/services/wolf/README.md`).
- New media service: follow `media/<app>/`, unless the data already lives on external storage with its own backup (then `/mnt/remote/`).
- **rclone and Samba share a host (urahara)**: the FUSE mount exists only inside the `rclone` container, so Samba, which re-exports it to SMB clients, must run on the same host.
- **Consumers of another container's FUSE mount** (today: Samba reading rclone's mount) need **both**:
  1. `depends_on: <fuse-service>: condition: service_healthy` (never `service_started`); `rclone` has a `mountpoint -q` healthcheck because the mount appears seconds after the container starts.
  2. `bind: propagation: rslave` on the consumer's volume. A default (`rprivate`) bind mount only sees what was mounted when the consumer started; if rclone later remounts, the consumer silently keeps an empty directory.
  Even with both, force-recreating `rclone` orphans file handles open at that moment; restart the consumer right after.

## NAS mounts (CIFS)

- **NAS mounts (CIFS)**: units versioned in `hosts/<host>/rootfs/etc/systemd/system/`, installed by `sudo bash hosts/apply.sh --apply` and enabled by `bash scripts/setup/setup-nas-mounts.sh` (needs sudo). A failed mount triggers `OnFailure=` → `scripts/networking/notify-mount-failure.sh`. A `docker.service` drop-in (`hosts/<host>/rootfs/etc/systemd/system/docker.service.d/nas-mounts.conf`, `RequiresMountsFor=`) makes Docker wait for the mounts, so no container starts on an empty bind mount when the NAS is down at boot.
  - **Always a fixed `.mount`, never `.automount`.** An automount unmounts itself when idle; combined with `RequiresMountsFor=` that restarts Docker (and every container) on each idle cycle.
  - **Never `retrans=2` in CIFS `Options=`** (kernel 6.12): the mount reads fine but every write returns `Permission denied`. Changing mount options restarts the host's Docker through `RequiresMountsFor=`, so do one host at a time (the other Pi-hole keeps DNS up).
  - One unit per app covers all its subpaths (`mnt-media-immich.mount` → `/mnt/media/immich`). A slash in the path becomes `-` in the unit name; a literal hyphen inside a segment is escaped as `\x2d` in the installed unit name (`/mnt/games-4tb` → `mnt-games\x2d4tb.mount`). A Windows checkout cannot hold a backslash in a file name, so the repo keeps the readable name (`mnt-games-4tb.mount`) and `hosts/apply.sh` installs it under the name it derives from `Where=` with `systemd-escape`. Mixing them up fails with `Where= setting doesn't match unit name`.
