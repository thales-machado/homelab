# Secrets and .env

## Secrets

**Secrets**: via `env_file: - ${HOMELAB_ENV}`. Never hardcoded.

- `HOMELAB_ENV` is set per host in `/etc/environment` and points to `/opt/homelab/docker/hosts/<host>/.env`.
- Each `docker/hosts/<host>/` also needs a physical `.env` in the folder: Compose interpolates `${VAR}` in YAML from the working directory's `.env`, a mechanism separate from `env_file:`. `include:` resolves relative paths against the fragment, which is why a `.env` in `docker/services/` would not work.
- Scripts shared between hosts read `$HOMELAB_ENV`; never hardcode `docker/hosts/<host>/.env` in them. Scripts/DAGs that only make sense on one host may hardcode that host.
- Every variable belongs to a `# --- <Service> ---` section of each host's `.env.example`, never appended loose at the end nor dropped into an unrelated section. A variable for an existing service goes inside that service's section; a new service gets a new section at the end of the file. The same holds for the real `.env` on each host.
- systemd units that call these scripts need `EnvironmentFile=/etc/environment`; systemd does not inherit it the way login sessions do.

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
