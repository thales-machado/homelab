# Docker runtime

Where Docker services live and how to operate them on the hosts. The host itself (systemd, mounts, sysctl) is in `hosts/HOST/README.md`; each service's runbook is in `docs/services/NAME/README.md`.

## docker/services/ structure

`platform/` · `observability/` · `automation/` · `content/` · `finance/` · `media-player/` · `integration/` · `smart-home/` · `utilities/`

Each fragment `docker/services/<category>/<service>/<service>.yaml` is self-contained.

## Host entry points

- Each host's entry point is `docker/hosts/<host>/compose.yaml`, whose `include:` list points to fragments in `docker/services/`. Run Compose commands from inside `docker/hosts/<host>/`.
- The repo is checked out at `/opt/homelab` on each host. Each host's real `.env` lives at `/opt/homelab/docker/hosts/<host>/.env` and is never committed (see `docker/hosts/<host>/.env.example`).

## Host operations

- **Traefik label change** → `docker compose up -d --force-recreate <service>`. A change to the file provider (`docker/services/platform/networking/traefik/config/dynamic/`) hot-reloads, but that directory is **copied**, not bind-mounted from the repo: after `git pull`, run `bash scripts/setup/setup-traefik-config.sh` on zangetsu.
- **Editing a host's `.env` recreates every container on it.** `env_file: ${HOMELAB_ENV}` injects the whole file into each service's environment, so changing one variable changes every container's config hash and the next `docker compose up -d`, a Komodo deploy included, recreates all of them: Pi-hole and the LAN's DNS with them. ([incident 2026-11-19](../docs/incidents/2026-11-19-env-edit-recreated-every-container.md)) It also means the opposite surprise: adding `depends_on` to a fragment recreates nothing, because orchestration order is not part of a container's config. Batch `.env` edits rather than pushing them one at a time.

- **Direct bind mount vs copy**: most services mount `./<folder>` from their own fragment, so `git pull` is enough. A few (`homepage`, `victoriametrics`) mount from `/opt/apps/`, outside the repo, and need their config copied there after `git pull`, with the `homelab-cp` function from `scripts/shell/homelab-functions.sh`. Check the fragment's `volumes:` when unsure.
- **Single-file bind mounts** (e.g. `keepalived.conf`, the Komodo Periphery config): `git pull` or a setup script rewrites the file with a new inode, and the container keeps serving the old one. Always `docker compose up -d --force-recreate <service>`, never just `restart`. Whole-directory bind mounts are not affected.
- **`--force-recreate <service>` also recreates that service's `depends_on`.** Confirmed on zangetsu: recreating `watchtower` took `docker-socket-proxy` with it, while the same command on urahara touched only `watchtower`, because the proxy was already up there. Add `--no-deps` when the intent is to recreate exactly one container, which is the case for a changed `.env` or a rewritten single-file mount.
