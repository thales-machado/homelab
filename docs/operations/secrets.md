---
runbook: secrets
hosts: [zangetsu, urahara, seireitei]
agent:
  read-inventory: free       # names, paths, hashes; never a value
  add-secret: approval       # a human writes the value (openbao-put-from-env.sh)
  migrate-service: approval  # template + agent restart, hash must not change
  rotate: approval
  edit-host-env: never       # the real .env is edited by a human, backup first
  unseal-recovery: never     # recovery keys and generate-root are human-only
---

# Secrets

Where every secret of the homelab lives and how to change one. The service
itself (OpenBao: deploy, auto-unseal, namespaces, backup, logins) is in
[services/openbao](../services/openbao/README.md); the rules are in
[conventions/env.md](../conventions/env.md).

## Where things are

| Consumer | Source of truth | Delivered by |
|---|---|---|
| Docker services, both hosts | OpenBao `homelab` `kv/hosts/<host>/<service>` or `kv/shared/<name>` | `bao-agent` renders `hosts/<host>/env/<service>.env` |
| seireitei Secrets | OpenBao `homelab` `kv/seireitei/...`, `kv/shared/...` | External Secrets: a `SecretStore` per namespace, `ExternalSecret` next to each app |
| Scripts, DAGs, Terraform, Komodo ("ops env") | the host's `.env` (gitignored, mode 600) | read directly; list in each `hosts/<host>/.env.example` |
| Argo CD login | host `.env` | `scripts/setup/setup-k8s-secrets.sh` (on purpose outside OpenBao) |
| Config that is not secret (ports, URLs, hostnames) | the template itself, in Git | `bao-agent` |

`bao-agent.env`, `grafana-alloy.env` and `node-exporter.env` hold only config
and still come from `scripts/setup/split-env.sh`.

## Change a secret value

1. Write the new value to the host's `.env` only if a script needs it there;
   otherwise write it straight to OpenBao. From a `.env`, without printing it:
   `bash scripts/setup/openbao-put-from-env.sh <path> field=ENV_NAME ...`
   (list every field: it writes a new version of the whole secret). From the
   UI: namespace `homelab`, Secrets, `kv`.
2. Docker: the agent re-reads every 5 minutes and rewrites the file. The
   service takes it at its next `docker compose up -d` (Komodo deploy or by
   hand); nothing restarts on its own.
3. seireitei: External Secrets refreshes every hour, or at once with
   `kubectl annotate externalsecret -A --all force-sync=$(date +%s) --overwrite`.
4. Revoke the old value at the provider.

## Move a service to OpenBao (or add one)

The checklist is in
[services/openbao, "Moving a service"](../services/openbao/README.md#moving-a-service-to-openbao).
In short: values to the KV path the segregation rule says, template in
`hosts/<host>/bao-agent/templates/`, its block in `agent.hcl`, a path the
host policy allows (`terraform/openbao/policies/host-<host>.hcl`, `tf openbao
apply`), render once in a temporary directory and compare hashes, push,
wait for `run.sh` to restart the agent (within a minute), compare again. A new host needs the bootstrap
(AppRole files and `env/bao-agent.env`) **before** the push that includes the
agent.

## When something breaks

| Symptom | Cause | Fix |
|---|---|---|
| Kuma "OpenBao" down, `sys/health` 503 | sealed: Azure Key Vault or Entra unreachable at start, or the OIDC issuer | check `kubectl -n openbao logs openbao-0`; `AADSTS50166` = Cloudflare blocks the JWKS fetch (geo rule); services keep running on their env files |
| Alert `bao-agent cannot read OpenBao` | login refused or path denied | `docker logs bao-agent`. `CIDR` = the host's address or the Gateway's `cilium_host` changed (`x_forwarded_for_authorized_addrs`); `permission denied` = path missing from the host policy; `invalid secret id` = new secret_id (bootstrap) |
| A deploy fails with `env file ... not found` | an include points at an `env/` file the host does not have | create it (`split-env.sh` or the agent) before pushing |
| `ExternalSecret` `SecretSyncedError` | store not ready, path or policy | `kubectl describe externalsecret`, `kubectl get secretstore -A` |
| Need root (lost admin, broken policy) | | recovery keys + `bao operator generate-root`, by Thales only |

## What is not done yet

Tracked in [backlog](../backlog.md): splitting the secrets shared before the
segregation rule (`kv/shared/db`, `cloudflare`, `komodo-api`, the Docker Hub
token), database password rotation through the database secrets engine, and
turning off Uptime Kuma's DNS cache.
