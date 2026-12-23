# Immich down after Watchtower pulled v4

## Summary

From 2026-12-22 21:30 UTC until the fix on 2026-12-23, Immich (`immich.thalespm.me`
and the LAN route) did not answer: `immich-server` restarted more than 2,200
times. No data was lost.

## Root cause

- `immich-server` and `immich-machine-learning` ran the `:release` tag with the
  Watchtower label. Watchtower pulled v4.0.1, a major with database changes,
  with no one reading its notes.
- v4's schema migrations ran, then it rebuilt the HNSW vector indexes in
  parallel. Each build asks Postgres for a 64MB shared memory segment; Docker's
  default `/dev/shm` is 64MB, so `CREATE INDEX ... USING hnsw` failed with
  "could not resize shared memory segment" and the server exited, every time.

## Fix

- `shm_size: 512mb` on `immich-db`.
- Both images pinned to `v4.0.1`, Watchtower label removed: updates are now
  manual (`docs/services/immich/README.md`).
- The dump of 2026-12-22 02:35 (before the update) was checked with
  `pg_restore --list` and kept as the way back.

## Lesson

A stateful app with schema migrations is never on a floating tag with
Watchtower: same rule as Authentik and the databases.
