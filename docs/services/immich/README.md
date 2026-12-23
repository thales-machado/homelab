---
service: immich
runtime: docker
host: urahara
compose: docker/services/content/immich/
backup: postgres dump zangetsu 02:35 (immich-db over 192.168.15.215:5433); media on lemon-drive
agent:
  restart: approval
  update: approval
  config: approval
  data: never
---

# Immich

`immich-server` and `immich-machine-learning` are pinned to the same tag and
never follow Watchtower: on 2026-12-22 Watchtower moved `:release` from v3 to
v4, whose migrations failed on our database, and Immich was down for a day
(`docs/incidents/2026-12-22-immich-v4-via-watchtower.md`).

## Update

1. Read the release notes of every version in between, and the migration guide
   of a major. The database is `pgvector/pgvector:pg16` with
   `DB_VECTOR_EXTENSION=pgvector`, not Immich's own Postgres image: check that the
   new version still supports it.
2. Confirm last night's dump exists on zangetsu
   (`/opt/apps/immich/db-backup/immich-<date>.dump`) and lists the tables
   (`pg_restore --list`).
3. Change the tag of both services in one commit and push.
4. Follow `docker logs -f immich-server` until the migrations and the
   `Reindexing ...` lines finish without `Query failed`.

## When something breaks

| Symptom | Fix |
|---|---|
| `could not resize shared memory segment ... No space left on device` while reindexing | `/dev/shm` of `immich-db` too small for the parallel HNSW build: raise `shm_size` |
| Server restarts in a loop after an update | the database is ahead of or behind the image: restore last night's dump into an empty data directory with the matching image (`DB_SKIP_MIGRATIONS=true` during the restore) |
