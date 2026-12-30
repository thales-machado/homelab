# Documentation index

Single entry point for humans and agents. Find things by naming convention,
not by search: a service named `NAME` has its Compose fragment in
`docker/services/CATEGORY/NAME/`, its runbook in `docs/services/NAME/README.md`
and an Uptime Kuma monitor with the same name.

Agents start at [`AGENTS.md`](../AGENTS.md): the rules that never bend, the
per-service permissions and the engineering principles.

Docs describe what something is and how to change it. Live state ("is it up?")
comes from metrics and Uptime Kuma, never from a document.

## Layout

A **place** (a host, the cluster, the Docker runtime) keeps its doc next to its
config. A **service** keeps its doc in `docs/services/`, because a service moves
between hosts and runtimes and its doc should not move with it.

| Path | What goes there |
|---|---|
| `hosts/HOST/README.md` | One per host: hardware, files in `rootfs/`, what lives outside the repo |
| `docker/README.md` | Docker runtime: `docker/services/` layout, entry points, host operations |
| `k8s/README.md` | The `seireitei` cluster: how it is built and operated |
| `architecture/` | Overview, network, DNS, storage, ingress |
| `conventions/` | Rules by topic; read only the topic of the task |
| `services/NAME/README.md` | One runbook per service, always a folder, no split by runtime |
| `operations/` | Cross-cutting procedures: backup and restore, Terraform, host OS update, secrets |
| `incidents/` | `YYYY-MM-DD-slug.md`: summary, root cause, fix, the rule it produced |
| `adr/` | `NNNN-slug.md`: decisions that had a real alternative |
| `agent/` | Design of the operations agent |
| `backlog.md` | Open operational work |

## Service runbook header

Every `docs/services/NAME/README.md` starts with YAML frontmatter. `runtime`
says which tool operates it; the `agent` block is the per-service permission
policy for automation:

```yaml
---
service: immich
runtime: docker       # docker | k8s
host: urahara
compose: docker/services/media/immich/   # k8s: manifests: k8s/...
backup: restic urahara 02:45
agent:
  restart: free       # free | approval | never
  update: approval
  config: approval
  data: never
---
```

## Conventions

| File | Read it when |
|---|---|
| [compose.md](conventions/compose.md) | Writing or changing any Compose fragment (critical restrictions first) |
| [env.md](conventions/env.md) | Adding a secret or a `.env` variable |
| [new-service.md](conventions/new-service.md) | Adding a service (templates; `/new-service` has the full skeletons) |
| [exceptions.md](conventions/exceptions.md) | A service breaks a rule on purpose (public exposure, network, Docker socket) |
| [cross-host.md](conventions/cross-host.md) | Something on one host must reach a service on the other |
| [dns.md](conventions/dns.md) | Editing `pihole-dns.yaml` |
| [images.md](conventions/images.md) | Choosing a tag, Watchtower labels |
| [observability.md](conventions/observability.md) | Adding or removing a service (monitoring checklist), alert rules |
| [repo.md](conventions/repo.md) | CI checks, tests of production scripts, file naming, comments, `scripts/` layout |

## Services

- [authentik](services/authentik/README.md)
- [cfgate](services/cfgate/README.md)
- [homepage](services/homepage/README.md)
- [komodo](services/komodo/README.md)
- [n8n](services/n8n/README.md)
- [openbao](services/openbao/README.md)
- [wolf](services/wolf/README.md)

## Architecture

- [Overview: hosts and roles](architecture/overview.md)
- [Network: edge, LAN addressing, DNS, Pi-hole HA, Tailscale](architecture/network.md)
- [Storage: NAS, mounts, rclone, local disks](architecture/storage.md)
- [Ingress: Traefik and DockFlare](architecture/ingress.md)

## Operations

- [Backup: databases and multi-host Restic](operations/backup.md)
- [Terraform: always through `tf`](operations/terraform.md)
- [Azure: bootstrap and Terraform identity](operations/azure.md)
- [Host OS update: survey, rounds, Docker engine](operations/host-update.md)
- [Secrets: where each one lives, change, migrate, break-fix](operations/secrets.md)

## Decisions

- [0001 Kubernetes platform](adr/0001-kubernetes-platform.md)
- [0002 Secrets in OpenBao](adr/0002-secrets-openbao.md)
- [0003 Identity with Authentik](adr/0003-identity-authentik.md)

## Incidents

- [2026-11-19 `.env` edit recreated every container on both hosts](incidents/2026-11-19-env-edit-recreated-every-container.md)
- [2026-11-19 Mount-failure alert could never fire](incidents/2026-11-19-mount-failure-alert-could-not-fire.md)
- [2026-11-19 Watchtower notifications silently dropped](incidents/2026-11-19-watchtower-notifications-dropped.md)
- [2026-11-22 ISP resolver answered REFUSED to everything](incidents/2026-11-22-isp-dns-refused.md)
- [2026-11-23 Alloy replayed the full log history on every update](incidents/2026-11-23-alloy-replayed-log-history.md)
- [2026-11-23 Deploys silently lost: Komodo Periphery at its `pids_limit`](incidents/2026-11-23-komodo-deploys-lost-pids-limit.md)
- [2026-11-24 cfgate stopped reconciling after a dashboard save](incidents/2026-11-24-cfgate-quoted-txt-ownership.md)
- [2026-11-26 Paperless answered 400 to clients using its IP](incidents/2026-11-26-paperless-rejected-ip-host.md)
- [2026-11-28 urahara DAGs failed with SSH `key mismatch`](incidents/2026-11-28-dagu-ssh-known-hosts-mismatch.md)
- [2026-12-02 Cilium dropped the pod MTU and the tunnel lost QUIC](incidents/2026-12-02-cilium-mtu-broke-tunnel-quic.md)
- [2026-12-30 Power outage: urahara stayed down, LAN routes answered 404](incidents/2026-12-30-power-outage-recovery.md)
