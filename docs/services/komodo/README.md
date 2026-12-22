---
service: komodo
runtime: docker
host: zangetsu (Core); Periphery on every host
compose: docker/services/platform/management/komodo/
backup: postgres dump zangetsu 02:35 + restic zangetsu 02:40
agent:
  restart: never      # recreating Core or Periphery kills the deploy that is running
  update: never       # manual only, outside Komodo (see below)
  config: approval
  data: never
---

# Komodo (multi-host Docker management)

Core runs only on zangetsu (`docker/services/platform/management/komodo/komodo.yaml`: postgres + ferretdb + core). Periphery is host-agnostic, one agent per host (`docker/services/platform/management/komodo/periphery.yaml`). Deploys come from GitHub Actions (`.github/workflows/ci.yaml`, after the validation jobs pass), which calls the `/listener/github/stack/<id>/deploy` webhook for both hosts on every push to `main`. There is no path filter: a deploy makes Periphery pull into `/opt/homelab` and run `docker compose up -d`, and Compose recreates only the services whose config hash changed, so a push touching only `scripts/` or documentation recreates nothing. Filtering by each host's `include:` was tried and removed on 2026-11-19: it left `/opt/homelab` at whatever commit last happened to match that host, and the only manual fix is a `git pull` on the host, which fails because Periphery writes as root (see below). Routing those pushes to `/refresh` instead does not work either: `RefreshStackCache` updates Komodo's own clone, never the host's.

**`komodo-core` and `komodo-periphery` must NEVER be in the `include:` of the `compose.yaml` that the `homelab-<host>` Stack itself manages.** A real `DeployStack` recreating the Core or Periphery container kills the very process running the deploy: Periphery runs `docker compose` as its own subprocess, and Core tracks the deploy's progress inside itself. What this looked like in production: half the host's containers stuck in `Created` (never reaching `Started`, and `restart: unless-stopped` does not help because the container never existed long enough to have a restart policy applied), with the Stack stuck in `DOWN` / `0 Services` and the update "Complete" with `success:false` forever, logging `"Komodo shutdown during execution"` or simply losing the Periphery process.

**Removing them from `include:` is not enough**, which was tested and confirmed: the container still carried the Stack's `com.docker.compose.project` (`homelab`, inherited from the Stack's `project_name:`), and Komodo operates at the **Compose project** level, not only on the declared files. The fix is that `hosts/<host>/komodo-periphery.yaml` and `hosts/zangetsu/komodo-core.yaml` are **their own Compose projects** (`name: komodo-periphery` / `name: komodo-core`, `networks: cloudflare-net: external: true`, and an `include:` of only the relevant fragments, never the main `compose.yaml`, which would drag the whole `homelab` project along). Deploying or updating those two is **always manual**, never through Komodo or a webhook:

```bash
cd hosts/<host> && docker compose -f komodo-periphery.yaml up -d
cd hosts/zangetsu && docker compose -f komodo-core.yaml up -d   # zangetsu only
```

urahara has one extra override included from inside its own `komodo-periphery.yaml` (the published port, `komodo-periphery-port.yaml`). Do not confuse it with the host's main `compose.yaml`.

Consequence: `komodo-core` can no longer have `depends_on: dockflare`, since `depends_on` does not work across projects. It was removed from `komodo.yaml`, and `dockflare` is up persistently well before Core needs it.

**Known bug (Komodo 2.3.2, still present in 2.3.3): do not use `DeployStackIfChanged`.** It hangs forever, with no error, no log and no persisted update, on a Stack whose `compose.yaml` is `include:`-heavy, both through the webhook and through a direct `/execute` API call. `RefreshStackCache` alone works fine on 2.3.3 (clone and diff are ok), but `DeployStackIfChanged` hangs anyway, and intermittently enough to fool you: it worked in 2 of 3 runs before hanging on the third, with a real `mem_limit` diff. **Both Stacks use `webhook_force_deploy: true`.** "Force" there means deploying without diffing first; it is not `docker compose --force-recreate`, and a deploy carrying a real `nebula-sync.yaml` change recreated zero of 39 containers on 2026-11-19 because `depends_on` is not part of a container's config. What does recreate every container on a host is editing its `.env`, since `env_file: ${HOMELAB_ENV}` puts the whole file in each service's environment. Do not revisit that without reproducing a controlled test several times in a row first, with a real diff rather than just `RefreshStackCache`. Keep Core and Periphery on the same version (`docker compose pull <service> && docker compose up -d --force-recreate <service>`; `--force-recreate` alone does **not** pull a new image).

**Webhook secret**: an empty `webhook_secret` on the Stack falls back to the Core's global `KOMODO_WEBHOOK_SECRET`, so a per-Stack override is only needed for a dedicated secret (`homelab-urahara` has one). The GitHub Actions secret (`KOMODO_HOMELAB_<HOST>_WEBHOOK_SECRET`) must match whichever the Stack actually uses. A mismatch makes `curl -f` fail with exit 22 (HTTP 4xx) in the Actions job, silently until someone opens the run.

**The Stack's `repo` must match the real name on GitHub.** Each Stack has a fixed `repo`, and on every deploy Periphery runs `git remote set-url` plus a reset in `/opt/homelab` against it, overwriting whatever remote was set by hand on the host. When the repository was renamed and a new, almost empty repository took the old name, every deploy emptied `/opt/homelab` on both hosts. Containers recreated in that window got their single-file bind mounts as **directories** (Docker creates a missing path as a directory) and broke on the next reboot with `not a directory: Are you trying to mount a directory onto a file`. When renaming the repository: `UpdateStack` on both Stacks (`config.repo`) **before** the next push, then `--force-recreate` every container with a bind mount from a repo subfolder.

**The Stack's Run Directory is a path inside the clone, and git does not update it.** Komodo runs `docker compose` from `<clone_path>/<run_directory>`, so that field has to match wherever the host's entry point actually lives in the repo. It is Stack configuration, held by Core, not a file under version control: a commit that moves the entry point changes the repo and leaves the Stack pointing at a path that no longer exists, and the next deploy fails looking for a `compose.yaml` that moved. When `hosts/<host>/` became `docker/hosts/<host>/` on 2026-11-19, both Stacks needed their Run Directory changed by hand. The same happened when it moved back to `hosts/<host>/` on 2026-12-02. Order matters: change it on both Stacks first, then push the move. Doing it the other way leaves a window where every deploy fails, and the fix is the same edit anyway.

**A `container_name` conflict leaves the whole host in `Created`.** `docker compose up -d` recreates everything first and only then starts it, so if creating a single container fails (for example `Conflict. The container name "/<name>" is already in use`, from a container created by hand with `docker run` and no Compose labels), Compose aborts and **every** already-recreated container sits in `Created`: Pi-hole, Traefik, the tunnel. `DeployStack` returns `success:false`. Fix: rename or remove the orphan container and run `docker compose up -d` again. A container left with a hash prefix (`<id>_grafana`) is the service's only instance, so just `docker rename` it back.

**Periphery writes `/opt/homelab` as root, so a manual `git pull` on the host fails.** Every deploy runs git inside the Periphery container, which runs as root, and files it rewrites end up owned by root while the directory belongs to `keydrop`. A later `git pull` in an SSH session then dies with `error: unable to unlink old '<path>': Permission denied`, sometimes after already aborting on untracked files Komodo left behind. Recovery, in this order: `sudo chown -R keydrop:keydrop /opt/homelab`, then `git fetch && git reset --hard origin/main`. Prefer not to need it: pushing is what updates the host, and `git ls-remote origin main` compares the host against `main` without writing anything.

**`git` "dubious ownership"**: a Stack in native git-clone mode (`clone_path=/opt/homelab`, writing straight into the repo's real path) needs `GIT_CONFIG_COUNT` / `GIT_CONFIG_KEY_N` / `GIT_CONFIG_VALUE_N=safe.directory` in Periphery's `environment:` (the equivalent of `git config --global --add safe.directory`, without depending on a persisted `.gitconfig`). Without it, `git remote set-url` and clone fail with "detected dubious ownership", because `/opt/homelab` on the host belongs to `keydrop` while Periphery runs as root inside the container.

## Periphery environment

Three settings exist because of a production failure, all silent:

**`PERIPHERY_PASSKEYS` must equal Core's `KOMODO_PASSKEY`.** Without it the Noise handshake never completes: the container starts normally, the Server never reaches "Ok" in the UI, and `core.pub` is never written to `/config/keys`. The public-key exchange itself is automatic (TOFU) but only runs after the passkey authenticates the connection.

**`PERIPHERY_SERVER_ENABLED=true` is required alongside `PERIPHERY_CORE_ADDRESS`.** Setting `core_address` (outbound mode) disables the inbound server on port 8120 by default, but Core always connects *directly* to the Server address set in the UI to read status and stats. With inbound off, 8120 never listens and the Server stays "NotOk" (connection refused) even while the outbound channel works. Both modes must coexist.

**`HOMELAB_ENV` has to be passed into Periphery explicitly.** A native git-clone Stack runs `docker compose` as a subprocess inside the Periphery container, where `${HOMELAB_ENV}` is empty (on the host it only exists through `/etc/environment`, i.e. in human SSH sessions). Every fragment's `env_file: - ${HOMELAB_ENV}` then fails with `env file not found: stat : no file directory`.

`PERIPHERY_CORE_ADDRESS` and `PERIPHERY_CONNECT_AS` differ per host (container name on the same Docker network on zangetsu, LAN-published `IP:port` on urahara), so each host sets them in its own `.env`, like `PIHOLE_STATIC_IP`.

`GIT_CONFIG_*` does not merge across fragments: a host override that redeclares `environment:` must repeat the whole `safe.directory` trio.

Periphery mounts the Docker socket directly, with no `docker-socket-proxy`, because it needs read-write control (start, stop, deploy).

## Rules summary

Komodo Core runs only on zangetsu (`docker/services/platform/management/komodo/komodo.yaml`); Periphery runs on every host (`periphery.yaml`). GitHub Actions calls each host's Stack webhook only when the push touches that host's `include:`. Full details: `docs/services/komodo/README.md`.

- A deploy that recreates Core or Periphery kills the process running the deploy (containers left in `Created`, Stack stuck in `DOWN`). Removing them from `include:` is not enough, because Komodo works at the Compose **project** level. So `hosts/<host>/komodo-periphery.yaml` and `hosts/zangetsu/komodo-core.yaml` are **separate Compose projects** (`name: komodo-periphery` / `name: komodo-core`, `cloudflare-net` as `external: true`), always deployed manually:

  ```bash
  cd hosts/<host> && docker compose -f komodo-periphery.yaml up -d
  cd hosts/zangetsu && docker compose -f komodo-core.yaml up -d
  ```

  Because Periphery is its own project, Watchtower can recreate it without colliding with a Komodo deploy in progress.
- Never use `DeployStackIfChanged` (intermittent silent hang on `include:`-heavy stacks, still present in 2.3.3). Both Stacks use `webhook_force_deploy: true`.
- Keep Core and Periphery on the same version. Upgrade with `pull` before `--force-recreate` (recreate alone does not pull).
- Each Stack's webhook secret must match the GitHub Actions secret `KOMODO_HOMELAB_<HOST>_WEBHOOK_SECRET`; a mismatch fails only as exit 22 in the Actions run.

## Periphery `pids_limit`

**`pids_limit` on an agent scales with the host, not with the service.**
Komodo Periphery collects stats from every container every 30 seconds and runs
`docker compose` over the whole stack on deploy, so its thread use grows as
containers are added. At the ordinary 128 every deploy was silently lost
([incident 2026-11-23](../../incidents/2026-11-23-komodo-deploys-lost-pids-limit.md)). The symptom to recognise is `pthread_create failed: Resource
temporarily unavailable`, and `docker exec` into the container failing with
`unable to spawn stage-1`. Core was at 127/128 too. Checking is one command:
`docker stats --no-stream --format '{{.Name}} {{.PIDs}}'`.

## Core `init: true` and login

- Core does not reap the `git` processes it spawns. On 2026-12-18 it held 509
  zombies against `pids_limit: 512` (`sh: Cannot fork` on `docker exec`), six days
  after its last start. `init: true` puts tini as PID 1, which reaps them; raising
  `pids_limit` again would only move the date.
- Login is through Authentik (OIDC, `KOMODO_OIDC_*`, only `homelab-admins`, made
  admin). The local admin (`KOMODO_INIT_ADMIN_*`) stays as break-glass.
- Both live in `komodo.yaml`, which no Stack deploys: they apply only with the
  manual `docker compose -f komodo-core.yaml up -d` above.
