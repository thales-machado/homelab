# Off so split-horizon names get no public AAAA through Pi-hole (see
# "split horizon" in docs/conventions/dns.md).
resource "cloudflare_zone_setting" "thalespm_me_ipv6" {
  zone_id    = data.cloudflare_zone.thalespm_me.zone_id
  setting_id = "ipv6"
  value      = "off"
}
