# Secrets and .env

## Secrets

**Secrets**: one file per fragment, `hosts/<host>/env/<service>.env` (gitignored, mode 600, only on the host), attached to the fragment's `include:` entry:

```yaml
include:
  - path: ../../docker/services/<category>/<service>/<service>.yaml
    env_file: env/<service>.env
```

- The include's `env_file` only feeds `${VAR}` interpolation of that fragment. A container gets a variable only if its own `environment:` lists it. Never `env_file: ${HOMELAB_ENV}` in a service.
- `env/<service>.env.example` (committed, no values) lists the keys. **Who writes the real file**: for a service with a secret, `bao-agent` renders it from OpenBao (template in `hosts/<host>/bao-agent/templates/<service>.env.ctmpl`, see [operations/secrets.md](../operations/secrets.md)); for a config-only service, `scripts/setup/split-env.sh <host> --check|--apply` copies it from the host's `.env` and skips any service that has a template. A missing file fails the whole deploy: create it before pushing.
- A key in the host's `.env` overrides the same key in `env/<service>.env`. The `.env` keeps only the "ops env": `TZ` and what scripts, DAGs, Terraform and the Komodo projects read. A service secret never goes there.
- n8n: a workflow that reads `$env.X` needs X in n8n's `environment:`.

- `HOMELAB_ENV` is set per host in `/etc/environment` and points to `/opt/homelab/hosts/<host>/.env`.
- Each `hosts/<host>/` also needs a physical `.env` in the folder: Compose interpolates `${VAR}` in YAML from the working directory's `.env`, a mechanism separate from `env_file:`. `include:` resolves relative paths against the fragment, which is why a `.env` in `docker/services/` would not work.
- Scripts shared between hosts read `$HOMELAB_ENV`; never hardcode `hosts/<host>/.env` in them. Scripts/DAGs that only make sense on one host may hardcode that host.
- Every variable belongs to a `# --- <Service> ---` section of each host's `.env.example`, never appended loose at the end nor dropped into an unrelated section. A variable for an existing service goes inside that service's section; a new service gets a new section at the end of the file. The same holds for the real `.env` on each host.
- systemd units that call these scripts need `EnvironmentFile=/etc/environment`; systemd does not inherit it the way login sessions do.

## Secrets in OpenBao: segregated by default

Decided by Thales on 2026-12-05. A secret belongs to **one consumer**, stored
under `kv/hosts/<host>/<service>` (or `kv/seireitei/<namespace>/<name>`), so a
leak, a rotation or a policy touches one service only. `kv/shared/<name>` is the
exception and needs one of these reasons:

- **The human admin login** (`kv/shared/admin`): one password on purpose, not
  one per service. Decision of Thales (2026-12-30): every UI a person logs in
  to outside Authentik (Pi-hole, the break-glass logins of Grafana, Komodo,
  Argo CD and OpenBao userpass, Dagu and rclone's basic auth) uses this one
  password, so Vaultwarden keeps a single entry. Any other credential those
  apps need (an API key, a machine-to-machine secret) is per service.
- **One credential issued by a service to its callers, when that service can
  issue only one**: Evolution API's global key, n8n's webhook secret that
  Grafana signs with, a host's Watchtower API token that Homepage reads.

Anything that can be issued per consumer is never shared: database users and
passwords, GitHub and Docker Hub tokens. **Exception, by decision of Thales
(2026-12-06): Cloudflare uses one homelab token** (`kv/shared/cloudflare`,
`CF_API_TOKEN`, named `homelab-cloudflared` in the dashboard) for Terraform,
DockFlare, Traefik, cert-manager and cfgate; a new need gets a permission on
that token, not a new token. Each consumer gets
its own, even when today's `.env` reuses one value. A secret that was shared
before this rule is listed in `docs/backlog.md` until it is split. A new
`kv/shared/*` entry names its reason in the host policies that read it
(`terraform/openbao/policies/`).

## .env naming

- **Global** (used by 2+ services): no prefix. `TZ`, `DB_USER`, `DB_PASSWORD`, `ADMIN_USER`, `ADMIN_PASSWORD`.
- **Platform**: platform prefix. `CF_API_TOKEN`, `CF_ACCOUNT_ID`, `CF_ZONE_ID`, `CF_TUNNEL_TOKEN`, `GITHUB_*`.
- **Per service**: `<SERVICE>_<FUNCTION>` in uppercase, no exceptions.
- **DockFlare exception**: the image's native unprefixed variables (`TUNNEL_NAME`, `LABEL_PREFIX`, `GRACE_PERIOD_SECONDS`, ...).

The yaml maps the `.env` name to whatever the image expects:

```yaml
environment:
  - NAME_THE_IMAGE_EXPECTS=${SERVICE_VARIABLE}
```

Wrong: `DOMAIN`, `JWT_SECRET`, `ENCRYPTION_KEY`, `ADMIN_TOKEN`.
Right: `VAULTWARDEN_DOMAIN`, `KOMODO_JWT_SECRET`, `KOMODO_PASSKEY`, `VAULTWARDEN_ADMIN_TOKEN`.
