# ADR 0002: Secrets in OpenBao

Status: in production since 2026-12-05 (Docker hosts and seireitei). Written
after the fact, 2026-12-07. Replaces the "Secrets" decision of
[ADR 0001](0001-kubernetes-platform.md).

## Why

Every secret lived in two loose `.env` files, one per host: no owner, no
version, no record of who read what, and one file that every service and
script on the host could see. The agent of plan item 10 needs the opposite:
it reads only what a policy grants, and every read is logged.

ADR 0001 had chosen SOPS with age and rejected Vault as operational weight.
That held while the cluster had one secret. It stopped holding once the goal
became "every secret of the homelab, Docker included, with an owner and an
audit trail": SOPS encrypts files in Git, it does not say who read a value,
cannot scope a reader to one path, and rotating means a commit and a redeploy
on every consumer.

## Decision

**OpenBao**, the open-source fork of Vault, in seireitei: one raft node,
chart `openbao-helm`, config in `terraform/openbao/`.

- **One node, no HA.** HA needs three machines; there are two hosts. A raft
  snapshot every night, copied by Restic and off-site, replaces it
  (`docs/services/openbao/README.md`).
- **Auto-unseal with Azure Key Vault**, so a reboot needs nobody. The pod
  reaches Azure through **Workload Identity Federation**: the cluster's
  service-account token, published through a public OIDC issuer
  (`oidc.thalespm.me/seireitei`), is exchanged for an Azure token. No static
  credential exists anywhere.
- **Azure Arc was the first plan and was dropped** (2026-12-04): its identity
  lives on the host (a local endpoint plus a challenge file readable by the
  `himds` group), so a pod could use it only with `hostNetwork` and a host
  mount. WIF gives the identity to the one service account that needs it.
- **Namespaces.** Root holds only what belongs to the server: the admin login
  (userpass + TOTP), audit, raft snapshots. The homelab uses the namespace
  `homelab`, with its own mounts, auth methods and policies. Another use of
  the server gets a namespace of its own and sees nothing of this one.
- **One path per consumer** (`kv/hosts/<host>/<service>`,
  `kv/seireitei/<namespace>/<name>`); `kv/shared/` only for the human admin
  login and credentials a provider issues once (rule in
  `docs/conventions/env.md`). A shared secret is shared exposure: a leak in
  one consumer opens all of them, and revoking one breaks the rest. Where a
  provider can issue one credential per consumer, it does (Docker Hub,
  Komodo, the databases).
- **Delivery.** Docker hosts run `bao-agent`, which renders one
  `env/<service>.env` per service and keeps it on disk: OpenBao down stops
  rotation, not the services. The cluster uses External Secrets, one
  `SecretStore` and role per namespace.
- **No fixed address in any login** (2026-12-06). The hosts' AppRoles were
  first bound to their LAN IPs, which made OpenBao trust `X-Forwarded-For`
  from the Gateway's node address. Both bindings were removed: a renumbered
  LAN or cluster must not lock the hosts out. The secret_id is protected as a
  file (mode 600, outside every backup) and rotated by the runbook.

## Rejected

- **SOPS with age** (ADR 0001): no per-reader scope, no read audit, rotation
  through Git.
- **Vault**: the same design, under the BSL licence since 2023.
- **Sealed Secrets**: the key lives in the cluster, and it covers only the
  cluster.
- **Vaultwarden (or `rbw`) as the store**: made for humans; no machine auth
  per consumer, no policies, no audit of reads.
- **HA with three replicas on one node**: availability on paper only.

## Consequences

- OpenBao is a bootstrap dependency of nothing: the hosts boot from rendered
  files, and the cluster keeps its last `Secret`. What repairs the cluster
  (Argo CD's login) stays outside it, per ADR 0001's rule.
- Unseal depends on Azure, Entra ID, the Cloudflare Worker that serves the
  OIDC issuer and a WAF exception for it. Each is listed in the service's
  runbook; the recovery keys are the manual path.
- The host `.env` keeps only what scripts, Terraform and Komodo read (the
  "ops env").
- Database passwords can now rotate through OpenBao's database secrets engine
  (backlog), since each database has its own credential.
