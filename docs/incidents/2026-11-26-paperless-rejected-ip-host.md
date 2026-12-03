# Paperless answered 400 to every client using its IP

## Summary

From 2026-11-26 16:03 UTC at the latest to 2026-12-03 22:59 UTC, `http://192.168.15.215:8000` answered 400 while `https://paperless.lan.thalespm.me` worked. The Uptime Kuma monitor was red and the Homepage widget uses the same address. The n8n workflow `WhatsApp | Direct | PIX Transaction Intake` calls it in 15 nodes; it did not run in that window, so no document was lost.

## Root cause

`PAPERLESS_URL` limits Django's `ALLOWED_HOSTS` to that hostname, and Django rejects any other `Host` with `DisallowedHost`. The last 200 on the monitor was on 2026-11-19; what changed between the two dates was not found.

## Fix

`PAPERLESS_ALLOWED_HOSTS=paperless.lan.thalespm.me,192.168.15.215,paperless-ngx` in the fragment. An unknown host still gets 400.

## Rule it produced

A service reached both by hostname and by `IP:port` (the cross-host pattern) has to allow both in its host check.

## Follow-up

The monitor was red for a week and Thales reports no WhatsApp alert. See "Review alert coverage" in the [backlog](../backlog.md).
