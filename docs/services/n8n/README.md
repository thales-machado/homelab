---
service: n8n
runtime: docker
host: urahara
compose: docker/services/automation/n8n/
backup: sqlite n8n-backup-urahara 02:35 + restic urahara 02:45
agent:
  restart: free
  update: approval
  config: approval
  data: never
---

# n8n

- Edit workflows through the REST API (`X-N8N-API-KEY: ${N8N_API_KEY}` on `http://n8n:5678/api/v1/...`), never by editing `database.sqlite`, so the container never has to stop. `N8N_WEBHOOK_SECRET` validates incoming webhooks and does not work for the API.
- **Names** are always in English, for the workflow and for every node. A node referenced by name (`$('Node Name')` in expressions/code) must have every reference updated in the same rename, or executions break.
- **Format** `<System> | <Category> | <Subject - Action>`, dropping the last levels when they add nothing:
  - **System**: root namespace, the origin/integration (e.g. `Homelab`, `WhatsApp`).
  - **Category**: functional group inside the system (e.g. `Ops`, `Direct`). Omitted for a cross-cutting workflow (e.g. `Homelab | Error Notifier`).
  - **Subject - Action**: when several workflows in a category share a subject, the subject comes first, then ` - ` and the action (e.g. `Ops - Commands`), so the list scans by subject. When every workflow in the category has its own subject, the action alone is enough.
  - Separators: `|` between levels, `-` between subject and action, `&` to join two related actions (`Download & Parse`).
- Pending: the "Homelab" folder in n8n is not consistent yet (`Homelab Notify` without pipes vs `Homelab | Ops - Commands` / `Homelab | Error Notifier`). Do not rename without explicit confirmation.
- **Every alert path ends at the `Homelab Notify` workflow**, on the webhook path `/webhook/homelab-notify`. From a container on either host it is reachable through Traefik (`https://n8n.lan.thalespm.me/webhook/homelab-notify`) and directly (`http://192.168.15.215:8097/webhook/homelab-notify`, the cross-host IP:port pattern). **Anything that runs on the host rather than in a container must use the direct form**, because it fires at boot, before Pi-hole and Traefik are up: ([incident 2026-11-19](../../incidents/2026-11-19-mount-failure-alert-could-not-fire.md)) The Healthchecks integration uses the direct form too. Watchtower, Healthchecks and Uptime Kuma cannot set a custom header, so the `Validate Origin` node recognises them by the **shape of the payload** and answers `401 {"status":"error","message":"Origem nao reconhecida"}` to anything else. A hand-made `curl` therefore has to imitate the real payload (`{"title":"Watchtower updates on <host>","message":"..."}`, `{"title":"Healthchecks","message":"..."}`) or it is rejected: that 401 is the workflow working, not a broken route.
- **shoutrrr must use `generic://`, never `generic+https://`.** With the `generic+` prefix every query variable is escaped and forwarded to the server instead of configuring shoutrrr, so `?template=json` is ignored, the body arrives as plain text with no `title`/`message`, and `Validate Origin` rejects it. `generic://` already defaults to https. ([incident 2026-11-19](../../incidents/2026-11-19-watchtower-notifications-dropped.md))
- **Node layout** when inserting nodes through the API (`position: [x, y]`): at least **200px** horizontally between consecutive depth columns and **120px** vertically between parallel nodes (branches of an IF/Switch). Inserting into an existing chain means shifting `position` for every later node, not only the new one. A node in a straight chain keeps the same `y` as its neighbours; only vary `y` for real branches.
