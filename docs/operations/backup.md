# Backup: databases and multi-host Restic

## Databases

Every database a service uses (SQLite, Postgres, …) needs a consistent snapshot taken by a script in Dagu, following `sqlite-backup.yaml` / `postgres-backup.yaml`. Restic's hot copy is never enough on its own: a database copied while in use can be corrupt.

- **SQLite**: `scripts/backup/backup-sqlite.sh`, DAG `sqlite-backup` (02:30, zangetsu). Uses SQLite's own `.backup`, writes to `<app>/db-backup/` and keeps the 7 most recent.
  - **Exception, n8n (urahara)**: the first SQLite service outside zangetsu, where a local `docker.run` cannot reach the file. It uses `scripts/backup/backup-n8n-sqlite.sh` plus `scripts/backup/rename-n8n-workflow-backups.sh`, DAG `n8n-backup-urahara` (02:35, `action: ssh.run`, same `\$` escaping and `shell: /bin/sh` quirk as `restic-backup-urahara`), and pings Healthchecks by IP:port (`192.168.15.214:8000`) instead of the container name.
- **OpenBao (raft, seireitei on urahara)**: `scripts/backup/backup-openbao.sh`, DAG `openbao-backup-urahara` (02:38, `action: ssh.run`). It runs on the host, not in a container, because it needs the host's `kubectl`: it mints a 10-minute token for the service account `openbao-backup`, trades it for an OpenBao token through the kubernetes auth role of the same name (policy `raft-snapshot`, read on `sys/storage/raft/snapshot` only) and saves the snapshot to `/opt/apps/openbao/db-backup/openbao-<stamp>.snap`, keeping 7. No credential is stored. The live raft files under `/opt/seireitei/` stay excluded from Restic; the snapshot is what Restic and the off-site copy carry. `restore-test.sh` checks that the newest one unpacks and matches its own `SHA256SUMS`.
- **Postgres**: `scripts/backup/backup-postgres.sh`, DAG `postgres-backup` (02:35, zangetsu). One `pg_dump` per database; `paperless-db` and `immich-db` on urahara are reached over the network by IP:port, so the DAG does not have to run there. The runner container must be the **same Postgres major as or newer than the newest server in the stack**: `pg_dump` refuses a server newer than the client (`aborting because of server version mismatch`) but reads older servers fine. Confirmed in production: `komodo-postgres` (FerretDB's backend) runs Postgres 17 and a `postgres:16-alpine` runner kept the whole DAG retrying for hours. Bump the runner tag *before* adding a service whose Postgres is newer than it.
- **A new service with its own database** only needs a line in the matching script, never a new DAG. `scripts/backup/restic-excludes.txt` does not need editing either: its patterns are generic (any `.sqlite`/`.sqlite3`/`.db` plus `-wal`/`-shm` sidecars directly under `/opt/apps/<app>/`, and any `/opt/apps/<app>/db/`). Only touch it when the new database falls outside both patterns (an unusual file name, or a Postgres data dir not called `db/`).

Consequence: **n8n workflows are not exported as JSON into the repo.** n8n's `database.sqlite` already holds workflows, credentials and executions and is backed up above, so a parallel JSON copy is redundant and goes stale.

## Restic, multi-host

Filesystem backup of `/opt` and `/etc` with **Restic**, run as a throwaway container started by Dagu (`action: docker.run`, same pattern as the database DAGs). There is no persistent backup app: the DAG, the script and the exclude file are all in git instead of hidden in a web UI.

- **Repository**: a local path on a fixed CIFS mount, `nas-drive/backup/servers/<host>/restic` → `/mnt/backup/<host>`, with the same fixed `.mount` pattern as the media mounts (never `.automount`). `backup/` sits inside the `nas-drive` share (no OneDrive sync), and `servers/<host>/` keeps the homelab hosts apart from the other, unrelated backups stored under `backup/`. There is no remote-storage credential: to Restic this is a local filesystem, so each host's `.env` only needs `RESTIC_PASSWORD` (the repository encryption key).
- **DAGs, zangetsu**: `restic-backup-zangetsu` (02:40, after `sqlite-backup` and `postgres-backup`) and `restic-prune-zangetsu` (Sunday 04:00, `restic forget --prune` with GFS retention: 7 daily, 4 weekly, 6 monthly).
- **DAGs, urahara**: they run on the **same Dagu instance on zangetsu**, but with `action: ssh.run` instead of `docker.run`: the step connects over SSH and runs `docker run` there (`restic-backup-urahara` 02:45, `restic-prune-urahara` 04:30). Dagu cannot point a single *step* at a remote Docker daemon, only the whole process (`DOCKER_HOST` for the entire `dagu` container), which would break the local zangetsu DAGs. `ssh.run` avoids that without a second Dagu instance.
  - A dedicated SSH key (`dagu-restic-urahara`, ed25519) is generated outside the repo, lives in `/opt/apps/dagu/ssh/` on zangetsu (bind-mounted `:ro` into the container at `/opt/homelab-ssh`, never committed) and is authorized for `keydrop` on urahara.
  - The remote `docker run` uses `--network cloudflare-net` (urahara's network: same name, different subnet) and pings Healthchecks by IP:port (`192.168.15.214:8000`, published for this in `healthchecks.yaml`) because container names do not resolve across hosts. That IP also has to be in the Healthchecks `ALLOWED_HOSTS`, or Django answers 400 to any Host header outside the list (seen in production as `HTTP/1.1 400 Bad Request`).
  - **Quirk worth remembering**: `ssh.run` runs `command:` through a real remote shell, unlike a local `docker.run`, which goes straight to the Docker API with no shell in between. It matters because the command is `docker run ... sh -c "… \$var and \$(subshell)"`: unescaped, the **outer remote shell** expands `$envf` and `$(...)` before the container exists, leaving the variable empty (`Fatal: an empty password is not allowed`). It needs `\$` **and** an explicit `shell: /bin/sh` in the step's `with:`; without the explicit shell, Dagu itself strips the `\` before sending the command over SSH, reproducing the same bug. Tested with a throwaway DAG before touching the real ones.
- **Exclude file**: `scripts/backup/restic-excludes.txt`, non-recursive patterns (`/opt/apps/*/*.sqlite`, not `/opt/apps/**/*.sqlite`), so they match only files directly in an app's folder and never the contents of `db-backup/` one level deeper. The database backups themselves are never excluded by accident.
- **Restore**: a standalone container with the same repository mount (`/mnt/backup/<host>:/repo`) and `restic restore latest --target <path>`, or `restic snapshots` to pick a specific point.
- Every host with data to protect needs its own mount and its own pair of DAGs (backup and prune). Never one central repository trying to cover both hosts.

## Restore test

A green backup check only proves the job ran. `scripts/backup/restore-test.sh`
proves the data comes back, once a month per host (DAGs `restore-test-zangetsu`
on the 1st at 05:30 and `restore-test-urahara` at 05:45, each with its own
Healthchecks check):

1. `restic check --read-data-subset=M/12`, M being the month, so the whole
   repository is read once a year without reading it all over CIFS at once.
2. `restic restore latest` of every `/opt/apps/*/db-backup/` of that host.
3. The newest file of each database must be usable: SQLite passes
   `PRAGMA integrity_check` and has tables; a Postgres dump lists table data
   with `pg_restore --list`. There is no full restore into a live database.
4. The newest restored dump must be younger than 26 h, which catches a dump
   that stopped being refreshed while Restic kept copying the old one.

The last line of the DAG log is the summary (snapshot, subset, how many
databases passed, age of the newest dump). The runner is `postgres:17-alpine`,
the same image as `postgres-backup`, because `pg_restore` must be the same
major as or newer than the `pg_dump` that wrote the dumps: bump both together.

## Off-site copy (Cloudflare R2)

The NAS repositories are the primary. Once a week the latest snapshot of each
host is copied to the R2 bucket `homelab-backup`, one prefix per host
(`s3:https://<CF_ACCOUNT_ID>.r2.cloudflarestorage.com/homelab-backup/<host>`),
so a fire, theft or ransomware that takes the house still leaves the backups.

- **Infrastructure**: `terraform/cloudflare/r2-backup.tf` creates the bucket, a
  lifecycle rule that aborts multipart uploads left by a dropped connection,
  and an account token with object read/write on this bucket only. Its S3
  credentials (`tf cloudflare output backup_r2_access_key_id` and
  `-raw backup_r2_secret_access_key`) go into both hosts' `.env` as
  `RESTIC_R2_ACCESS_KEY_ID` and `RESTIC_R2_SECRET_ACCESS_KEY`.
- **Copy**: `scripts/backup/offsite-copy.sh`, DAGs `offsite-copy-zangetsu`
  (Sunday 05:00) and `offsite-copy-urahara` (Sunday 05:30), after the weekly
  prunes. `restic copy ... latest` copies only the newest snapshot of the host,
  then `forget --keep-weekly 8 --keep-monthly 6 --prune` keeps the off-site
  repository bounded. The off-site repository was initialized with
  `--copy-chunker-params`, so blobs deduplicate between the two.
- **Size guard**: R2 bills per GB stored (10 GB free, then about US$0.015/GB,
  no egress fee). The copy refuses to run when the source repository is above
  `OFFSITE_MAX_GB` (35 zangetsu, 30 urahara, set in each DAG), and fails if the
  off-site one is still above it after prune. Worst case is about 65 GB, around
  US$1 a month. A trip shows as the `offsite-copy-<host>` check going down;
  the last line of the DAG log says which side is too big.
- **Restore test**: `restore-test-offsite-<host>`, on the 2nd at 05:30/05:45,
  runs `restore-test.sh <host> --offsite` against the bucket: same steps as the
  NAS test, with a 200 h freshness limit because the copy is weekly.
- **First copy**: about 38 GB, longer than a night on a home uplink. Run it by
  hand once (`docker run` with the DAG's command, or start the DAG in the Dagu
  UI and leave it) before relying on the schedule.
- **Password**: the copy opens with the same `RESTIC_PASSWORD`. It must also
  live outside the house, in a password manager that is not the homelab's own
  Vaultwarden (its data is inside these backups). Without it the bucket is
  unreadable.
- **Not append-only**: the hosts hold a read/write token, so root on a host
  could delete the bucket's objects. The protection is that NAS and R2 are
  independent copies an attacker has to destroy separately. An R2 bucket lock
  would block that, but it also blocks restic's prune; revisit if the threat
  model changes.

Restore from R2 on any machine with restic:

```bash
export AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=... AWS_DEFAULT_REGION=auto
export RESTIC_REPOSITORY=s3:https://<CF_ACCOUNT_ID>.r2.cloudflarestorage.com/homelab-backup/<host>
restic snapshots
restic restore latest --target /tmp/restore --include '/source/opt/apps/<app>'
```

## What is not covered

| Data | Copies | Risk |
|---|---|---|
| Restic repositories (`/opt` and `/etc` of both hosts, database dumps) | Live data on the host + one repository on the NAS + weekly copy in R2 | Up to a week of changes exists only at home: a house-level loss restores to the last Sunday copy. |
| `lemon-drive` (Immich and Paperless media, personal files) | NAS + OneDrive sync | A sync propagates deletions, overwrites and ransomware encryption. The only protection against those is OneDrive's own version history and recycle bin, which keep changes for a limited time. |
| `/mnt/games-4tb` (local disk on urahara) | None | Deliberately without backup. |
| `/mnt/downloads/*`, `/mnt/remote/` | Excluded from Restic on purpose | Re-downloadable or someone else's copy. |

## Rules

- Every database (SQLite, Postgres) is backed up by a **consistent snapshot** taken by a Dagu DAG before Restic runs. Restic's copy of a live database file is never trusted.
  - SQLite: `scripts/backup/backup-sqlite.sh` (`.backup`), DAG `sqlite-backup`; n8n on urahara uses `scripts/backup/backup-n8n-sqlite.sh`, DAG `n8n-backup-urahara`.
  - Postgres: `scripts/backup/backup-postgres.sh` (`pg_dump`), DAG `postgres-backup`. The runner image must be the same Postgres major as or newer than the newest server in the stack; `pg_dump` refuses newer servers.
  - Snapshots go to `/opt/apps/<app>/db-backup/`.
- A new service with its own database is added to the existing script; never a new DAG.
- The script and the DAG that runs it are one unit: a database added to a backup script must get, in the same commit, its app directory in the DAG's volumes and any credential the script reads in the DAG's exports. Two silent week-long failures came from exactly this (calnode missing from the volumes, `EVOLUTION_DB*` missing from the exports): the script dies on that entry, the DAG exits non-zero, and every other database in the same run still gets backed up, so only the Healthchecks alert shows it.
- `scripts/backup/restic-excludes.txt` excludes the live database files (`*.sqlite`/`*.db` + `-wal`/`-shm` directly under `/opt/apps/<app>/`, and `/opt/apps/<app>/db/`). Its patterns are non-recursive so `db-backup/` is never excluded. Edit it only for a database outside those patterns.
- Filesystem backup is Restic (`/opt` + `/etc`), one repository per host on a fixed NAS mount (`/mnt/backup/<host>`), each with its own backup + prune DAG pair. Never a central repository for several hosts.
- urahara's DAGs run from zangetsu's Dagu via `action: ssh.run`. A `command:` with `$`/`$()` must escape `\$` **and** set `shell: /bin/sh`, or the variable arrives empty.
- `ssh.run`'s `known_host_file` (`/opt/apps/dagu/ssh/known_hosts` on zangetsu, generated outside the repo via `ssh-keyscan`) needs one entry **per host-key algorithm the target sshd offers**, not just one. With only one, Go's `knownhosts` client returns `key mismatch`, not `unknown host` ([incident 2026-11-28](../incidents/2026-11-28-dagu-ssh-known-hosts-mismatch.md)). Regenerate with `ssh-keyscan <host> | sort -u > known_hosts` (no `-t` flag, so it captures every algorithm) whenever a target's SSH setup changes.
- n8n workflows are not exported as JSON to the repo; `database.sqlite` is already backed up.
