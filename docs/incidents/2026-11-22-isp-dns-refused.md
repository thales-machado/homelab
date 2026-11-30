# ISP resolver answered REFUSED to everything

## Summary

While testing a public secondary DNS, the ISP resolver `177.93.168.20` answered `REFUSED` to every query, `google.com` included, after about 130 queries, and stayed that way for over 15 minutes. Measured before that: 26ms against 0.9ms for the Pi-hole VIP on a cache hit.

## Root cause

Rate limiting on the ISP resolver. A secondary is only reached when the primary dies and every client in the house switches at once, which is exactly the burst that trips the limit. `REFUSED` is a valid answer the client accepts, not a timeout it retries elsewhere.

## Fix

Router DHCP hands out the VIP `192.168.15.248` as DNS 1, the replica `192.168.15.215` as DNS 2, and a public resolver only as DNS 3.

## Rule it produced

No ISP or public resolver as the secondary. See "Pi-hole HA" in [network.md](../architecture/network.md#pi-hole-ha).
