# Conventions

The conventions moved to `docs/`, one file per topic, so an agent loads only
what the task needs. Start at [`docs/README.md`](docs/README.md). This index
maps each old section to its new home and will be deleted once nothing points
here.

| Old section | Now in |
|---|---|
| Hosts and roles | [docs/architecture/overview.md](docs/architecture/overview.md) |
| Host operations | [docker/README.md](docker/README.md#host-operations); Pi-hole HA and Tailscale in [network.md](docs/architecture/network.md); NAS mounts in [storage.md](docs/architecture/storage.md); boot network delay in [hosts/urahara/README.md](hosts/urahara/README.md) |
| Network: dual-path, LAN addressing, DNS (Pi-hole) | [docs/architecture/network.md](docs/architecture/network.md) |
| Cross-host services (IP:port pattern) | [docs/conventions/cross-host.md](docs/conventions/cross-host.md) |
| Homepage | [docs/services/homepage/README.md](docs/services/homepage/README.md) |
| docker/services/ structure | [docker/README.md](docker/README.md) |
| Storage convention | [docs/architecture/storage.md](docs/architecture/storage.md) |
| Kubernetes: seireitei | [k8s/README.md](k8s/README.md); cfgate in [docs/services/cfgate/README.md](docs/services/cfgate/README.md); Terraform layout in [terraform.md](docs/operations/terraform.md); Cloudflare edge in [ingress.md](docs/architecture/ingress.md); Periphery `pids_limit` in [komodo](docs/services/komodo/README.md) |
| Observability | [docs/conventions/observability.md](docs/conventions/observability.md) |
| Docker image policy | [docs/conventions/images.md](docs/conventions/images.md) |
| Service internal port, Mandatory conventions, Critical restrictions | [docs/conventions/compose.md](docs/conventions/compose.md) |
| Ordering rules | [docs/conventions/dns.md](docs/conventions/dns.md) |
| .env naming (and secrets) | [docs/conventions/env.md](docs/conventions/env.md) |
| Local and CI checks, File and folder naming, Comments, scripts/ layout | [docs/conventions/repo.md](docs/conventions/repo.md) |
| Service templates | [docs/conventions/new-service.md](docs/conventions/new-service.md) |
| Intentional exceptions | [docs/conventions/exceptions.md](docs/conventions/exceptions.md) |
| Komodo deployment | [docs/services/komodo/README.md](docs/services/komodo/README.md) |
| Database backup | [docs/operations/backup.md](docs/operations/backup.md#rules) |
| n8n | [docs/services/n8n/README.md](docs/services/n8n/README.md) |
