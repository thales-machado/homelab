output "ping_urls" {
  value = {
    sqlite_backup_zangetsu        = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.sqlite_backup_zangetsu.id}"
    n8n_backup_urahara            = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.n8n_backup_urahara.id}"
    openbao_backup_urahara        = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.openbao_backup_urahara.id}"
    wolf_image_check              = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.wolf_image_check.id}"
    sqlite_backup_urahara         = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.sqlite_backup_urahara.id}"
    postgres_backup               = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.postgres_backup.id}"
    restic_backup_zangetsu        = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restic_backup_zangetsu.id}"
    restic_backup_urahara         = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restic_backup_urahara.id}"
    restic_prune_zangetsu         = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restic_prune_zangetsu.id}"
    restic_prune_urahara          = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restic_prune_urahara.id}"
    immich_album_naming           = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.immich_album_naming.id}"
    restore_test_zangetsu         = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restore_test_zangetsu.id}"
    restore_test_urahara          = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restore_test_urahara.id}"
    offsite_copy_zangetsu         = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.offsite_copy_zangetsu.id}"
    offsite_copy_urahara          = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.offsite_copy_urahara.id}"
    restore_test_offsite_zangetsu = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restore_test_offsite_zangetsu.id}"
    restore_test_offsite_urahara  = "https://healthchecks.lan.thalespm.me/ping/${healthchecksio_check.restore_test_offsite_urahara.id}"
  }
}
