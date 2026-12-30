# ADR 0003: Identity with Authentik

Status: decided 2026-12-08 (plan item 09); foundation being built.

## Why

Every service had its own login and almost all used the same admin password
(`kv/shared/admin`, the one exception the secret segregation rule allows, because
there was no IdP). Only OpenBao and Vaultwarden had MFA. Revoking access meant
changing one password in about fifteen places, and the agent of plan item 10
would have had to use Thales's credentials.

## Decision

**Authentik**, self-hosted in Docker on zangetsu, as the one login (OIDC for apps
that support it, forward-auth in Traefik for the rest).

- **One MFA for daily use:** passkey, with TOTP and recovery codes as backup.
- **Outside the IdP on purpose,** each with its own MFA:
  - Vaultwarden: the password vault, shared with friends; an IdP outage must not
    lock away the passwords needed to fix it, and SSO does not replace its master
    password;
  - break-glass logins of the tools that repair the rest (Komodo, Dagu, Grafana,
    Argo CD, OpenBao userpass), per ADR 0001's rule. Planned with a random
    password each; on 2026-12-30 Thales kept the shared admin password for
    every UI login outside Authentik instead (`docs/conventions/env.md`);
  - external accounts (Azure, Cloudflare, GitHub).
- **Public at `auth.thalespm.me`**, because public apps (Immich, Tandoor) send
  the browser there and their access must not depend on Tailscale. Inside the
  house the same name resolves to Traefik (split horizon), so login does not
  depend on the internet. Admin UI blocked from the internet.
- **In Docker, not in seireitei:** a cluster outage must not take the login of
  the Docker apps with it.
- **Exposure reduced first** (2026-12-08): Komodo UI, Homepage and the n8n editor
  became LAN only, and Cloudflare Access was removed; Authentik is the only login
  layer.

## Rejected

- **Keycloak:** market standard, but heavier and without forward-auth of its own
  (needs oauth2-proxy). Chosen against for fewer moving parts.
- **Pocket ID:** passkeys and OIDC only, no forward-auth.
- **Entra ID:** login inside the house would depend on the internet and
  Microsoft; conditional access is paid.
- **Cloudflare Access as the login layer:** covers only what goes through the
  tunnel, nothing inside the house.

## Consequences

- One more critical service, with its own database, backup and monitor. If it is
  down, the break-glass logins are the way in.
- Each app gets an OIDC client whose secret lives in OpenBao, one path per app.
- `kv/shared/admin` stops being a daily login once every app is migrated, and
  stays as the one password of the UI logins outside Authentik (decision of
  2026-12-30); it is not retired.
- The agent of item 10 gets its own identity in Authentik, scoped and revocable.
