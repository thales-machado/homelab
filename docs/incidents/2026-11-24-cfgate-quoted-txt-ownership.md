# cfgate stopped reconciling after a dashboard save

## Summary

Three times in one day, a cfgate-owned record was opened and saved in the Cloudflare dashboard. cfgate then retried every 40 seconds forever. One occurrence lasted ten hours and about 850 failed reconciles before anyone looked. Nothing alerted, because the record already in the zone kept serving and the hostname answered 200 throughout.

## Root cause

The dashboard quotes TXT content on save, even with nothing changed, while the API stores what it is sent. cfgate compares its ownership TXT as raw text, so the quoted value stopped matching: `ownership conflict ... owned by different controller`, `CloudflareDNS` `Ready=False`, the write stuck in `pendingWrites`.

## Fix

Strip the quotes from the record content, checking every `_cfgate.*` record through the API (the dashboard marks the healthy ones with a warning and leaves the broken one unmarked). Upstream fix in cfgate/cfgate#117. Monitoring moved to `kube-state-metrics` object state, because cfgate's own gauge stayed healthy through the outage.

## Rule it produced

Never save a cfgate record in the Cloudflare dashboard until an image with the upstream fix runs. See [cfgate](../services/cfgate/README.md).
