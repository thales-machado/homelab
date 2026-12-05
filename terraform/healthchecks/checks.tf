# Named for what actually pings it: the DAG n8n-backup-urahara carries this
# check's id, while the DAG named sqlite-backup pinged nothing at all, so the
# green light on "sqlite-backup" was borrowed from another job on another host.
# Renaming kept the id, the URL and the history: with this provider a name
# change is an in-place update, not a replacement.
resource "healthchecksio_check" "n8n_backup_urahara" {
  name     = "n8n-backup-urahara"
  schedule = "35 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 900
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

# The check the sqlite-backup DAG never had. Named for its host, like every
# other pair here. Its id only exists after the first apply: read it from the
# ping_urls output and wire it into the DAG.
resource "healthchecksio_check" "sqlite_backup_zangetsu" {
  name     = "sqlite-backup-zangetsu"
  schedule = "30 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 900
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

# Raft snapshot of OpenBao, taken on urahara before Restic (02:45) picks up
# /opt/apps/openbao/db-backup/; docs/services/openbao/README.md.
resource "healthchecksio_check" "openbao_backup_urahara" {
  name     = "openbao-backup-urahara"
  schedule = "38 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 900
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "sqlite_backup_urahara" {
  name     = "sqlite-backup-urahara"
  schedule = "20 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 900
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "postgres_backup" {
  name     = "postgres-backup"
  schedule = "35 2 * * *"
  timezone = "America/Sao_Paulo"
  # 900s false-alarmed twice: first attempt SIGKILLed (RPi5 memory
  # pressure during the Immich dump), Dagu's retry only finished ~15min
  # later. 1500s covers one full retry with no false alarm.
  grace    = 1500
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restic_backup_zangetsu" {
  name     = "restic-backup-zangetsu"
  schedule = "40 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 2700
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restic_backup_urahara" {
  name     = "restic-backup-urahara"
  schedule = "45 2 * * *"
  timezone = "America/Sao_Paulo"
  grace    = 2700
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restic_prune_zangetsu" {
  name     = "restic-prune-zangetsu"
  schedule = "0 4 * * 0"
  timezone = "America/Sao_Paulo"
  grace    = 3600
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restic_prune_urahara" {
  name     = "restic-prune-urahara"
  schedule = "30 4 * * 0"
  timezone = "America/Sao_Paulo"
  grace    = 3600
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "immich_album_naming" {
  name     = "immich-album-naming"
  schedule = "0 4 * * 0"
  timezone = "America/Sao_Paulo"
  grace    = 1800
  tags     = ["dagu"]
  channels = [data.healthchecksio_channel.homelab.id]
}

# Adopted via `terraform import` (predates this file) - never recreate,
# the id must stay stable. Pings /fail on purpose: "down" here means
# "GHCR has an update to review", not "the job broke".
resource "healthchecksio_check" "wolf_image_check" {
  name     = "wolf-image-check"
  desc     = "Wolf pinned digests vs. GHCR. A failure means an update is available, not a broken job."
  schedule = "0 9 1 * *"
  timezone = "America/Sao_Paulo"
  grace    = 172800
  tags     = ["dagu", "homelab"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restore_test_zangetsu" {
  name     = "restore-test-zangetsu"
  desc     = "Monthly: restic check on 1/12 of the data, restore and validation of every db-backup/ (scripts/backup/restore-test.sh)."
  schedule = "30 5 1 * *"
  timezone = "America/Sao_Paulo"
  grace    = 7200
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restore_test_urahara" {
  name     = "restore-test-urahara"
  desc     = "Monthly: restic check on 1/12 of the data, restore and validation of every db-backup/ (scripts/backup/restore-test.sh)."
  schedule = "45 5 1 * *"
  timezone = "America/Sao_Paulo"
  grace    = 7200
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

# Off-site copy to Cloudflare R2 (scripts/backup/offsite-copy.sh). A failure
# can also mean the size guard tripped: read the last line of the DAG log
# before retrying. Grace covers a slow upload after a big change on the NAS.
resource "healthchecksio_check" "offsite_copy_zangetsu" {
  name     = "offsite-copy-zangetsu"
  desc     = "Weekly: latest restic snapshot of zangetsu copied from the NAS to R2, with the OFFSITE_MAX_GB guard."
  schedule = "0 5 * * 0"
  timezone = "America/Sao_Paulo"
  grace    = 21600
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "offsite_copy_urahara" {
  name     = "offsite-copy-urahara"
  desc     = "Weekly: latest restic snapshot of urahara copied from the NAS to R2, with the OFFSITE_MAX_GB guard."
  schedule = "30 5 * * 0"
  timezone = "America/Sao_Paulo"
  grace    = 21600
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restore_test_offsite_zangetsu" {
  name     = "restore-test-offsite-zangetsu"
  desc     = "Monthly: restore test of the R2 copy (scripts/backup/restore-test.sh --offsite)."
  schedule = "30 5 2 * *"
  timezone = "America/Sao_Paulo"
  grace    = 7200
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}

resource "healthchecksio_check" "restore_test_offsite_urahara" {
  name     = "restore-test-offsite-urahara"
  desc     = "Monthly: restore test of the R2 copy (scripts/backup/restore-test.sh --offsite)."
  schedule = "45 5 2 * *"
  timezone = "America/Sao_Paulo"
  grace    = 7200
  tags     = ["dagu", "backup"]
  channels = [data.healthchecksio_channel.homelab.id]
}
