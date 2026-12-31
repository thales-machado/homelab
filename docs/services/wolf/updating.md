# Updating the Wolf stack

Nothing here updates itself. An update is not done when it is deployed, it is done
when the tests below pass. The reason is 2026-12-30: a core from November 2025
froze every GameCube game, and it took a day to find because Wolf, its beta, the
GPU and `sway` were suspected first ([the freeze](README.md#gamecube-games-freeze-a-deadlock-in-the-dolphin-core)).

## What is pinned, and how a new version shows up

| Part | Pinned in | Follows | Who tells us |
|---|---|---|---|
| Wolf | `docker/services/media-player/wolf/wolf.yaml` | `stable` (monthly release) | Renovate PR, `wolf-image-check` |
| Wolf Den | `docker/services/media-player/wolf-den/wolf-den.yaml` | `stable` | Renovate PR, `wolf-image-check` |
| Wolf UI | `scripts/setup/setup-wolf-config.sh` | `main` | Renovate PR, `wolf-image-check` |
| RetroArch, ES-DE | `scripts/setup/setup-wolf-config.sh` | `fedora` | Renovate PR, `wolf-image-check` |
| Dolphin and MAME cores | `scripts/setup/setup-wolf-retroarch.sh` | libretro nightly | `wolf-image-check`, when older than 90 days |
| Other cores | `scripts/setup/setup-wolf-retroarch.sh` | RetroArch stable pack | nobody: look when RetroArch has a release |

- Renovate opens one PR for all the images ("wolf stack") and never merges it. The
  tag to follow is the `# renovate: TAG` comment after the digest. **It only works
  after the [Renovate app](https://github.com/apps/renovate) is installed on the
  repository**; until then only `wolf-image-check` (monthly) reports.
- Cores are reported by age because the build server publishes a new one every day.
  Update one before that only for a bug it fixes.
- Stay on releases. A beta is for testing one specific fix, with the way back written
  down first.

## Rules

1. **One part at a time**: images, or a core. If something breaks, the culprit is known.
2. **Know the way back before starting**: the old digest is in git, and the old core is
   copied in step 2 of "A core".
3. **No open session**: `docker ps | grep ^Wolf` on urahara must be empty.
4. Read the release notes of every version in between. Look for changes to
   `config.toml` (`config_version`), which Wolf migrates by itself and may not migrate back.

## Images

1. On urahara, `docker pull` each new digest. Wolf shows a download icon for an app
   whose image is missing, and Wolf itself is a multi-GB pull.
2. If Wolf changes: `sudo cp -p /opt/apps/wolf/cfg/config.toml{,.bak-$(date +%Y%m%d)}`.
3. Merge the PR, or change the digest and push. The deploy recreates `wolf` and `wolf-den`.
4. For Wolf UI, RetroArch or ES-DE: `bash /opt/homelab/scripts/setup/setup-wolf-config.sh`
   on urahara. It restarts Wolf.
5. For RetroArch or ES-DE, before anyone opens them: `bash /opt/homelab/scripts/setup/setup-wolf-retroarch.sh`.
   On start, the image copies its own `retroarch.cfg` over ours when the image's file is
   newer. That sends `system_directory` to `~/bioses`, which does not exist, and the cores
   lose their system files (`codehandler.bin missing`). The script restores our settings
   and leaves our file newer.
6. Run the tests below.

Back: restore the old digest, push, run steps 4 and 5 again. If Wolf had migrated
`config.toml`, stop it and restore the copy from step 2 before the push.

## A core

The build server keeps only today's nightly, so keep the file you tested.

1. On urahara, download and test it. Nobody has to play, and it takes about 30 minutes:

   ```bash
   curl -fLo /var/tmp/dolphin.so.zip https://buildbot.libretro.com/nightly/linux/x86_64/latest/dolphin_libretro.so.zip
   bash /opt/homelab/scripts/setup/test-wolf-core.sh /var/tmp/dolphin.so.zip "gc/Mario Kart - Double Dash!! (USA).rvz"
   ```

   It runs the game in throwaway containers with a copy of the profile, first with the
   CPU overloaded and then normally, and ends with `RESULT: PASSED` or `RESULT: FAILED`.
   Use a game that keeps moving by itself (an intro or a demo).
2. Passed: copy the installed core and put the tested file in the cache, under the name
   the script will look for (today's date):

   ```bash
   sudo cp -p /opt/apps/wolf/profile-data/user/WolfRetroarch/.config/retroarch/cores/dolphin_libretro.so /opt/apps/wolf/cache/dolphin_libretro-previous.so
   sudo cp /var/tmp/dolphin.so.zip /opt/apps/wolf/cache/dolphin_libretro-nightly-YYYY-MM-DD.so.zip
   sha256sum /var/tmp/dolphin.so.zip
   ```
3. In `setup-wolf-retroarch.sh`, change `DOLPHIN_NIGHTLY_SHA256` and
   `DOLPHIN_NIGHTLY_CACHE_NAME` (the date in the name is what `wolf-image-check` reads),
   and `DOLPHIN_TAG` to the matching Dolphin release. Push; nothing restarts.
4. `bash /opt/homelab/scripts/setup/setup-wolf-retroarch.sh` on urahara.
5. Run the tests below.

MAME is the same with `mame_libretro.so.zip`, the `MAME_NIGHTLY_*` variables and a MAME ROM.

Back: copy `dolphin_libretro-previous.so` over the installed core, and revert the commit.
Save states made by a newer core may not load in an older one; memory card saves do.

## Tests after any update

Without playing, on urahara:

- `docker logs wolf --since 10m`: encoders found, no `ERROR`, ports 47984, 47989 and 48010 listening.
- `grep -c 'paired_clients\]\]' /opt/apps/wolf/cfg/config.toml`: same number of clients as before.
- `https://wolf-den.lan.thalespm.me` opens after the Authentik login and lists the clients.

Playing, on the TV and then on the PC:

| Check | Passed when |
|---|---|
| Wolf UI opens | the controller moves the selection on the first screen |
| ES-DE and RetroArch open | covers show up, and Start+Select leaves a game |
| One game per emulator touched | picture, sound and controller are right for 5 minutes |
| A long GameCube session | more than 40 minutes with no freeze |
| Save | save, close the app, open it again, the save is there |
| Standalone Dolphin | its controller mapping and hotkeys are still there |

The automatic test only says that a game opens and keeps running. It does not see a wrong
picture, bad sound, the controller or the stream, so it never replaces the table.

If something fails, write down the time and leave the session open: the state of the
frozen process is the evidence. Start from the freeze section of the README, then go back
to the previous version.

Record the result in the commit or PR: what was updated, what was tested and for how long.
