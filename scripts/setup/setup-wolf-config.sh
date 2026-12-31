#!/bin/bash
# Applies the declarative part of Wolf's config.toml (urahara): Wolf UI,
# RetroArch and ES-DE with pinned images, mounts and limits. Every other default
# app is removed (floating :edge images, no limits, GBs of downloads).
# config.toml is Wolf state (paired clients, uuid): only these apps' blocks are
# edited. App containers are created by Wolf, so limits go in base_create_json.
# ES-DE reuses the RetroArch profile mounted at ~/.config/retroarch.
# MAME BIOS is mounted read-only at /bios-mame, outside $HOME: ES-DE's
# setup-de.sh runs "chown -R $HOME/.config" under set -e and would die on a
# read-only mount inside $HOME (setup-wolf-retroarch.sh adds the symlink).
# Restarts wolf, so it refuses with an app container running (FORCE=1 skips).
# First deploy: start wolf, run this, then setup-wolf-retroarch.sh. Idempotent, sudo.
set -euo pipefail

CONFIG="/opt/apps/wolf/cfg/config.toml"
WOLFUI_IMAGE="ghcr.io/games-on-whales/wolf-ui@sha256:1bdaf38f0fe2b6176fb8282477023513614e195b69fdf5c7a04fc2d7b70462f7"  # renovate: main
# Tag "fedora": upstream stopped building the Ubuntu "edge" images (2026-12-22).
RA_IMAGE="ghcr.io/games-on-whales/retroarch@sha256:b67a4f6b0c7317e966bc692454666b16fbdb487dd26ad960cfdd39f7dc9f6f09"  # renovate: fedora
ESDE_IMAGE="ghcr.io/games-on-whales/es-de@sha256:5d6380336985226eb04e60d8339a4fc71e7508593e6b235ecce382f202d57c7d"  # renovate: fedora
RETRO_NAS="/mnt/games-4tb/retro"
RA_PROFILE_CFG="/opt/apps/wolf/profile-data/user/WolfRetroarch/.config/retroarch"
ESDE_MEDIA="/opt/apps/wolf/es-de-media"
ESDE_PROFILE="/opt/apps/wolf/profile-data/user/WolfES-DE"
DOLPHIN_CFG="$ESDE_PROFILE/dolphin-emu-standalone"
RA_OVERRIDES="/opt/homelab/docker/services/media-player/wolf/config/retroarch/retroarch-overrides.cfg"
RA_DEFAULT="/opt/apps/wolf/retroarch-default.cfg"
EMU_NANO_CPUS=4000000000
EMU_MEMORY_BYTES=3221225472
UI_NANO_CPUS=1000000000
UI_MEMORY_BYTES=536870912

if ! sudo test -f "$CONFIG"; then
  echo "Error: $CONFIG does not exist - start wolf first (docker compose up -d wolf)"
  exit 1
fi

# App containers (Wolf-UI, WolfRetroarch_*, WolfES-DE_*) only exist while a
# client is connected; stopping wolf with one of them up ends the session.
APP_CONTAINERS="$(sudo docker ps --format '{{.Names}}' | grep '^Wolf' || true)"
if [[ -n "$APP_CONTAINERS" && "${FORCE:-0}" != "1" ]]; then
  echo "Error: a Wolf session is open ($(echo "$APP_CONTAINERS" | tr '\n' ' '))."
  echo "Close Moonlight and run again (or FORCE=1 to skip the check)."
  exit 1
fi

# ES-DE scraper covers/videos (MediaDirectory=/media in the image). Must be
# writable by the app's UID; the ROM folder is read-only.
sudo install -d -o 1000 -g 1000 "$ESDE_MEDIA" "$RA_PROFILE_CFG"
# Docker would create the ES-DE profile's .config as root when mounting
# retroarch inside it, and the app (UID 1000) could not write sway/waybar.
sudo install -d -o 1000 -g 1000 "$ESDE_PROFILE" "$ESDE_PROFILE/.config" "$DOLPHIN_CFG"

# On start the images run "cp -u" of their own retroarch.cfg over ours. This file
# is mounted in its place, and its old date keeps "cp -u" from replacing anything.
sudo install -m 644 "$RA_OVERRIDES" "$RA_DEFAULT"
sudo touch -d 2000-01-01 "$RA_DEFAULT"

# Wolf rewrites config.toml when pairing a client and on startup; stopping it
# first keeps it from overwriting the edit with its in-memory state.
WAS_RUNNING=false
if sudo docker ps --format '{{.Names}}' | grep -qx wolf; then
  WAS_RUNNING=true
  sudo docker stop wolf >/dev/null
  echo "✓ wolf stopped"
fi

sudo cp "$CONFIG" "$CONFIG.bak-$(date +%Y%m%d-%H%M%S)"

sudo WOLFUI_IMAGE="$WOLFUI_IMAGE" RA_IMAGE="$RA_IMAGE" ESDE_IMAGE="$ESDE_IMAGE" \
  RETRO_NAS="$RETRO_NAS" RA_PROFILE_CFG="$RA_PROFILE_CFG" ESDE_MEDIA="$ESDE_MEDIA" \
  DOLPHIN_CFG="$DOLPHIN_CFG" RA_DEFAULT="$RA_DEFAULT" \
  EMU_NANO_CPUS="$EMU_NANO_CPUS" EMU_MEMORY_BYTES="$EMU_MEMORY_BYTES" \
  UI_NANO_CPUS="$UI_NANO_CPUS" UI_MEMORY_BYTES="$UI_MEMORY_BYTES" \
  CONFIG="$CONFIG" python3 - <<'PY'
import json
import os
import re

path = os.environ["CONFIG"]
text = open(path, encoding="utf-8").read()
nas = os.environ["RETRO_NAS"]

# mounts=None keeps the mounts the default config already has (Wolf UI uses
# Wolf's own socket).
APPS = {
    "Wolf UI": {
        "image": os.environ["WOLFUI_IMAGE"],
        "mounts": None,
        "nano_cpus": int(os.environ["UI_NANO_CPUS"]),
        "memory": int(os.environ["UI_MEMORY_BYTES"]),
    },
    "RetroArch": {
        "sys_ptrace": True,
        "image": os.environ["RA_IMAGE"],
        "mounts": [
            f"{nas}/roms:/roms:ro",
            f"{nas}/bios/mame:/bios-mame:ro",
            f"{os.environ['RA_DEFAULT']}:/cfg/retroarch.cfg:ro",
        ],
        "nano_cpus": int(os.environ["EMU_NANO_CPUS"]),
        "memory": int(os.environ["EMU_MEMORY_BYTES"]),
    },
    "EmulationStation": {
        "sys_ptrace": True,
        "image": os.environ["ESDE_IMAGE"],
        "mounts": [
            f"{nas}/roms:/ROMs:ro",
            f"{nas}/bios:/bioses:ro",
            f"{os.environ['RA_PROFILE_CFG']}:/home/retro/.config/retroarch",
            f"{nas}/bios/mame:/bios-mame:ro",
            f"{os.environ['ESDE_MEDIA']}:/media",
            f"{os.environ['DOLPHIN_CFG']}:/home/retro/.config/dolphin-emu",
            f"{os.environ['RA_DEFAULT']}:/cfg/retroarch/retroarch.cfg:ro",
        ],
        "nano_cpus": int(os.environ["EMU_NANO_CPUS"]),
        "memory": int(os.environ["EMU_MEMORY_BYTES"]),
    },
}

TITLE_RE = r"(?m)^\s*title\s*=\s*['\"]([^'\"]*)['\"]"
APP_HEADER_RE = r"^\s*\[\[profiles\.apps\]\]"


def make_patch_json(spec):
    def patch_json(m):
        quote, body = m.group(2), m.group(3)
        # Wolf's default config.toml ends the string with a "\" line (TOML
        # line-ending backslash, which the parser discards); without this the JSON breaks
        body = body.strip().rstrip("\\").strip()
        data = json.loads(body)
        host = data.setdefault("HostConfig", {})
        host["NanoCpus"] = spec["nano_cpus"]
        host["Memory"] = spec["memory"]
        host["MemorySwap"] = spec["memory"]
        # Wolf removes the container on a normal exit; this covers a host reboot
        # or Wolf dying first, which left stopped containers behind.
        host["AutoRemove"] = True
        # A crash wrote core dumps of up to 760 MB into the profile.
        host["Ulimits"] = [{"Name": "core", "Soft": 0, "Hard": 0}]
        # Docker's default seccomp profile allows kcmp only with
        # CAP_SYS_PTRACE; without it Mesa cannot compare DRM fds. Narrower
        # than seccomp=unconfined. See docs/services/wolf/README.md.
        if spec.get("sys_ptrace"):
            caps = host.setdefault("CapAdd", [])
            if "SYS_PTRACE" not in caps:
                caps.append("SYS_PTRACE")
        return f"{m.group(1)}{quote}{json.dumps(data, indent=2)}\n{quote}"
    return patch_json


# Split into blocks at the [[profiles]] / [[profiles.apps]] headers
parts = re.split(r"(?m)^(?=\s*\[\[profiles(?:\.apps)?\]\])", text)

for title, spec in APPS.items():
    idx = [i for i, p in enumerate(parts)
           if re.match(APP_HEADER_RE, p)
           and (t := re.search(TITLE_RE, p)) and t.group(1) == title]
    if len(idx) != 1:
        raise SystemExit(f"Error: expected 1 block for app {title}, found {len(idx)}")
    block = parts[idx[0]]

    block = re.sub(r"(?m)^(\s*image\s*=\s*)['\"][^'\"]*['\"]",
                   lambda m: f"{m.group(1)}'{spec['image']}'", block, count=1)
    if spec["mounts"] is not None:
        mounts = ", ".join(f"'{m}'" for m in spec["mounts"])
        block = re.sub(r"(?m)^(\s*mounts\s*=\s*)\[[^\]]*\]",
                       lambda m: f"{m.group(1)}[ {mounts} ]", block, count=1)

    block, n = re.subn(r"(?s)(base_create_json\s*=\s*)('''|\"\"\")(.*?)\2",
                       make_patch_json(spec), block, count=1)
    if n != 1:
        raise SystemExit(f"Error: base_create_json for {title} not found")

    parts[idx[0]] = block
    print(f"OK: {title} block updated")

# Remove apps not in the list. [[profiles.apps]] blocks always come last in
# each profile (paired_clients comes before [[profiles]]), so dropping a part
# never takes a table of another kind with it.
kept = []
for p in parts:
    if re.match(APP_HEADER_RE, p):
        t = re.search(TITLE_RE, p)
        if t and t.group(1) not in APPS:
            print(f"removed: {t.group(1)}")
            continue
    kept.append(p)

open(path, "w", encoding="utf-8").write("".join(kept))
PY

if [[ "$WAS_RUNNING" == true ]]; then
  sudo docker start wolf >/dev/null
  echo "✓ wolf started"
fi
echo "OK - verify: sudo grep -E \"title = |image = |mounts = \" $CONFIG"
