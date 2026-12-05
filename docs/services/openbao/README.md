---
service: openbao
runtime: k8s
host: urahara (seireitei)
manifests: k8s/argocd/applications/openbao.yaml, k8s/platform/openbao/
config: terraform/openbao/
backup: none yet (raft snapshot is plan item 08, phase 5)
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
  excludes `oidc.thalespm.me`. Without it: `AADSTS50166 Request to External
  OIDC endpoint failed`.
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

- **Human:** userpass with TOTP enforced (`terraform/openbao/auth.tf`). The
  user and its password are created by hand, so the password never reaches the
  Terraform state; the identity that carries the `admin` policy, and the MFA,
  are in Terraform. The username is `ADMIN_USER` from the zangetsu `.env`.
- **Pods:** the `kubernetes` auth method, reviewing tokens with OpenBao's own
  service account. Roles arrive with External Secrets (phase 6).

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

## Running Terraform

`tf openbao plan|apply` on zangetsu, like the other projects
(`docs/operations/terraform.md`). It needs `OPENBAO_TF_TOKEN` in the zangetsu
`.env`, which is **not kept there**: a human logs in, creates a short token and
removes the line afterwards.

```bash
bao login -method=userpass username=<ADMIN_USER>           # asks for the TOTP code
bao token create -policy=admin -ttl=1h -explicit-max-ttl=2h -field=token
# put it in /opt/homelab/hosts/zangetsu/.env as OPENBAO_TF_TOKEN=..., run tf, delete the line
```

Only configuration lives in Terraform: mounts, auth methods, policies, MFA.
Secret values are written with `bao kv put` (or the UI), never in a `.tf`.

Audit devices are not in Terraform either: OpenBao refuses to create them
through the API, so the `audit` stanza is in the chart values. It writes to
stdout, which Alloy ships to Loki with the pod's logs.
