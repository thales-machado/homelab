# The nightly backup (scripts/backup/backup-openbao.sh): take a raft snapshot,
# nothing else. Restoring one needs the admin.
path "sys/storage/raft/snapshot" {
  capabilities = ["read"]
}
