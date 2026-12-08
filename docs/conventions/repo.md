# Repository conventions

## Local and CI checks

`pre-commit` (`.pre-commit-config.yaml`) runs gitleaks, yamllint (`.yamllint.yml`), shellcheck, JSON validation, whitespace fixes, the README inventory and the comment length check on every commit; `pre-commit install` once per clone. CI mirrors it: `.github/workflows/ci.yaml` adds `docker compose config` for every host entry point against its `.env.example`, `python -m py_compile` and `terraform fmt -check`, and `.github/workflows/secrets.yml` runs gitleaks over the full history plus a weekly scheduled scan. The deploy lives in that same workflow and `needs:` the checks that decide what runs on a host (`yaml`, `compose`, `shell`, `python`), so broken YAML cannot reach the hosts while the checks are still running, which is what happened while the two were separate workflows racing the same push. `inventory`, `test` and `terraform fmt` do not gate it: a stale README table or a broken test of a script the deploy never runs must not block an urgent fix.

`yamllint` is deliberately set to catch only real errors (syntax, duplicate keys, bad anchors), never formatting.

## Tests of scripts that change production

A script that changes a host or a live service (Pi-hole records, credentials,
rendered configs, `hosts/apply.sh`) has behaviour tests in `scripts/tests/`,
run with [bats-core](https://github.com/bats-core/bats-core) by the CI `test`
job (`bats scripts/tests/` locally).

- Paths are variables whose default is the production path (`REPO_DIR`,
  `APPS_DIR`, `DEST_ROOT`, ...), so a test runs the real script against a
  scratch tree. Production never sets them.
- Commands with side effects (`curl`, `docker`, `sudo`, `systemctl`, `sysctl`)
  are stubs in `scripts/tests/stubs/` that record their calls.
- A bug fix comes with the test that failed before it.
- Secrets read from `.env` use `grep -m1 '^NAME=' | cut -d= -f2-` and reach
  their destination without another round of shell, `sed` or JSON parsing:
  `jq --arg`, `printf '%s'`, bash replacement with a quoted replacement.

Data that goes to production on push is validated first: `scripts/checks/`
holds the validators (`check-pihole-dns.py` runs in the `test` job and as the
first step of the Pi-hole sync workflow, so an invalid record never reaches the
LAN's DNS).

## File and folder naming

Lowercase kebab-case for every file and folder in the repo (`.yaml`, `.sh`, `.md`, ...): `sqlite-backup.yaml`, `notify-mount-failure.sh`. Never CamelCase, snake_case or UPPERCASE in a file name, even when the document's internal title uses other casing. Only names imposed by an external tool are exempt (e.g. `Dockerfile`, `README.md`, `LICENSE`).

## Comments

Comments in YAML, scripts and Terraform are short: one or two lines, three at
the most. They say **why**, never what the line already says, and they are
written for someone who has the file open and needs to not break it.

The narrative belongs in `docs/`: the incident, the alternatives
weighed, the measurements, the history. A comment that needs a paragraph is a
comment pointing at the wrong place, so it becomes one line plus a reference
("see X in docs/..."). Docs can be long; the config files are not.

What earns a comment in the file itself is the thing that bites at the keyboard
and has no other warning: a value that looks arbitrary and is not
(`pids_limit: 64`), a field whose format changed between versions, a trap that
silently produces the wrong result (the missing leading `---` in the kubeadm
config). What does not: restating the key below it, describing what the service
is, or explaining a decision that `docs/` already explains.

CI and pre-commit enforce the limit (`scripts/checks/check-comments.py`). A longer block is
allowed only at the top of a file listed in `scripts/checks/comment-headers.txt`.

Applies to docs too: a file that grows past what an operator reads at the
keyboard is split by topic, leaving a link.

## scripts/ layout

No script lives directly in `scripts/`. Each goes in a subfolder by **function**, not by app:

```
scripts/
├── backup/       # consistent snapshots (SQLite/Postgres) and Restic, plus restic-excludes.txt
├── checks/       # validators for data that reaches production on push
├── setup/        # config provisioning/rendering, run manually once or when the config changes
├── networking/   # DNS sync, VPN forwarding rules, mount failure notification
├── immich/       # Immich-specific utilities
├── inventory/    # the service inventory that CI checks against README.md
├── monitoring/   # checks for things no Prometheus exporter covers
├── shell/        # interactive helpers sourced from ~/.bashrc on the hosts
└── tests/        # bats tests of the scripts that change production, with stubs/ and fixtures/
```

systemd units, sysctl and other host files are not scripts: they live in `hosts/<host>/rootfs/` (see `hosts/README.md`).

**A script started by a systemd unit must be committed executable.** The units use `ExecStart=/opt/homelab/scripts/<folder>/<script>`, and systemd cannot exec a file without the bit: it fails with `status=203/EXEC`. Found on 2026-11-18 with `tailscale-forward.service`, which had been failing every five minutes since the zangetsu reboot of 2026-11-16, leaving the `DOCKER-USER` ACCEPT rules unapplied and the subnet router silently dropping traffic to other LAN hosts. The six `notify-*-mount-failure.service` units had the same defect, which would have silenced exactly the alert they exist to send.

A backup script for a new app goes in `backup/`, not a new folder. Create a subfolder only for genuinely distinct functionality. When a script moves, update every reference to it, including `command:` in Dagu DAGs (`docker/services/automation/dagu/dags/`) and `ExecStart=` in the units under `hosts/<host>/rootfs/etc/systemd/system/`, which use absolute paths (`/opt/homelab/scripts/<folder>/<script>`).
