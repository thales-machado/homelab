# AGENTS.md

Rules for any agent (Claude Code, Codex, the operations bot) working in this
repository. Keep this file short: details live in `docs/` (start at `docs/README.md`).

## Where things live

- `hosts/HOST/compose.yaml`: what runs on each host. Its `include:` list
  is the only source of truth; a fragment outside every `include:` is legacy.
- `docker/services/CATEGORY/NAME/`: Compose fragments (catalog).
- `hosts/HOST/rootfs/`: host config outside Docker, installed by
  `hosts/apply.sh HOST --check|--apply`.
- `k8s/`: one folder per cluster. `terraform/`: always through `tf` (see
  `docs/operations/terraform.md`).
- `docs/README.md`: documentation index. A service `NAME` has its runbook in
  `docs/services/NAME/README.md`.
- `docs/conventions/`: the rules, one file per topic. Read the topic of the task,
  and always `repo.md` (naming, comments, layout), which applies to every task.
- `docker/README.md`, `k8s/README.md`, `hosts/HOST/README.md`: how each place
  (runtime, cluster, host) is operated.

## Rules that never bend

- **Commit straight to `main`**, no PR. Pull with rebase first, push after.
  If CI fails on your commit, fix it or `git revert` it yourself, at once.
- **Every push to `main` deploys both hosts** (CI -> Komodo -> `docker compose
  up -d`). Compose recreates only services whose config changed, so a push of
  docs or unused scripts touches nothing. A push that changes what runs (a
  fragment in an `include:`, a host `compose.yaml`, a DAG, a Traefik route) is
  a production change: it follows the service's `agent:` permissions below.
- Anything run on a host (SSH, `apply.sh --apply`, `tf apply`, editing the real
  `.env`) needs explicit approval from Thales, unless the runbook allows it.
- **Where commands run**: give every command for one host, run in an SSH
  session opened from Thales's workstation (WSL or PowerShell). Never SSH from
  one host to another (`ssh urahara` typed on zangetsu, or the reverse). The
  only host-to-host SSH is Dagu's `ssh.run` (docs/operations/backup.md).
- **Secrets**: never print a value. Service secrets live in OpenBao and reach
  hosts and the cluster through `bao-agent` and External Secrets; the host
  `.env` keeps only the ops env (`docs/operations/secrets.md`). Refer to a
  variable as `${NAME}`. Never write a secret to the repo, a doc or a chat.
- **Destructive or irreversible actions** (delete data, drop volumes, reboot,
  change mounts, prune) always need approval, whatever a runbook says.
- **Context stays in the repo**: a decision, an incident or a procedure is
  written to `docs/`, never only in a chat.
- When a rule is missing, ask. Do not infer a convention from old code.
- Never guess a service's internal port, nor whether a service is public:
  find the port as `docs/conventions/compose.md` says; ask before making
  anything public (`docs/conventions/exceptions.md`, "Public services").

## Agent permissions per service

Every `docs/services/NAME/README.md` starts with frontmatter:

    agent:
      restart: free       # free | approval | never
      update: approval
      config: approval
      data: never

`free` = do it and report. `approval` = ask first. `never` = a human does it.
No frontmatter means `approval` for everything. A runbook in `docs/operations/`
can carry the same `agent:` block, keyed by its own steps
(`docs/operations/host-update.md`).

## Engineering principles

1. **Use what exists before building.** Before writing a parser, validator,
   retry, watcher or script, use the established tool, the upstream feature or
   the helper already in this repo (`tf`, `homelab-cp`, `hosts/apply.sh`). A
   review finding that proposes a hand-made version of something a tool already
   does is fixed by using the tool.
2. **Fix the cause, not the symptom.** A defect is fixed with a guarantee in
   code or config (ordering, validation, a check that blocks the deploy), never
   with an alert that tells us it happened again. Monitoring is for failures
   that are external or cannot be prevented (NAS down, ISP, disk dying).
3. **Judge findings against the task.** A defect in what the task asks for is
   fixed now. A real problem outside the task goes to `docs/backlog.md` with
   enough context to pick it up cold. Wording or style remarks are dropped.

## Claude Code

- Skills in `.claude/skills/` (`backup`, `host-update`, `komodo`, `traefik`, `wolf`): load the
  one that matches the task; each names the runbook to read first.
- `/new-service` (`.claude/commands/new-service.md`) adds a service.
