#!/bin/bash
# Provisions Wolf's persistent RetroArch profile (urahara): cores, .info files,
# Dolphin Sys, shaders, PS2 BIOS, core options, hotkeys and per-core overrides.
# The GoW image ships with no cores and no .info files, so all of it lives here.
# Everything is pinned (version/commit/sha256). Idempotent, needs sudo.
# Refuses to run with a Wolf session open (FORCE=1 to skip). Edit CORES to
# add/remove a core.
set -euo pipefail

REPO_DIR="/opt/homelab"
WOLF_DIR="/opt/apps/wolf"
PROFILE="$WOLF_DIR/profile-data/user/WolfRetroarch/.config/retroarch"
CACHE="$WOLF_DIR/cache"
OPTS_SRC="$REPO_DIR/docker/services/media-player/wolf/config/core-options"
BIOS_SRC="/mnt/games-4tb/retro/bios/pcsx2"
APP_UID=1000
APP_GID=1000

# The image Wolf runs, here only for its 7za.
RA_IMAGE="$(grep -oE 'ghcr.io/games-on-whales/retroarch@sha256:[0-9a-f]{64}' "$REPO_DIR/scripts/setup/setup-wolf-config.sh")"
CORES_URL="https://buildbot.libretro.com/stable/1.22.2/linux/x86_64/RetroArch_cores.7z"
CORES_SHA256="4b7ed8dc97d4bf035fce182c64b5658c7662e2e9e5d42129538afbd4b6096307"
INFO_TAG="v1.22.2"
# MAME: stable pack is stuck old, so this uses buildbot "nightly", which only
# serves "latest" - cached by date, pinned by sha256. To bump: delete cache,
# rerun, test, update sha256/date.
MAME_NIGHTLY_URL="https://buildbot.libretro.com/nightly/linux/x86_64/latest/mame_libretro.so.zip"
MAME_NIGHTLY_SHA256="c1b9fd748fe621b957f9738d6585adc957d6cedb0c97a9f7d55d516ec4776af5"
MAME_NIGHTLY_CACHE_NAME="mame_libretro-nightly-2026-12-30.so.zip"  # MAME 0.289 (cc989eb6)
# Dolphin: the stable pack's core deadlocks in dual core (libretro/dolphin#462,
# fixed in #523). Nightly under the same rules as MAME; see the wolf README.
DOLPHIN_NIGHTLY_URL="https://buildbot.libretro.com/nightly/linux/x86_64/latest/dolphin_libretro.so.zip"
DOLPHIN_NIGHTLY_SHA256="a11c47202c796924a65ce01f71996f675c442e6ce912cda9e925090169841137"
DOLPHIN_NIGHTLY_CACHE_NAME="dolphin_libretro-nightly-2026-12-30.so.zip"  # 2612-153 (cbca99b2)
DOLPHIN_TAG="2612"
# Beetle PSX (ES-DE's default for PS1): only newer builds bring OpenBIOS, the
# stable pack's stops at "Firmware is missing". Same rules as MAME.
PSX_NIGHTLY_URL="https://buildbot.libretro.com/nightly/linux/x86_64/latest/mednafen_psx_libretro.so.zip"
PSX_NIGHTLY_SHA256="59593805ee38c525a68122e03715cca823696156aaf427eff9f6cf303ded162d"
PSX_NIGHTLY_CACHE_NAME="mednafen_psx_libretro-nightly-2026-12-30.so.zip"
PSX_HW_NIGHTLY_URL="https://buildbot.libretro.com/nightly/linux/x86_64/latest/mednafen_psx_hw_libretro.so.zip"
PSX_HW_NIGHTLY_SHA256="1176a32a82fe699a9d3f9d0a436eb55c6aa6c449556fd3e61665c876bb7f9ba9"
PSX_HW_NIGHTLY_CACHE_NAME="mednafen_psx_hw_libretro-nightly-2026-12-30.so.zip"
SHADERS_COMMIT="f8e23ff880668f0f0e837a05a316534d82a7f31b"
# LRPS2 GameIndex.yaml: per-game fixes; without it some games render broken.
GAMEINDEX_COMMIT="6eabf2242d451ee2e6d52b1e3f10efb77143ed05"
GAMEINDEX_SHA256="371f2f310e652c955b0553480d227409efeed5a4cc1b1bbfc4e00c6d5c9f5d6c"

# One core per system. BIOS for swanstation/saturn/melonds/flycast/ppsspp is
# not provisioned here. MAME is installed separately (see MAME_NIGHTLY_*).
CORES=(
  mesen fceumm nestopia
  snes9x
  genesis_plus_gx picodrive
  gambatte mgba
  pcsx_rearmed swanstation
  mupen64plus_next
  melonds desmume
  ppsspp
  flycast
  mednafen_saturn
  fbneo mame2003 mame2003_plus mame2010
  dolphin
  pcsx2
)

# 2D cores get Run-Ahead, CRT shader and auto save state (3D cores do not:
# Run-Ahead doubles the cost). Names = corename from the .info.
CORE_DIRS_2D=("Snes9x" "Mesen" "FCEUmm" "Nestopia" "Genesis Plus GX" "PicoDrive" "Gambatte" "mGBA")
CORE_DIRS_SHADER_ONLY=("FinalBurn Neo")
# Consoles played with the stick: made playable on a SNES controller.
CORE_DIRS_STICK=("Mupen64Plus-Next" "dolphin-emu")
CFG_SRC="$REPO_DIR/docker/services/media-player/wolf/config/retroarch"
CORE_OVR_SRC="$REPO_DIR/docker/services/media-player/wolf/config/core-overrides"
ESDE_GAMELISTS="$WOLF_DIR/profile-data/user/WolfES-DE/ES-DE/gamelists"
ALT_EMULATORS="$REPO_DIR/docker/services/media-player/wolf/config/es-de/alternative-emulators.txt"
PAD_SRC="$REPO_DIR/docker/services/media-player/wolf/config"

as_app() { sudo install -d -o "$APP_UID" -g "$APP_GID" "$@"; }

# RetroArch rewrites its .cfg/.opt files on exit: an open session would undo the merge.
APP_CONTAINERS="$(sudo docker ps --format '{{.Names}}' | grep '^Wolf' || true)"
if [[ -n "$APP_CONTAINERS" && "${FORCE:-0}" != "1" ]]; then
  echo "Error: a Wolf session is open ($(echo "$APP_CONTAINERS" | tr '\n' ' '))."
  echo "Close Moonlight and run again (or FORCE=1 to skip the check)."
  exit 1
fi

download() {
  local url="$1" dest="$2" sha="${3:-}"
  if [[ -f "$dest" && -n "$sha" ]] && echo "$sha  $dest" | sha256sum -c --status; then
    echo "✓ cache ok: $(basename "$dest")"
    return
  fi
  sudo curl -fsSL -o "$dest" "$url"
  if [[ -n "$sha" ]]; then
    echo "$sha  $dest" | sha256sum -c --status || {
      echo "Error: sha256 mismatch for $(basename "$dest")"
      exit 1
    }
  fi
  echo "✓ downloaded: $(basename "$dest")"
}

merge_opts() {
  local src="$1" dst="$2" line key
  as_app "$(dirname "$dst")"
  sudo touch "$dst"
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    key="${line%% = *}"
    if sudo grep -q "^${key} = " "$dst"; then
      sudo sed -i "s|^${key} = .*|${line}|" "$dst"
    else
      echo "$line" | sudo tee -a "$dst" >/dev/null
    fi
  done < "$src"
  echo "✓ options applied: $dst"
}

as_app "$WOLF_DIR/profile-data/user/WolfRetroarch/.config" "$PROFILE" \
  "$PROFILE/cores" "$PROFILE/shaders/shaders_glsl" \
  "$PROFILE/system/dolphin-emu" "$PROFILE/system/pcsx2/bios" "$PROFILE/system/pcsx2/resources"
sudo install -d -m 755 "$CACHE"

# MAME BIOS is mounted at /bios-mame; a symlink avoids ES-DE's chown -R on it.
as_app "$PROFILE/system/mame"
if [[ -e "$PROFILE/system/mame/bios" && ! -L "$PROFILE/system/mame/bios" ]]; then
  echo "Error: $PROFILE/system/mame/bios exists and is not a symlink - remove it manually"
  exit 1
fi
sudo ln -sfn /bios-mame "$PROFILE/system/mame/bios"
sudo chown -h "$APP_UID:$APP_GID" "$PROFILE/system/mame/bios"
echo "✓ symlink system/mame/bios -> /bios-mame"

# --- Cores (buildbot stable pack, matching the image's RetroArch version) ---
download "$CORES_URL" "$CACHE/RetroArch_cores.7z" "$CORES_SHA256"
PATTERNS=()
for core in "${CORES[@]}"; do
  PATTERNS+=("${core}_libretro.so")
done
# 7za from the RetroArch image: no new host dependency. -r
# matches at any depth ("*/cores/" didn't). -mmt=1: multithreaded p7zip
# intermittently CRC-fails on random files in the solid block.
sudo docker run --rm --entrypoint 7za \
  -v "$CACHE:/in:ro" -v "$PROFILE/cores:/out" "$RA_IMAGE" \
  e -y -r -mmt=1 -o/out /in/RetroArch_cores.7z "${PATTERNS[@]}" >/dev/null
for core in "${CORES[@]}"; do
  sudo test -f "$PROFILE/cores/${core}_libretro.so" || {
    echo "Error: core ${core} was not extracted from the package"
    exit 1
  }
done
echo "✓ cores extracted: ${#CORES[@]}"

# --- Core .info files (without them the file browser filters out every ROM) ---
download "https://github.com/libretro/libretro-core-info/archive/refs/tags/${INFO_TAG}.tar.gz" \
  "$CACHE/libretro-core-info-${INFO_TAG}.tar.gz"
INFO_PATTERNS=()
for core in "${CORES[@]}"; do
  INFO_PATTERNS+=("*/${core}_libretro.info")
done
sudo tar -xzf "$CACHE/libretro-core-info-${INFO_TAG}.tar.gz" \
  --strip-components=1 -C "$PROFILE/cores" --wildcards "${INFO_PATTERNS[@]}"
# mame_libretro.info is version-independent, so it comes from the pinned pack.
sudo tar -xzf "$CACHE/libretro-core-info-${INFO_TAG}.tar.gz" \
  --strip-components=1 -C "$PROFILE/cores" --wildcards "*/mame_libretro.info"
echo "✓ .info files extracted"

# --- MAME core (nightly, see MAME_NIGHTLY_* at the top) ---
download "$MAME_NIGHTLY_URL" "$CACHE/$MAME_NIGHTLY_CACHE_NAME" "$MAME_NIGHTLY_SHA256"
sudo docker run --rm --entrypoint 7za \
  -v "$CACHE:/in:ro" -v "$PROFILE/cores:/out" "$RA_IMAGE" \
  e -y -mmt=1 -o/out "/in/$MAME_NIGHTLY_CACHE_NAME" mame_libretro.so >/dev/null
sudo test -f "$PROFILE/cores/mame_libretro.so" || {
  echo "Error: mame_libretro.so was not extracted from the nightly package"
  exit 1
}
echo "✓ mame core (nightly) extracted"

# --- Dolphin core (nightly, replaces the one from the stable pack) ---
download "$DOLPHIN_NIGHTLY_URL" "$CACHE/$DOLPHIN_NIGHTLY_CACHE_NAME" "$DOLPHIN_NIGHTLY_SHA256"
sudo docker run --rm --entrypoint 7za \
  -v "$CACHE:/in:ro" -v "$PROFILE/cores:/out" "$RA_IMAGE" \
  e -y -mmt=1 -o/out "/in/$DOLPHIN_NIGHTLY_CACHE_NAME" dolphin_libretro.so >/dev/null
echo "✓ dolphin core (nightly) extracted"

# --- Beetle PSX cores (nightly, see PSX_NIGHTLY_* at the top) ---
download "$PSX_NIGHTLY_URL" "$CACHE/$PSX_NIGHTLY_CACHE_NAME" "$PSX_NIGHTLY_SHA256"
download "$PSX_HW_NIGHTLY_URL" "$CACHE/$PSX_HW_NIGHTLY_CACHE_NAME" "$PSX_HW_NIGHTLY_SHA256"
for zip in "$PSX_NIGHTLY_CACHE_NAME" "$PSX_HW_NIGHTLY_CACHE_NAME"; do
  sudo docker run --rm --entrypoint 7za \
    -v "$CACHE:/in:ro" -v "$PROFILE/cores:/out" "$RA_IMAGE" \
    e -y -mmt=1 -o/out "/in/$zip" "${zip%%-nightly*}.so" >/dev/null
done
sudo tar -xzf "$CACHE/libretro-core-info-${INFO_TAG}.tar.gz" --strip-components=1 \
  -C "$PROFILE/cores" --wildcards "*/mednafen_psx_libretro.info" "*/mednafen_psx_hw_libretro.info"
echo "✓ Beetle PSX cores (nightly) extracted"

# --- Dolphin Sys (codehandler.bin etc.; the core requires the folder) ---
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
git clone -q --depth 1 --branch "$DOLPHIN_TAG" --filter=blob:none --sparse \
  https://github.com/dolphin-emu/dolphin "$TMP_DIR/dolphin"
git -C "$TMP_DIR/dolphin" sparse-checkout set Data/Sys
sudo rm -rf "$PROFILE/system/dolphin-emu/Sys"
sudo cp -r "$TMP_DIR/dolphin/Data/Sys" "$PROFILE/system/dolphin-emu/Sys"
echo "✓ Dolphin Sys (tag $DOLPHIN_TAG)"

# --- GLSL shaders (RetroArch's video driver here is gl) ---
download "https://github.com/libretro/glsl-shaders/archive/${SHADERS_COMMIT}.tar.gz" \
  "$CACHE/glsl-shaders-${SHADERS_COMMIT}.tar.gz"
sudo tar -xzf "$CACHE/glsl-shaders-${SHADERS_COMMIT}.tar.gz" \
  --strip-components=1 -C "$PROFILE/shaders/shaders_glsl"
echo "✓ GLSL shaders"

# --- PS2 BIOS (from the NAS, dumped from the owner's console) ---
# Only loose files at the folder root (per-region subfolders, if any, are skipped).
if [[ -n "$(find "$BIOS_SRC" -maxdepth 1 -type f 2>/dev/null | head -1)" ]]; then
  find "$BIOS_SRC" -maxdepth 1 -type f -exec sudo cp -u {} "$PROFILE/system/pcsx2/bios/" \;
  echo "✓ PS2 BIOS copied from $BIOS_SRC"
else
  echo "! no BIOS in $BIOS_SRC - the PS2 core will not start until the files are placed there"
fi

# --- LRPS2 GameIndex.yaml (per-game hardware fixes; pinned by commit + sha256) ---
download "https://raw.githubusercontent.com/libretro/ps2/${GAMEINDEX_COMMIT}/bin/resources/GameIndex.yaml" \
  "$CACHE/GameIndex-${GAMEINDEX_COMMIT}.yaml" "$GAMEINDEX_SHA256"
sudo install -o "$APP_UID" -g "$APP_GID" -m 644 "$CACHE/GameIndex-${GAMEINDEX_COMMIT}.yaml" \
  "$PROFILE/system/pcsx2/resources/GameIndex.yaml"
echo "✓ LRPS2 GameIndex.yaml (commit ${GAMEINDEX_COMMIT:0:8})"

# --- Core options (merge: only the versioned keys, the rest stays as is) ---
merge_opts "$OPTS_SRC/LRPS2.opt" "$PROFILE/config/LRPS2/LRPS2.opt"
merge_opts "$OPTS_SRC/dolphin-emu.opt" "$PROFILE/config/dolphin-emu/dolphin-emu.opt"

# --- Global retroarch.cfg (exit/menu hotkey on the controller) ---
# merge_opts works here too: retroarch.cfg uses the same key = "value" format.
merge_opts "$CFG_SRC/retroarch-overrides.cfg" "$PROFILE/retroarch.cfg"

# --- Per-core overrides (config/<corename>/<corename>.cfg and .glslp) ---
# RetroArch automatically loads a .glslp with this name for the core.
for dir in "${CORE_DIRS_2D[@]}"; do
  merge_opts "$CORE_OVR_SRC/cores-2d.cfg" "$PROFILE/config/$dir/$dir.cfg"
done
for dir in "${CORE_DIRS_2D[@]}" "${CORE_DIRS_SHADER_ONLY[@]}"; do
  as_app "$PROFILE/config/$dir"
  sudo install -o "$APP_UID" -g "$APP_GID" -m 644 \
    "$CORE_OVR_SRC/crt-shader.glslp" "$PROFILE/config/$dir/$dir.glslp"
done
for dir in "${CORE_DIRS_STICK[@]}"; do
  merge_opts "$CORE_OVR_SRC/cores-stick.cfg" "$PROFILE/config/$dir/$dir.cfg"
  as_app "$PROFILE/config/remaps" "$PROFILE/config/remaps/$dir"
  sudo install -o "$APP_UID" -g "$APP_GID" -m 644 \
    "$PAD_SRC/remaps/$dir.rmp" "$PROFILE/config/remaps/$dir/$dir.rmp"
done
as_app "$PROFILE/autoconfig" "$PROFILE/autoconfig/udev"
sudo install -o "$APP_UID" -g "$APP_GID" -m 644 \
  "$PAD_SRC/autoconfig/Wolf_X-Box_One_virtual_pad.cfg" "$PROFILE/autoconfig/udev/"
echo "✓ per-core overrides applied"

# --- Emulator ES-DE opens each system or game with ---
# As the app's user: the folder is writable by the app, so root must not follow it.
sudo -u "#$APP_UID" GAMELISTS="$ESDE_GAMELISTS" LIST="$ALT_EMULATORS" python3 - <<'PY'
import os
import re
import shutil
from xml.sax.saxutils import escape

wanted = {}
for raw in open(os.environ["LIST"], encoding="utf-8"):
    line = raw.strip()
    if line and not line.startswith("#"):
        target, label = line.split(None, 1)
        system, _, game = target.partition("/")
        wanted.setdefault(system, {})[game] = label

for system, labels in wanted.items():
    path = f"{os.environ['GAMELISTS']}/{system}/gamelist.xml"
    if not os.path.exists(path):
        print(f"skipped: {system} has no gamelist yet")
        continue
    old = text = open(path, encoding="utf-8").read()
    for game, label in labels.items():
        if not game:
            block = f"<alternativeEmulator>\n\t<label>{escape(label)}</label>\n</alternativeEmulator>\n"
            text = re.sub(r"<alternativeEmulator>.*?</alternativeEmulator>\n?", "", text, flags=re.S)
            text = text.replace("<gameList>", block + "<gameList>", 1)
            continue
        entry = re.search(rf"<game>\s*<path>\./{re.escape(escape(game))}</path>.*?</game>", text, re.S)
        if not entry:
            # Not scraped yet; ES-DE fills in the name.
            entry = f"\t<game>\n\t\t<path>./{escape(game)}</path>\n\t\t<altemulator>{escape(label)}</altemulator>\n\t</game>\n"
            text = text.replace("</gameList>", entry + "</gameList>", 1)
            continue
        body = re.sub(r"\s*<altemulator>.*?</altemulator>", "", entry[0], flags=re.S)
        body = body.replace("</path>", f"</path>\n\t\t<altemulator>{escape(label)}</altemulator>", 1)
        text = text.replace(entry[0], body, 1)
    if text != old:
        shutil.copy2(path, path + ".bak")
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
    print(f"✓ {system}: {len(labels)} emulator choice(s)")
PY

sudo chown -R "$APP_UID:$APP_GID" "$WOLF_DIR/profile-data/user/WolfRetroarch"
echo "OK - open RetroArch from Wolf UI and use Load Core/Load Content."
