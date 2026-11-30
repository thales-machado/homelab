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

| Folder | What goes there |
|---|---|
| `architecture/` | Overview, network, DNS, storage, diagrams |
| `conventions/` | Rules by topic (`compose.md`, `naming.md`, `observability.md`, ...) |
| `hosts/` | One inventory file per host: hardware, OS, NICs, storage, access |
| `services/NAME/README.md` | One runbook per service, always a folder |
| `operations/` | Cross-cutting procedures: deploy, backup and restore, host updates |
| `incidents/` | `YYYY-MM-DD-slug.md`: summary, root cause, fix, open items |
| `adr/` | `NNNN-slug.md`: decisions that had a real alternative |
| `agent/` | Design of the operations agent |
| `backlog.md` | Open operational work |

## Service runbook header

Every `docs/services/NAME/README.md` starts with YAML frontmatter. The `agent`
block is the per-service permission policy for automation:

```yaml
---
service: immich
host: urahara
compose: docker/services/media/immich/
backup: restic urahara 02:45
agent:
  restart: free       # free | approval | never
  update: approval
  config: approval
  data: never
---
```

## Services

- [komodo](services/komodo/README.md)
- [wolf](services/wolf/README.md)

## Architecture

- [Ingress: Traefik and DockFlare](architecture/ingress.md)

## Operations

- [Backup: databases and multi-host Restic](operations/backup.md)
- [Terraform: always through `tf`](operations/terraform.md)

## Not yet moved

These files predate this layout and will move as the conventions are split:

| File | Target |
|---|---|
| `kubernetes-platform.md` | `architecture/` and `operations/` |
