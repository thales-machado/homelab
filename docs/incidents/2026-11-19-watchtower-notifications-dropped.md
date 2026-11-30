# Watchtower notifications silently dropped

## Summary

Watchtower's update notifications never reached WhatsApp, with no error on either side.

## Root cause

The shoutrrr URL used `generic+https://`. With the `generic+` prefix every query variable is escaped and forwarded to the server instead of configuring shoutrrr, so `?template=json` was ignored, the body arrived as plain text with no `title`/`message`, and n8n's `Validate Origin` node rejected it.

## Fix

Switched to `generic://`, which already defaults to https.

## Rule it produced

shoutrrr always uses `generic://`, never `generic+https://`. See [n8n](../services/n8n/README.md).
