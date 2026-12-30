---
service: authentik
runtime: docker
host: zangetsu
compose: docker/services/platform/security/authentik/
backup: postgres dump zangetsu 02:35 (authentik-db) + restic zangetsu 02:40
agent:
  restart: approval
  update: approval
  config: approval
  data: never
---

# Authentik (identity provider)

The single login of the homelab ([ADR 0003](../../adr/0003-identity-authentik.md)).
`https://auth.thalespm.me`, the same name inside the house and outside:

- **Outside:** Cloudflare Tunnel (DockFlare). The WAF blocks `/if/admin` from the
  internet (`terraform/cloudflare/waf.tf`).
- **Inside and over Tailscale:** Pi-hole answers the name with Traefik's address
  (split horizon, `docs/conventions/dns.md`); Tailscale has a split DNS entry for
  it. The admin UI works only this way.

Containers: `authentik-server` (web, port 9000, metrics 9300), `authentik-worker`
(background tasks, metrics 9300) and `authentik-db` (Postgres 16). No Redis
(removed upstream in 2025.10) and no Docker socket (only the embedded outpost).

## Secrets

In OpenBao, namespace `homelab`, rendered by bao-agent into `env/authentik.env`:

| Path | Fields |
|---|---|
| `kv/hosts/zangetsu/authentik` | `secret_key`, `bootstrap_password` |
| `kv/hosts/zangetsu/authentik-terraform` | `token` of the service account `terraform` (rendered into `env/ops-authentik.env` for `tf authentik`) |
| `kv/hosts/zangetsu/authentik-db` | `user`, `password` (also read by postgres-backup and postgres-exporter) |

`secret_key` signs sessions and tokens: changing it logs everyone out and breaks
existing signed data. Never rotate it casually.

## Logins

- **Thales:** his own user, passkey plus TOTP as backup and recovery codes.
- **`akadmin`, break-glass:** created on first start with `bootstrap_password`;
  the copy lives in Vaultwarden ("Homelab - Authentik akadmin"). Used only when
  the normal login is broken.
- **No e-mail** (decision 2026-12-08): password recovery is done by `akadmin`.
- **Admin only from inside.** The WAF rule on `/if/admin` hides the UI but does
  not stop the admin API (`/api/v3/...`). The control is in Authentik: a deny
  stage in the default authentication flow refuses a superuser whose request came
  through the tunnel (it carries `Cf-Connecting-Ip`). It is the blueprint
  `docker/services/platform/security/authentik/blueprints/admin-lock.yaml`,
  mounted in `/blueprints/custom` and applied by Authentik itself, because the
  Terraform provider cannot bind a policy to a stage binding (provider issue #453).
  Thales's daily user is not a superuser, so it logs in from anywhere.
  Terraform runs as the service account `terraform` (superuser group
  `terraform`); its token was created once through the API, so it is not in the
  state. The bootstrap token was revoked.

## Configuration as code

- Blueprints (`blueprints/` next to the fragment): what the Terraform provider
  cannot express. A blueprint is validated before the push with
  `Importer.from_string(...).validate()` in `ak shell` (a dry run).
- Terraform (`terraform/authentik/`, through `tf authentik`): providers,
  applications, groups.

## Protecting an app

- **Access:** the group `homelab-admins` (not an Authentik superuser) is bound to
  every admin app. Add a person to the group, not to each app.
- **OIDC** when the app supports it for free (Grafana, Komodo): one entry in
  `local.oidc_apps` (`terraform/authentik/locals.tf`). The app keeps its local
  login as break-glass. Public client with PKCE (no secret to store), strict
  redirect URI with `redirect_uri_type = "authorization"` (Authentik returns it;
  without it every plan shows a change) and explicit `grant_types` (left out,
  the provider sends an empty list and every login fails with "Invalid
  grant_type"). Grafana: `GF_AUTH_GENERIC_OAUTH_*`, login attribute = e-mail so
  the SSO user never merges into the local admin. Komodo: `KOMODO_OIDC_*`, with
  `homelab-admins` as allowed and admin group.
- **Confidential clients** (Immich, Paperless, Tandoor): `confidential = true`
  in the map; the secret lives in `kv/hosts/urahara/<app>-oidc` and reaches
  Terraform as `TF_VAR_oidc_client_secrets` (`ops-authentik.env`) and the app
  through its own env template. Immich takes its OAuth settings in its UI.
- **django-allauth apps** (Paperless, Tandoor): auto-connect by e-mail only
  trusts a *verified* address, so an existing local user is linked once by
  hand: log in locally, then `/accounts/3rdparty/` (Tandoor) or My Profile >
  Connect (Paperless). Tandoor's `ENABLE_SIGNUP=0` does not stop a social
  signup: on 2026-12-25 a first Authentik login created a second, empty user
  and space. Only `homelab-admins` pass the binding, so nobody else can.
- **Argo CD**: public client with PKCE, straight to Authentik (no Dex),
  `configs.cm.oidc.config` in `k8s/argocd/values.yaml`. RBAC maps the group
  `homelab-admins` to `role:admin`; the local account `keydrop` is break-glass.
  Applied with `helm upgrade` (Argo does not manage itself). The `keydrop`
  account had been added with `kubectl patch`; Helm 4's server-side apply
  refused to take those fields over until `--force-conflicts` (2026-12-30).
  Change argocd-cm/argocd-rbac-cm only through the values file.
- **Healthchecks**: forward-auth plus its own login (shared admin password).
  Never set `REMOTE_USER_HEADER` while it is reachable without Traefik: it
  logs in whoever sends the e-mail header, and `192.168.15.214:8000` (17 Dagu
  DAGs ping it) plus `healthchecks:8000` on `cloudflare-net` skip the outpost
  that overwrites that header. First move every ping to the Traefik hostname
  and drop the port.
- **Stirling-PDF**: OIDC only (`SECURITY_LOGINMETHOD=oauth2`), no local
  user since 2026-12-30. The SSO user `thalespm@gmail.com` holds `ROLE_ADMIN`.
- **Paid SSO** (Dagu, rclone): forward-auth in front of the app's own
  login. For an app with HTTP basic auth (Dagu, the rclone rc), the outpost logs in for the
  user: `send_basic_auth = true` in the map, router on `authentik-basic@docker`
  (it also passes `Authorization` upstream), and
  `scripts/setup/authentik-basic-auth.sh APP USER` copies the app's
  `ADMIN_USER`/`ADMIN_PASSWORD` (rendered from OpenBao) to the user attributes
  `APP_username`/`APP_password`. Rerun it after rotating that password.
- **rclone GUI** (rclone-web): leave User and Password empty, the outpost
  sends them. The GUI reads the rc address only from `?url=`, so Traefik
  redirects `/` and `/login` to `/login?url=https://rclone.lan.thalespm.me`
  (middleware `rclone-gui-url` in `cross-host.yml`).
- Map fields: `skip_path_regex` leaves out paths machines call with their own
  secret; `intercept_header_auth = false` lets a client's own `Authorization`
  reach the app.
- **Forward-auth** when it does not (Dozzle, Homepage...): one entry in
  `local.forward_auth_apps` (`terraform/authentik/locals.tf`) creates the
  `forward_single` provider, the application, the group binding and the outpost
  entry; `skip_path_regex` leaves out paths machines call with their own secret
  (Healthchecks `/ping/` and `/api/`). Plus
  `authentik@docker` in the app's router, between `crowdsec@file` and
  `security-headers@file`. The middleware and the `/outpost.goauthentik.io/`
  route are labels on `authentik-server`. If the app can read the user from
  headers (Dozzle `forward-proxy`), point it at the `X-authentik-*` headers.
- Fix the app's monitors in the same commit: health path on the container, never
  `/` or the protected hostname (`docs/conventions/observability.md`; enforced by
  `scripts/checks/check-monitor-auth.py`).
- Check a binding without a browser:
  `GET /api/v3/core/applications/SLUG/check_access/?for_user=PK`.

## First start (once)

1. Create the directories owned by the container user (1000):
   `sudo install -d -o 1000 -g 1000 /opt/apps/authentik/{data,templates}` and
   `sudo install -d /opt/apps/authentik/db`.
2. The secrets exist in OpenBao and `env/authentik.env` is rendered **before** the
   push that adds the `include:` line (a missing env file fails the host's whole
   deploy).
3. Log in at `https://auth.thalespm.me/if/flow/initial-setup/` from the house as
   `akadmin`, create the personal user, register the passkey, then log in with it.

## Update

Pinned tag, never Watchtower. Read the release notes of every version in between
(authentik migrates the database on start), take a dump first
(`backup-postgres.sh` or the DAG), then change the tag in both services and
recreate them. Downgrade is not supported: the way back is the dump.

## When something breaks

| Symptom | Fix |
|---|---|
| Login loop or 403 behind Traefik | check the `Host` and that `auth.thalespm.me` resolves to `192.168.15.214` inside (Pi-hole) |
| Outside works, inside does not (or the reverse) | split horizon: Pi-hole record, Tailscale split DNS entry, zone without IPv6 |
| Authentik down | apps keep their local break-glass logins (Komodo, Dagu, Grafana, Argo CD, OpenBao userpass) |
| New forward-auth app answers 404 right after `tf apply` | the embedded outpost has not reloaded: its websocket reconnects with a backoff of up to 300s (seen 2026-12-18). Wait for `loaded application` with the host in `docker logs authentik-server`, then test |
| Authentik down, forward-auth app (Dozzle) locked | no local login: remove `authentik@docker` from the app's router and push |
