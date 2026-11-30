# urahara DAGs failed with SSH `key mismatch`

## Summary

From 2026-11-28 to 2026-11-30 every urahara DAG that uses `ssh.run` (backups included) failed. It looked like a Dagu version regression.

## Root cause

`/opt/apps/dagu/ssh/known_hosts` on zangetsu had only the `ssh-ed25519` entry. Go's `knownhosts` client returned `key mismatch` (not `unknown host`) every time it negotiated `ecdsa-sha2-nistp256` or `ssh-rsa` instead.

## Fix

Regenerated with `ssh-keyscan <host> | sort -u > known_hosts`, with no `-t`, so it holds every algorithm the target offers.

## Rule it produced

`known_hosts` for `ssh.run` has one entry per host-key algorithm; regenerate it whenever a target's SSH setup changes. See [backup.md](../operations/backup.md#rules).
