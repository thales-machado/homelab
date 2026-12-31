---
service: wolf
runtime: docker
host: urahara
compose: docker/services/media-player/wolf/
backup: restic urahara 02:45 (RetroArch saves, states and configs only; see scripts/backup/restic-excludes.txt)
agent:
  restart: approval   # ends an open game session
  update: approval
  config: approval
  data: never
---

# Wolf (retro streaming, urahara)

Retro emulation streamed over Moonlight (Games on Whales): `docker/services/media-player/wolf/wolf.yaml`, urahara only. Clients are Moonlight on a Windows desktop and on the TV (Google TV), connecting straight to `192.168.15.215`. No DockFlare (streaming is UDP and the tunnel only carries HTTP) and no Tailscale (remote access is out of scope). One session at a time.

**Only Wolf itself is a Compose service.** RetroArch and the other apps are created by Wolf per session through the Docker socket and removed when the session ends, which is why the container name changes (`WolfRetroarch_<id>`) and there is no RetroArch fragment. Each app's recipe lives in Wolf's `config.toml` (`/opt/apps/wolf/cfg/`), which also holds the paired clients (`[[paired_clients]]`) and the uuid: **it is state, so it is not versioned as a whole.** `scripts/setup/setup-wolf-config.sh` edits only the RetroArch and ES-DE blocks (pinned image, mounts, limits) and preserves the rest. **CPU and memory limits for the apps go in `base_create_json` (HostConfig `NanoCpus` / `Memory`), not in a YAML `cpus` / `mem_limit`.**

**Security exceptions, for Wolf only** (do not copy): the Docker socket is mounted directly (Wolf only speaks to a unix socket, `WOLF_DOCKER_SOCKET` does not support tcp, so `docker-socket-proxy` cannot serve it; in practice it already needs `/dev` read-write, `/run/udev` and `device_cgroup_rules`, which is equivalent to root on the host), plus `/dev:/dev:rw` and `network_mode: host`. The image is pinned by digest with no Watchtower label: since v2026.11 upstream releases on the 1st of each month and `stable` moves to that release, but no version tag is published. Updating is manual, with a stream test.

**RetroArch provisioning** (`scripts/setup/setup-wolf-retroarch.sh`, needs sudo, no active session): the GoW image ships with no cores, an empty Core Downloader and no `.info` files, and without those the file browser hides every ROM. The script installs cores from the buildbot's **stable** package (pinned sha256), the `.info` files (tag `libretro-core-info`), Dolphin's `Sys` (tag), GLSL shaders (commit), the PS2 BIOS (copied from `/mnt/games-4tb/retro/bios/pcsx2`) and the options versioned in `docker/services/media-player/wolf/config/core-options/`. Order on a first deploy: `setup-nas-mounts.sh` first, then start wolf, then `setup-wolf-config.sh`, then `setup-wolf-retroarch.sh`. Cores that need their own BIOS (`swanstation`, `mednafen_saturn`, `melonds`, `flycast`, `ppsspp` with assets) have no BIOS provisioned.

**ES-DE (the "EmulationStation" app, the catalog with cover art)**: image `ghcr.io/games-on-whales/es-de` pinned by digest, with a block already present in Wolf's default `config.toml`, edited by the same `setup-wolf-config.sh`. It launches RetroArch (and standalone Dolphin/PCSX2) as a subprocess in its own container, so it gets the same limits as the RetroArch app. Mounts: `/mnt/games-4tb/retro/roms` → `/ROMs:ro`, `/mnt/games-4tb/retro/bios` → `/bioses:ro`, `/opt/apps/wolf/es-de-media` → `/media` (scraper covers and videos, reproducible, excluded from Restic), `/mnt/games-4tb/retro/bios/mame` → `/bios-mame:ro` (see the `chown` quirk below), and the RetroArch app profile's `.config/retroarch` → `/home/retro/.config/retroarch` (cores, BIOS, shaders, saves and `retroarch.cfg` shared, provisioned once). ScreenScraper credentials are typed into the ES-DE UI and live in the `WolfES-DE` profile, never in the repo. `setup-wolf-config.sh` has to create `WolfES-DE/.config` as UID 1000 before the first start, or Docker creates it as root when mounting `retroarch` inside it.

**The MAME BIOS is mounted from the local `games-4tb` disk, outside ES-DE's `$HOME`.** `retro/bios/mame` is mounted read-only so the BIOS can be managed through the file share with no SSH. The first attempt mounted it directly at `.../retroarch/system/mame/bios`, inside `$HOME`, and broke ES-DE: the image's `setup-de.sh` runs `chown -R ${UNAME}:${UNAME} ${HOME}/.config` under `set -e` on every start, fails on the first file of a read-only mount and aborts the whole container (confirmed with a `docker run` using the same mount; RetroArch has no such script and does not break). Fix: the real mount goes to `/bios-mame`, outside `$HOME`, like `/bioses`, and `setup-wolf-retroarch.sh` creates a **symlink** `system/mame/bios` → `/bios-mame` inside the profile. GNU coreutils' `chown -R` does not follow a symlink while recursing (it only changes the link itself, which lives on the profile's writable filesystem), so it never enters the read-only mount. The MAME core still sees `system/mame/bios` normally, resolving the link when it opens a file.

## Operating and maintaining Wolf

- **Only 3 apps in the menu**: Wolf UI, RetroArch and EmulationStation. `setup-wolf-config.sh` removes everything else from the default `config.toml` (Steam, Firefox, Lutris, Prismlauncher, Pegasus, Desktop, Kodi, Test ball), which all use floating `:edge` images with no limits. Wolf UI is pinned by digest and limited too (1 CPU / 512 MB).
- **The three setup scripts (`setup-wolf-config.sh`, `setup-wolf-retroarch.sh`, `setup-wolf-esde.sh`) abort when a session is open** (a `Wolf-UI_*` / `WolfRetroarch_*` / `WolfES-DE_*` container is running; `FORCE=1` skips the check). Stopping wolf kills the Moonlight session, and RetroArch and ES-DE rewrite their `.cfg` / `.xml` on exit, overwriting the merge.
- **Closing Moonlight does not end the app**: Wolf keeps the container alive in a clientless "lobby" (log line `Moonlight stream ... over, leaving lobby`), so the scripts still see a session. Before running the setups: `docker stop <app container>` (SIGTERM lets ES-DE write `es_settings.xml` before the merge) and check that `docker ps | grep ^Wolf` is empty.
  The `wolf-idle-stop` DAG (Dagu, 06:00) closes what was left open with nobody connected (`scripts/monitoring/stop-idle-wolf-sessions.sh`).
- **Stopped app containers remove themselves** (`AutoRemove`, set by `setup-wolf-config.sh`), so a crashed app leaves no logs: read them while it is open.
- **Tags**: RetroArch and ES-DE follow `fedora`. Upstream stopped building the Ubuntu images (`edge`) on 2026-12-22. Wolf UI follows `main`.
- **Versioned config**: `docker/services/media-player/wolf/config/`.
  - `retroarch/retroarch-overrides.cfg`: controller combos (`input_quit_gamepad_combo=4`, Start+Select, and `input_menu_toggle_gamepad_combo=2`, L3+R3, which is `8`, hold Select for 2 s, on the 2D cores, because a SNES controller has no L3/R3; the quit combo works with a single press, confirmed on the controller).
  - `core-overrides/`: Run-Ahead of 1 frame, a save state on exit (not loaded on start, so a game always boots from the beginning; it is in the menu as slot Auto) and a CRT shader, only on the 2D cores (Snes9x, Mesen, FCEUmm, Nestopia, Genesis Plus GX, PicoDrive, Gambatte, mGBA); FinalBurn Neo gets the shader only. PS2, GameCube, N64 and PSP get neither, since Run-Ahead would double the CPU cost.
    The shader needs `video_shader_enable = "true"` in `retroarch-overrides.cfg`: with it off, RetroArch ignores every automatic preset.
  - `autoconfig/`, `remaps/` and `core-overrides/cores-stick.cfg`: N64 and GameCube on a SNES controller, which reaches the app as `Wolf X-Box One (virtual) pad`. The profile makes its d-pad also move the left stick; a DualSense has another profile and is not affected. The 0.05 dead zone is required: the pad rests slightly off zero and RetroArch only looks at the d-pad when the stick reads exactly 0. The remaps apply to every controller. N64: L = Z, A and X = C-right and C-left, Select = C-down. GameCube: L = R trigger, Select = L trigger. In both, the menu is hold Select for 2 s. RetroArch's remaps per controller do not work here, because the remap loads before the controller is identified.
  - `es-de/es-settings-overrides.txt`: updater `never`, screensaver `dim`, first controller only.
  - `es_settings.xml` stores the ScreenScraper password in plain text: never version it, and `setup-wolf-esde.sh` refuses any credential key.
- **Updates are manual and always tested**: what is pinned, how a new version shows up, the procedure and the test list are in [updating.md](updating.md). The monthly `wolf-image-check` DAG (Dagu, day 1 at 09:00) compares the pinned digests with GHCR, checks the age of the nightly cores and pings Healthchecks (declared in `terraform/healthchecks`): a `/fail` means an update is available.
- **The core must be the one ES-DE asks for.** Its defaults are Beetle PSX for PS1, Mesen for NES and PCEE2 for PS2. The first two are installed (Beetle PSX as a nightly: older builds demand `scph5501.bin`, newer ones fall back to the built-in OpenBIOS); PS2 (LRPS2) and MAME (MAME 2003, with exceptions per game) are changed in `config/es-de/alternative-emulators.txt`, which `setup-wolf-retroarch.sh` writes into the gamelists. A MAME core only opens ROMs of its own version, so check a new romset against its ROM list before choosing the core. Check the defaults again when the ES-DE image changes (`es_systems.xml` inside the AppImage).
- **`retroarch.cfg` is protected from the images**, which run `cp -u` of their own copy over it on start. `setup-wolf-config.sh` mounts `/opt/apps/wolf/retroarch-default.cfg` in place of the image's file, dated 2000 so it never replaces an existing one.
- **Grafana alerts**: `container-restart` (cAdvisor on urahara) covers the wolf container, and `mount-retro-active` covers `/mnt/games-4tb`.
- **`games-4tb` disk off (USB case)**: the case does not power on by itself after a power outage. Docker does not depend on the disk, so only Wolf, Samba and qBittorrent lose it. The bare mount point is immutable (`chattr +i /mnt/games-4tb`, set while unmounted), so nothing writes to the NVMe in its place: the qBittorrent bind `/mnt/games-4tb/downloads/qbittorrent` cannot be created, and Samba and Wolf see an empty folder. To recover, power on the case, then on urahara: `sudo systemctl start 'mnt-games\x2d4tb.mount'` and `docker restart samba qbittorrent wolf`, since a container keeps the empty folder it started with.

## Wolf Den (web admin)

`docker/services/media-player/wolf-den/`, at `https://wolf-den.lan.thalespm.me`, behind Authentik. It talks to Wolf's API through `wolf.sock` and shows paired clients, pending pairings, profiles and apps. Wolf itself stays outside Authentik, because the TV app uses it.

- **It has no login and is equivalent to root on urahara**: it can create an app with any host mount. Authentik only covers the way through Traefik, so `wolf-den` listens on loopback only, and `wolf-den-proxy` (Caddy, sharing its network) answers `403` to everyone but zangetsu (`192.168.15.214`). Never publish port 8080 or widen that rule.
- **Apps are still defined by `setup-wolf-config.sh`.** An app created or edited in Wolf Den is removed or overwritten the next time the script runs.
- **State**: `/opt/apps/wolf-den/database.db` (SQLite), in the `sqlite-backup-urahara` DAG.
- Its container waits 30 s for `wolf.sock` and restarts until Wolf is up.
- Recreate the pair together (`docker compose up -d --force-recreate wolf-den-proxy wolf-den`): `wolf-den` loses its network when only the proxy is recreated.

## `retro` moved from the NAS CIFS mount to the local `games-4tb` disk

`retro` (and qBittorrent's `games` category) left the CIFS mount and now lives on `/mnt/games-4tb`, a dedicated local disk on urahara: the very 4 TB HDD that used to be a QNAP volume, now partitioned directly as ext4 over USB. The data was recovered from the QNAP's proprietary RAID/LVM with a VM running a patched kernel (`czankel/qnap-kernel-ramdisk`) before repartitioning. The mount is managed by `hosts/urahara/rootfs/etc/systemd/system/mnt-games-4tb.mount` (`WantedBy=local-fs.target`, not part of `setup-nas-mounts.sh` because it is not CIFS). The on-disk layout is already final (`roms/<system>/`, `bios/<system>/`), with no reorganization needed.

System folder names are ES-DE's, lowercase: `nes`, `snes`, `mastersystem`, `megadrive`, `gb`, `gbc`, `gba`, `psx`, `n64`, `nds`, `psp`, `dreamcast`, `saturn`, `pcengine`, `neogeo`, `mame`, `fbneo`, `ps2`, `gc`, `wii`. `bios/mame` is mounted into the RetroArch profile as described above, so the BIOS can be managed over the Samba share with no SSH.

## PulseAudio in the `wolf` container hangs for good if `/opt/apps/wolf/run` is not owned by root

`wolf` runs as root internally (`UNAME=root` in `10-setup_user.sh`) and so does its built-in PulseAudio, but the image refuses (its own check, not a kernel permission error) to run as root against an `XDG_RUNTIME_DIR` (`/run/user/wolf`, a bind mount of `/opt/apps/wolf/run`) owned by someone else: `XDG_RUNTIME_DIR ... is not owned by us (uid 0), but by uid 1000!`. After a few attempts it gives up (`entered FATAL state`), taking down audio and the whole Moonlight session. It only shows up on a **real restart** of `wolf`, which is rare, since app containers come and go without touching it; if the directory ever ended up owned by uid 1000 (created by hand, or by an older version), the next restart exposes the bug. Fix: `sudo chown -R root:root /opt/apps/wolf/run` before restarting `wolf`. Read and execute permissions for others (`755` on `wolf.sock`) still let RetroArch and ES-DE (uid 1000 inside their containers) connect to the socket, so nothing breaks on the app side.

## Komodo's `auto_prune` was deleting the app images between sessions

The RetroArch and ES-DE images are only "in use" while a session is open, so Komodo's daily auto prune (`auto_prune: true` by default on a Server) removed them overnight. In Moonlight the apps then showed the red download icon (Wolf marks an app whose image is missing locally) and the first use of the day tried to pull several GB. Fix: `auto_prune: false` on the `urahara` Server in Komodo (done through the `UpdateServer` API; zangetsu keeps prune on). If the images disappear again, `docker pull` the digests pinned in `setup-wolf-config.sh`. Watchtower is not the cause: it only removes the old image of containers it updates itself.

## An invalid core-option value is discarded silently

RetroArch rewrites the `.opt` file when it loads a core, replacing an unknown value with the default. That happened with `pcsx2_upscale_multiplier = "2x"`, which became `1x Native (PS2)`: the stored value is the core's full string (`2x Native (~720p)`). Before versioning an option, check the exact text (`grep -a -o` on the core's `.so` with `LC_ALL=C`, or read the `.opt` RetroArch wrote after picking the value in the UI).

## "Z80 ERROR" in Neo Geo games comes from global Run-Ahead, not from the ROM or BIOS

Metal Slug X hung on the boot screen with "Z80 ERROR" on the MAME core even with `neogeo.zip` and `mslugx.zip` audited byte by byte against the official CRC32 embedded in MAME's source (`src/mame/snk/neogeo.cpp`, `ROM_LOAD`), all matching, and even after deleting `saves/MAME/mame/nvram/mslugx` and moving the core from 0.282 to 0.289 (a buildbot nightly; stable is stuck on 0.282). The real cause, confirmed against identical reports on the libretro forum and the NeoGeo Dev Wiki, is that Z80 ERROR is a real 68k↔Z80 handshake timeout (command $01 with no answer in time), and RetroArch's **Run-Ahead** interferes with that timing. `run_ahead_enabled` had leaked into the **global** `retroarch.cfg` (probably saved by the Quick Menu in an earlier session instead of only in the per-core override), affecting MAME even though the documented intent is Run-Ahead on the 7 light 2D cores only, through their own `config/<core>/<core>.cfg`. FBNeo does not hang with Run-Ahead on (more tolerant timing), which is why it worked while MAME did not. Fix: `run_ahead_enabled = "false"` pinned in the versioned `retroarch-overrides.cfg` (global level); the 7 2D cores keep Run-Ahead through their own override (`core-overrides/cores-2d.cfg`), untouched.

## LRPS2 needs `GameIndex.yaml`

The core's `.info` lists `pcsx2/resources/GameIndex.yaml` as a required file (the database of per-game hardware fixes). Without it no fix is applied, and one game rendered with texture noise even though its CHD was intact (verified with `chdman verify`). `setup-wolf-retroarch.sh` installs the file from `libretro/ps2`, pinned by commit and sha256, into `system/pcsx2/resources/` (the `libretroization` branch mentioned in libretro's docs no longer exists; the file lives in `bin/resources/` on `master`).

## Standalone Dolphin as a per-game alternative emulator

The libretro/dolphin core has a confirmed "target refresh rate" oscillation bug in games that change video mode at runtime (for example a collection whose built-in SNES emulator switches video mode between titles). Performance degrades to slow motion even with hardware to spare, confirmed in `dolphin.log` and matching external reports of the identical bug in the same core source (`portare-ch/portareos#463`). It is not a config or hardware problem: a local standalone Dolphin with the same settings runs the game smoothly. The fix follows the pattern already used for PCSX2: an `<altemulator>Dolphin (Standalone)</altemulator>` tag in the affected game's `gamelist.xml`, plus an override of ES-DE's default find rule in `docker/services/media-player/wolf/config/es-de/es_find_rules.xml` (`<emulator name="DOLPHIN">`) pointing at the `~/dolphin-launch.sh` wrapper (`docker/services/media-player/wolf/config/es-de/dolphin-launch.sh`). The AppImage is unofficial (`pkgforge-dev/Dolphin-emu-AppImage`, no FUSE needed), downloaded by hand to `/opt/apps/wolf/profile-data/user/WolfES-DE/dolphin-emu.AppImage`, outside `~/bin`.

- **Standalone Dolphin's config (`~/.config/dolphin-emu`, separate from the libretro core's) needs its own mount**: only paths listed under `mounts` in `config.toml` survive a container recreation, so `setup-wolf-config.sh` mounts `/opt/apps/wolf/profile-data/user/WolfES-DE/dolphin-emu-standalone:/home/retro/.config/dolphin-emu` in the `WolfES-DE` app. It was first added by hand to `config.toml` only, and a later run of the script (between 2026-10-26 and 2026-11-11) dropped it: a mount belongs in the script, never only in `config.toml`. A mount only applies to containers created **after** the edit; a running container has to be recreated (close the Moonlight session) to inherit it.
- **`docker stop` (SIGTERM) kills the process before it saves its config** (`GCPadNew.ini`, `Hotkeys.ini`). Close Dolphin from its own UI (File → Exit / Alt+F4) inside the streamed session, never by killing the container. Even then the container may stay alive in a lobby (same behavior as RetroArch and ES-DE): check with `pgrep -af dolphin-emu.AppImage` before assuming anything persisted, and if the container was created **before** the mount existed (`docker inspect --format '{{range .Mounts}}...'` shows no `dolphin` entry), copy the file out with `docker cp` before removing the container.
- **Port 1 can silently fall back to "Triforce Baseboard"** instead of "Standard Controller" on the GameCube Controllers screen, which blocks the game with a modal alert ("Non-Triforce games cannot be booted with Triforce hardware attached") and prevents configuring the pad. Set it back to "Standard Controller" before mapping.
- **`ConfirmStop = True` (the default) asks for confirmation on exit even from the hotkey** (`Back&Start`, mapped under Hotkey Settings → General → Exit), which is unusable on a TV with no keyboard. `ConfirmStop = False` is pinned under `[Interface]` in the persisted `Dolphin.ini`.
- **`Fullscreen = True` in `Dolphin.ini` instead of the `-f` flag**: passing `-f` in the wrapper hangs the process silently (confirmed with `ps -eo pid,etime,cmd`: the process is alive but no window appears, likely an AppImageUpdate dialog outside the visible area). Setting `Fullscreen = True` under `[Display]` in the INI works without the hang.
- **Deliberate trade-off in not moving the whole library to standalone**: it loses Run-Ahead and RetroArch's unified save states and quick menu (each standalone game becomes its own profile). Only move a game when there is a confirmed real bug; most of the ~130 GameCube games run fine on the libretro core.

## One SNES game freezes its controls after the intro on the Snes9x core

A known core bug, confirmed against external reports; not a hardware or mapping problem (validated separately with both MF105 controllers working in other SNES games). There was no remap or override in `retroarch.cfg` or in `remaps/` / `overrides/`; the game loads and runs (confirmed by `playcount` / `playtime` in `gamelist.xml`), but no button responds after the intro. Fix: a per-game core override through a tag in `gamelist.xml` (`gamelists/snes/gamelist.xml`; ES-DE 3.4.1's current format is `<emulator name="RetroArch"><core name="bsnes"/></emulator>`, not the legacy `<altemulator>` used in the Dolphin entry above):

```xml
<emulator name="RetroArch">
    <core name="bsnes"/>
</emulator>
```

Validated in production: bsnes fixes it, with d-pad, buttons, L/R, Start and Select all working. **Editing `gamelist.xml` while ES-DE is running is risky**: the process keeps the gamelist in memory and may rewrite the file on exit, overwriting the manual edit. Close the Moonlight session after editing (not just going back to the menu) so the next ES-DE boot loads the version on disk.

## App containers do not inherit `TZ` from the `wolf` container

Wolf-UI, WolfRetroarch and WolfES-DE are created by Wolf itself through the Docker API from `config.toml`, not by Compose, so they do not inherit `environment: TZ=${TZ}` from `wolf.yaml` and came up with the base image's timezone. Fix: `TZ=America/Sao_Paulo` added to the `env` array of all three `[[apps]]` blocks in `config.toml`. **Wolf does not reload `config.toml` at runtime**: it needs `docker restart wolf` for new containers to pick it up, which kills any active session or stream, not only the one asking for the change.

## Traps confirmed during the initial spike

- **Moonlight has to request 60 fps** (both the PC and the TV client). At 30 fps the game runs in slow motion and the audio is poor.
- **LRPS2 (PS2) with Renderer on Auto gives a black screen with audio.** It has to be OpenGL, and the option only takes effect when the content is reopened.
- Internal resolution: PS2 at 2x (GPU ~36%; 4x reached 83-94%, no headroom) and GameCube at 3x (GPU ~43%). Measured at 1080p60 HEVC, where the encoder (VCN) stays at ~29-36% regardless of the game.
- **GameCube stays on OpenGL (`video_driver = "gl"`).** On 2026-12-30 RetroArch 1.22.2 with Vulkan crashed on start in 2 of 7 test runs of Mario Kart (segfault in `retroarch`, both at 3x), and used no less CPU than OpenGL. Try again on a new RetroArch release.
- Performance overlay: `Ctrl+Alt+Shift+S` on the PC client; on Moonlight Android it is "Show performance overlay" in the settings. UniFi's DPI does not see this traffic (the TV and urahara are on the same subnet, so it never reaches the gateway).
- Pairing: Wolf logs `Insert pin at http://192.168.15.215:47989/pin/#<secret>`; open that URL and type the PIN Moonlight shows. It is also published as `wolf.lan.thalespm.me` (`cross-host.yml`). Wolf rewrites `config.toml` when pairing.
- Wolf's app containers show up in Komodo but disappear on their own when the session closes.

## GameCube games freeze: a deadlock in the Dolphin core

Symptom: the picture freezes minutes (or seconds) into a GameCube game, the controller does nothing, Moonlight keeps reporting a perfect 60 fps because Wolf keeps sending the last frame, and nothing is logged anywhere. Sound may go on: it is ES-DE behind the game, not the game. Stopping the app from Wolf's menu is the way out.

Cause: `dolphin_libretro.so` from the RetroArch 1.22.2 stable pack (November 2025) deadlocks in dual core. RetroArch's main thread runs Dolphin's GPU loop inside `retro_run()`; the CPU thread asks it to stop at the end of each frame, and when that request arrives before the loop has started it is lost. Both then wait forever: [libretro/dolphin#462](https://github.com/libretro/dolphin/issues/462), reported with the same game, fixed on 2026-10-23 by [#523](https://github.com/libretro/dolphin/pull/523). A busy CPU makes it more likely.

Fix: `setup-wolf-retroarch.sh` installs a nightly core built after #523, pinned by sha256 like MAME's. Turning dual core off (`dolphin_main_cpu_thread`) is not a way out here: the emulator exited at boot with it, on both the old and the new core.

Evidence (2026-12-30; `scripts/setup/test-wolf-core.sh` repeats this test), Mario Kart: Double Dash!! running its intro and demos in throwaway containers, outside Wolf, on a headless `sway`:

| Core | Normal load | 8 CPU hogs on the same 2 cores |
|---|---|---|
| Stable pack 1.22.2 | froze in 9 of 9 runs (15 s to 5 min) | froze in 10 of 10 runs (about 20 s) |
| Nightly 2026-12-30 (`2612-153`) | 14 full runs of 7 min, no freeze; 2 runs flagged (below) | 10 runs of 90 s, no freeze |

Two nightly runs were flagged as frozen in the same second while sharing one audio server, before the test captured the threads, so what stopped them is unknown. With one audio server each, 12 runs in a row were clean. After the core was installed, the game also ran for 60 minutes in a session opened by Wolf itself (no client connected), with no freeze.

In a live frozen session, RetroArch's main thread was in a 100 ms timed wait and the `CPU thread` in an untimed one, both called from `dolphin_libretro.so`, and every GPU fence was signalled. Leaving fullscreen made `sway` draw ES-DE at full rate while the game stayed stuck, so `sway` and Wolf were working.

Blamed before and cleared by those tests: zero-copy DMABuf, the age of Wolf's compositor (v2026.12 and the 2026-12-22 beta both froze) and `sway`'s direct scanout. Our report `games-on-whales/wolf#576` was not a Wolf bug. In November freezes were also noted on other systems and on standalone Dolphin; those were never captured, so look at them again if they return.

Zero-copy was off (`WOLF_USE_ZERO_COPY=FALSE`) from 2026-11-11 to 2026-12-30 because of that theory, and is back to Wolf's default, on. If the stream opens with no picture or Wolf logs `not negotiated`, put the variable back in `wolf.yaml`.

### A game that freezes for a minute and comes back: the USB disk

Different from the deadlock above: it recovers by itself after about 60 s. The games are on `games-4tb`, a USB disk, and `smartctl-exporter` asked for its SMART data every minute. Its adapter (VIA VL817, USB `2109:0715`) sometimes never answers; the disk takes one command at a time, so every read waits until the kernel gives up after 60 s and resets it (`journalctl -k | grep 'usb 1-3: reset'`, 29 times on 2026-12-30). Caught live on 2026-12-31 at 10:46: `smartctl` stuck since 10:45:23, Dolphin's `DVD thread` in state `D` (`blk_mq_get_tag`), reset at 10:46:24 and the game went on. The freeze of 2026-12-30 13:14:44 matches the reset of 13:15:51. Since then the exporter only sees the NVMe. The disk itself is healthy (no reallocated or pending sectors, no CRC errors).

### Controller dead when a session opens

A DualSense can reach the app with only its `hidraw` node: Wolf waits a fixed 50 ms after creating the virtual pad, and the `/dev/input` nodes can take longer. Seen on 2026-12-30. Turn the controller off and on, without closing Moonlight.

### `CAP_SYS_PTRACE` on the app containers

While diagnosing the freeze, the ES-DE container was logging

```
amdgpu: os_same_file_description couldn't determine if two DRM fds reference
        the same file description. If they do, bad things may happen!
```

Docker's default seccomp profile allows `kcmp` only for a container that holds `CAP_SYS_PTRACE`, and Mesa uses `kcmp` to decide whether two DRM fds are the same file description. Without it Mesa guesses. `setup-wolf-config.sh` now adds `SYS_PTRACE` to `CapAdd` in `base_create_json` for the RetroArch and EmulationStation apps, which silences the warning; `seccomp=unconfined` would have worked too but drops the whole filter instead of one syscall.

**This was not the cause of the freeze** — the freeze reproduced with the capability in place. It stays because the warning describes a real hazard, and removing it costs nothing.

### Method note

Every wrong theory came from looking at the outer layers (Wolf, GPU, `sway`) and reading correlation as cause. What settled it was asking which thread waits on what in the frozen process, then reproducing it without Wolf. With a frozen game, start there: `/proc/<pid>/task/*/syscall` and the libraries on each stack.
