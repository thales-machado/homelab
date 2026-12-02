---
name: host-update
description: Use when updating Debian packages (apt upgrade, kernel, firmware, Docker engine) on zangetsu or urahara, reading the host-update survey, or answering a HOST-UPDATE alert.
---

Read all of `docs/operations/host-update.md` before acting. Its frontmatter is the permission policy: only the survey is `free`.

Stop points, each one a question to Thales before going on:
- Before `apt-get full-upgrade` on a host, with the survey summary and the `-s` plan in hand. A `Remv` line in the plan is its own question.
- Before any reboot.
- Before the second host. urahara first, zangetsu last, never both at once, and only after the first host's post-check is green.
- Before a Docker engine round. It is never folded into a normal round.

Never:
- `apt-mark unhold` any of `kubeadm`, `kubelet`, `kubectl` (Kubernetes upgrades follow `k8s/README.md`), or `docker-ce`/`containerd.io` outside the Docker engine round.
- Act on a `BLOCKED` survey. Fix or report the blocker first.

Every round ends with a line in the runbook's Log table.
