---
service: openbao
runtime: k8s
host: urahara (seireitei)
manifests: k8s/argocd/applications/openbao.yaml, k8s/platform/openbao/
config: terraform/openbao/
backup: raft snapshot, DAG openbao-backup-urahara (docs/operations/backup.md)
agent:
  restart: approval
  update: approval
  config: approval
  data: never
---

# OpenBao (secrets)

One raft node in seireitei, `https://bao.lan.thalespm.me` (TLS ends at the `lan`
Gateway). Chart `openbao-helm`, OpenBao 2.7.

## Auto-unseal and what it depends on

The seal is Azure Key Vault key `openbao-unseal` in `kv-homelab-13d74a`, reached
with **Workload Identity Federation**: the pod's projected service-account token
(audience `api://AzureADTokenExchange`) is exchanged by Entra ID for an Azure
token of the identity `id-openbao` (`terraform/azure/openbao-identity.tf`). No
static credential exists. A restart unseals in about a second, logging
`unsealed with stored key`. Each piece below breaks it if removed:

- **The cluster's public OIDC issuer**, `https://oidc.thalespm.me/seireitei`:
  a Cloudflare Worker (`terraform/cloudflare/oidc-issuer.tf`) serving the
  discovery document and the JWKS, and the `service-account-issuer` /
  `service-account-jwks-uri` flags in `k8s/cluster/kubeadm-config.yaml`. The
  JSON files in `terraform/cloudflare/oidc/` are a copy of
  `kubectl get --raw /openid/v1/jwks`: **if the service-account signing key
  ever changes, update them and apply, or unseal fails.**
- **The Cloudflare WAF exception.** Entra ID fetches the JWKS from Azure
  datacenters outside Brazil; the zone's "Geo Block - Outside Brazil" rule
  (`terraform/cloudflare/waf.tf`) excludes `oidc.thalespm.me`. Without it:
  `AADSTS50166 Request to External OIDC endpoint failed`.
- **The KMS plugin.** OpenBao 2.7 has no built-in Azure seal; the official
  plugin `openbao-plugin-kms-azure` is pinned by digest in the chart values and
  cached on the data volume (`/openbao/data/plugins`), so a restart does not
  need ghcr.io. It does not inherit the pod's environment: the `AZURE_*`
  variables are in the `plugin` block.
- **`auth_method = "workload_identity"`** in the seal. Without it, a bare
  `client_id` makes the wrapper try managed identity, which only exists inside
  Azure.

Azure down at boot means OpenBao stays sealed until it is back. The manual path
is the recovery keys.

## Recovery keys and root token

Three recovery keys, threshold two, kept by Thales in the password manager and
on paper outside the house. They never pass through an agent. They do not
unseal (Azure does); they authorise `bao operator generate-root` and seal
migrations. The initial root token is revoked once the admin login works;
a new one is generated from the keys only when nothing else can fix things.

## Logins

- **Human, daily:** OIDC through Authentik (method OIDC in the UI, or
  `bao login -method=oidc`), role `admin`: only members of `homelab-admins`
  get the `admin` policy, with Authentik's MFA. See "OIDC login" below.
- **Human, break-glass:** userpass with TOTP enforced (`terraform/openbao/auth.tf`). The
  user and its password are created by hand, so the password never reaches the
  Terraform state; the identity that carries the `admin` policy, and the MFA,
  are in Terraform. The username is `ADMIN_USER` from the zangetsu `.env`.
- **Pods:** the `kubernetes` auth method, reviewing tokens with OpenBao's own
  service account: in root for `openbao-backup`, in `homelab` one `eso-<ns>`
  role per cluster namespace (below).

### First login (bootstrap, once)

After the first `tf openbao apply`, with a root-derived token in a shell on the
workstation:

```bash
export BAO_ADDR=https://bao.lan.thalespm.me
bao write auth/userpass/users/<ADMIN_USER> password=-      # prompts, nothing in history
bao write identity/mfa/method/totp/admin-generate \
  method_id=<totp_method_id> entity_id=<admin_entity_id>   # tf openbao output
```

The second command returns a `barcode` (base64 PNG) and a `url`
(`otpauth://...`); add the `url` to the authenticator. Then log in through the UI
(method Username) and, only when that works, revoke the root token:
`bao token revoke <root token>`.

### OIDC login (once, after `tf openbao apply` and `tf authentik apply`)

Terraform creates the `oidc` mount (root namespace) and its `admin` role, and
the confidential `openbao` client in Authentik. The mount's config holds the
client secret, so it is written by hand, never by Terraform, from
`kv/hosts/zangetsu/openbao-oidc` (field `client_secret`, also read by
bao-agent on zangetsu for `terraform/authentik`):

```bash
# once, before the push that adds it to ops-authentik.env.ctmpl:
openssl rand -hex 32 | tr -d '\n' | bao kv put -ns=homelab kv/hosts/zangetsu/openbao-oidc client_secret=-
# after both applies, in the ROOT namespace:
bao write auth/oidc/config \
  oidc_discovery_url=https://auth.thalespm.me/application/o/openbao/ \
  oidc_client_id=openbao \
  oidc_client_secret="$(bao kv get -ns=homelab -field=client_secret kv/hosts/zangetsu/openbao-oidc)" \
  default_role=admin
```

`client_secret=-` keeps the trailing newline of stdin, hence the `tr`: with it,
the rendered `TF_VAR_oidc_client_secrets` breaks into two lines. Rotating the secret means `bao kv put`, waiting for bao-agent on zangetsu,
`tf authentik apply`, and the `bao write` above again.

## Running Terraform

`tf openbao plan|apply` on zangetsu, like the other projects
(`docs/operations/terraform.md`). It needs an admin token, taken in this order:
`BAO_TOKEN` in the caller's environment, `OPENBAO_TF_TOKEN` in the zangetsu
`.env` (only for runs without a terminal, such as an agent's; empty it after),
or asked for at the prompt, which leaves nothing on disk.

```bash
# In the ROOT namespace: the admin policy lives there, not in "homelab"
# (creating it inside "homelab" answers "Policy admin does not exist").
bao login -method=userpass username=<ADMIN_USER>           # or the UI console:
bao token create -policy=admin -ttl=1h -field=token         # write auth/token/create policies=admin ttl=1h
ssh -t keydrop@192.168.15.214 'bash -ic "tf openbao plan"'  # paste it when asked
```

Only configuration lives in Terraform: mounts, auth methods, policies, MFA.
Secret values are written with `bao kv put` (or the UI), never in a `.tf`.

Audit devices are not in Terraform either: OpenBao refuses to create them
through the API, so the `audit` stanza is in the chart values. It writes to
stdout, which Alloy ships to Loki with the pod's logs. Loki keeps the
`openbao` namespace for a year (`retention_stream` in the Loki config), against
15 days for everything else.

## Backup and restore

Nightly at 02:38 the DAG `openbao-backup-urahara` runs
`scripts/backup/backup-openbao.sh` on urahara: a raft snapshot through the API
into `/opt/apps/openbao/db-backup/` (7 kept), which Restic copies at 02:45 and
the off-site job copies to R2 on Sundays. The script logs in with a
service-account token minted for the run (role `openbao-backup`, policy
`raft-snapshot`); there is no stored credential.

A snapshot is only useful with the unseal key: it is encrypted by the same
Azure Key Vault key (`openbao-unseal`), which purge protection keeps for 90 days
after any deletion. The recovery keys are the other half.

Restore, into the running cluster (replaces everything written since the
snapshot):

```bash
restic restore latest --host urahara --target /tmp/restore --include '/source/opt/apps/openbao/db-backup'
bao login -method=userpass username=<ADMIN_USER>
bao operator raft snapshot restore -force /tmp/restore/source/opt/apps/openbao/db-backup/openbao-<stamp>.snap
```

`-force` is needed because the snapshot's cluster id differs after a rebuild.
On a cluster rebuilt from nothing: deploy the chart, `bao operator init`
(throwaway keys), log in with that root token, restore, then use the original
recovery keys and logins from the snapshot.

## Namespaces

Root holds what belongs to the server: the admin login (userpass + TOTP, policy
`admin`, which reaches every namespace), audit, and the raft backup (its
kubernetes auth role lives in root because a snapshot covers the whole server).
Each use of the server gets its own namespace with its own mounts, auth methods
and policies (`terraform/openbao/namespaces.tf`). The homelab's is `homelab`:
the `kv/` mount, seireitei's kubernetes auth for workloads, and later the hosts'
AppRoles. In the UI, the namespace picker switches between them; the CLI takes
`BAO_NAMESPACE=homelab` or `-namespace=homelab`. A future use (another project,
work) gets a namespace of its own and sees nothing of this one.

## Kubernetes Secrets (External Secrets)

The cluster's Secrets come from here through the External Secrets Operator
(`k8s/argocd/applications/external-secrets.yaml`). Every namespace that needs
one has its own `SecretStore` named `openbao` and service account
`openbao-reader` (`secret-store.yaml` next to its manifests), which log in to
the `homelab` namespace with the role `eso-<namespace>`. Its policy
(`terraform/openbao/policies/eso-<namespace>.hcl`) reads only what that
namespace consumes, so one namespace cannot read another's secrets. A new
namespace adds itself to `local.eso_namespaces` and gets a policy file. The
controller refreshes every hour and keeps the last Secret if OpenBao is down.

| Kubernetes Secret | OpenBao | Fields |
|---|---|---|
| `cert-manager/cloudflare-api-token`, `cfgate-edge/cloudflare-api-token` | `homelab` `kv/shared/cloudflare` | `api_token` |
| `thalesmachado-net/ghcr` (dockerconfigjson) | `homelab` `kv/seireitei/thalesmachado-net/ghcr` | `pat` |
| `thalesmachado-net/komodo-api` | `homelab` `kv/seireitei/thalesmachado-net/komodo-api` | `key`, `secret` |

Argo CD's own login is the exception and stays in
`scripts/setup/setup-k8s-secrets.sh`: the tool that repairs the cluster cannot
depend on a service it deploys.

Writing a value without printing it, from a host's `.env` or, with `-`, asked
for (a new secret never needs to pass through the `.env`):

```bash
bash scripts/setup/openbao-put-from-env.sh shared/cloudflare api_token=CF_API_TOKEN
```

It asks for a token (console: `write auth/token/create policies=admin ttl=15m`)
and writes a new version of the whole secret, so list every field. For several
secrets at once, read the token once into `BAO_TOKEN` and unset it at the end:

```bash
read -rsp 'OpenBao token: ' BAO_TOKEN; echo; export BAO_TOKEN
bash scripts/setup/openbao-put-from-env.sh shared/db user=DB_USER password=DB_PASSWORD
bash scripts/setup/openbao-put-from-env.sh hosts/urahara/tandoor secret_key=TANDOOR_SECRET_KEY
unset BAO_TOKEN
``` A rotated
value reaches the cluster within an hour, or at once with
`kubectl annotate externalsecret <name> -n <ns> force-sync=$(date +%s) --overwrite`.

## Docker hosts (bao-agent)

Each Docker host runs `bao-agent` (`docker/services/platform/security/bao-agent/`),
which renders that host's `env/<service>.env` files from OpenBao: the same
files the include's `env_file` reads, mode 600, owned by keydrop. Rendered
files stay on disk, so a host deploys and boots with the last version when
OpenBao is down; what stops is rotation.

- **Login:** one AppRole per host in the `homelab` namespace
  (`terraform/openbao/hosts.tf`), policy `host-<host>`: `kv/hosts/<host>/*` and
  the `kv/shared/*` entries that host's services use. The secret_id does not
  expire and is not bound to any address: no login depends on a fixed IP (the
  host's or the Gateway's), so renumbering the LAN or the cluster breaks
  nothing. What protects it instead: mode 600 in `/opt/apps/bao-agent/`, left
  out of Restic (`scripts/backup/restic-excludes.txt`), a 1 h token with a
  per-host policy, the audit log kept a year, and rotation (below). Reading it
  already requires what reading the rendered `env/` files requires.
- **Config:** `hosts/<host>/bao-agent/agent.hcl` and one template per migrated
  service in `hosts/<host>/bao-agent/templates/<service>.env.ctmpl`. A service
  with a template is skipped by `scripts/setup/split-env.sh`.
- **Bootstrap, once per host** (admin token in the UI console, values pasted
  on the host, never in a chat). Do it, and run
  `scripts/setup/split-env.sh <host> --apply` for `env/bao-agent.env`,
  **before** pushing the include: a missing env file fails the host's whole
  deploy (urahara, 2026-12-05).

  ```bash
  # console, namespace homelab
  read auth/approle/role/<host>/role-id
  write -f auth/approle/role/<host>/secret-id
  # on the host
  install -d -m 700 /opt/apps/bao-agent
  printf '%s' '<role_id>'   > /opt/apps/bao-agent/role_id
  printf '%s' '<secret_id>' > /opt/apps/bao-agent/secret_id
  chmod 600 /opt/apps/bao-agent/*
  sudo chown keydrop:keydrop /opt/homelab/hosts/<host>/env
  ```

  The `env/` directory must belong to keydrop: the agent writes through a
  temporary file in it.

### Rotating a host's secret_id

Yearly, and at once if a copy may have leaked (a backup, a disk, a log). No
service stops: the rendered `env/` files stay while the agent logs in again.

```bash
# console, namespace homelab: the accessors of the secret_ids in use (the
# Gateway refuses the HTTP LIST method that `bao list` sends; the console and
# `curl ...?list=true` work)
list auth/approle/role/<host>/secret-id
write -f auth/approle/role/<host>/secret-id                 # the new one
# on the host
printf '%s' '<secret_id>' > /opt/apps/bao-agent/secret_id   # stays mode 600
docker restart bao-agent                                    # then: docker logs bao-agent
# console, once the log shows a successful login: each old accessor
write auth/approle/role/<host>/secret-id-accessor/destroy secret_id_accessor=<accessor>
```

Leak with no time to wait: destroy the accessors first; the agent keeps its
current token for up to an hour, and the files stay.

### Moving a service to OpenBao

1. Copy its values: `bash scripts/setup/openbao-put-from-env.sh hosts/<host>/<service> KEY=ENV_NAME ...`
   (or a `shared/<name>` entry used by several services, added to the hosts'
   policies).
2. Add `templates/<service>.env.ctmpl` and its `template` block in `agent.hcl`.
   The template must render the keys in the order of `env/<service>.env.example`,
   so the file is byte-identical to the one `split-env.sh` wrote.
3. After the deploy, wait up to a minute: `run.sh` restarts the agent process
   when `agent.hcl` or a template changes (`docker logs bao-agent | grep
   run.sh`). Then compare: the file's hash must not change, and no container is
   recreated.
4. Remove the keys from the host's `.env` once no other service on that host
   reads them (a `.env` key overrides the `env/` file).
