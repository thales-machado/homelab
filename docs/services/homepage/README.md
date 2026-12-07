---
service: homepage
runtime: docker
host: zangetsu
compose: docker/services/utilities/homepage/
backup: restic zangetsu 02:40
agent:
  restart: free
  update: approval
  config: approval
  data: never
---

# Homepage

Configured through files in `docker/services/utilities/homepage/config/`; it does **not** use Docker labels.

- A service with a UI gets an entry in `services.yaml` in the right group. Services with no useful UI (databases, Redis, exporters) are not added.
- `docker.yaml` has one block per host, each through that host's `docker-socket-proxy:2375`.
- Widget credentials: every variable Homepage consumes is named `HOMEPAGE_VAR_<SERVICE>_<FUNCTION>`, declared in `homepage.yaml`'s `environment:` and mapped from the `.env` variable (which follows the normal naming, without the prefix). The `HOMEPAGE_VAR_` prefix never appears in `.env`.
- API tokens for app widgets can only be generated after that app's initial onboarding; until then the variable stays empty in `.env`.
- A widget never uses the admin login: each one gets a credential of its own,
  read-only, stored in OpenBao `kv/hosts/zangetsu/homepage` (rule in
  `docs/conventions/env.md`). A widget whose API has no read-only credential is
  left out: Grafana (its widget needs `/api/admin/stats`, server admin only)
  and qBittorrent (one user). Their cards keep the link and container status.
