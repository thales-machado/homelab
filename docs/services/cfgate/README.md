---
service: cfgate
runtime: k8s
host: urahara (seireitei)
manifests: k8s/platform/cfgate/
backup: none (state lives in Cloudflare and Git)
agent:
  restart: approval
  update: approval
  config: approval
  data: never
---

# cfgate (public exposure from seireitei)

**Public exposure is cfgate, LAN exposure is Cilium.** An app that needs both
gets two `HTTPRoute`s, one per parent Gateway (`lan` in `gateway`, `public` in
`cfgate-edge`) - same resource kind on both paths, which is why Gateway API was
worth standardising on. A namespace opts in to the public Gateway with the
label `cfgate-routes: "true"`, set in its Argo `managedNamespaceMetadata`.

**`cfgate.thalesmachado.net` is a canary, not a test leftover.** It serves a
fixed string from `cfgate-edge` with no application behind it, so a check on it
reports the public path alone. Without it, one failing check cannot say whether
the tunnel or the app broke. It is also where a cfgate change is tried before
any real hostname.

**One writer per public hostname: DockFlare or cfgate, never both.** Cloudflare's
DNS API has no conditional write, so a TXT ownership marker is not a lock. cfgate
refuses to touch a record it does not own, which is what makes coexistence safe,
but a hostname being migrated must have its DockFlare labels removed first and
only then be adopted. Verified on 2026-11-23: a full create/delete cycle in
`thalesmachado.net` left the DockFlare apex untouched, still with no comment.

**Never save a cfgate record in the Cloudflare dashboard.** Opening one of
cfgate's own records there and pressing save, even with nothing changed, wraps
its content in quotes, because the dashboard quotes TXT content on save while
the API stores what it is sent. cfgate compares the ownership TXT as raw text,
so the quoted value stops matching: it declares `ownership conflict ... owned by
different controller`, the `CloudflareDNS` goes `Ready=False`, the hostname's
write sits in `pendingWrites`, and the reconcile retries every 40 seconds
forever. Nothing alerts, because the record already in the zone keeps serving
and the hostname answers 200 throughout. See [incident 2026-11-24](../../incidents/2026-11-24-cfgate-quoted-txt-ownership.md). The repair is to strip the quotes from the record's content,
which `status.records[].status` and the ownership TXT read through the API will
confirm; enumerate every `_cfgate.*` record rather than the ones you remember,
since the dashboard marks the healthy, unquoted ones with a warning icon and
leaves the broken one unmarked. The fix is upstream in cfgate/cfgate#117, which
also makes cfgate write the quoted form so the warning stops appearing on new
records. The rule here lifts only when an official image carrying it is
actually running: merged is not released, and released still needs the chart
version in `k8s/argocd/applications/cfgate.yaml` to move off 1.10.0. Until
then the dashboard stays read-only for these records.

**Monitor cfgate via `kube-state-metrics`' `customResourceState` (object state), not cfgate's own gauge.** The gauge is just a last-reconcile timestamp and stayed "healthy" through the 10h outage of that incident; the real error counter sits behind leader election, so a scrape misses it about half the time.

**A namespace label reaches the Gateway on a sync, not a refresh.** A route in
a namespace that does not yet carry `cfgate-routes: "true"` is rejected with
`NotAllowedByListeners`, and `argocd.argoproj.io/refresh=hard` does not
re-evaluate it - the stale condition stays. Force a sync of that app instead.
This cost time twice in one evening before being written down.

**An HTTPRoute filter rejects the whole route on cfgate.** Rule and backend
filters, method/header/query matches, timeouts, retries and session persistence
are unsupported: the route gets `Accepted=False` with `UnsupportedValue` and
contributes no forwarding rules at all, so a redirect or a header rewrite added
there takes the service down rather than being ignored. Edge behaviour of that
kind belongs at Cloudflare, or in the application - a canonical link tag in the
site beats a redirect rule nobody can find in a repo.

**Handing a hostname over from DockFlare takes a forced expiry.** Removing the
service from a host's `include:` and deleting its containers does not free the
name: DockFlare moves its rule to "pending deletion" with an 8-hour grace
period, and the CNAME stays pointing at the old tunnel for all of it. Expire
the rule in DockFlare's UI, confirm the record is gone, and only then add the
hostname to the cluster route - one writer per hostname, in that order. A
Komodo deploy does not remove the containers either: it runs `docker compose
up -d` without `--remove-orphans`, so they survive as orphans until
`docker rm -f`.

**A new public hostname can be invisible from inside the LAN.** Whoever resolved
the name before the record existed caches the NXDOMAIN for the zone's negative
TTL, and with Pi-hole HA that can be one instance only - the VIP holder
answering NXDOMAIN while the other answers correctly, which reads as a broken
record rather than a stale cache. `docker compose exec pi-hole pihole reloaddns`
flushes it ("Flushing DNS cache"), so the VIP holder's FTL does not need a
restart. This matters because Uptime Kuma resolves through Pi-hole: a monitor
created alongside a new hostname can fail for reasons that have nothing to do
with the service.

**`CloudflareDNS.spec.zones` lists one zone per route that exists.** An
undeclared zone is never read, and that is the containment while the controller
is alpha - the shared `CF_API_TOKEN` reaches both zones. Add `thalespm.me` in
the same commit that adds the first route in it, not before.

**The connector is an ordinary pod.** It carries neither `host` nor `ingress`
identity, so an app policy written for the Cilium Gateway drops every public
request. Its egress needs 7844 on **TCP and UDP**: `protocol: auto` tries QUIC
first and falls back to http2, so UDP-only blocking costs a retry cycle per
connector start.

**The Gateway API bundle stays at 1.6.3, for Cilium.** cfgate pins 1.6.2 for its
own validation and runs fine a patch behind; downgrading the bundle to match it
would break the Cilium operator on this kube-proxy-free cluster.

**`CloudflareTunnel` lives outside Argo.** `spec.cloudflare.accountId` has to be
a literal (the CRD takes no Secret reference) and this repo is public, so
`scripts/setup/setup-cfgate.sh` renders it from `CF_ACCOUNT_ID`. Same pattern as
`keepalived.conf`. The token Secret comes from OpenBao through External Secrets
(`k8s/platform/cfgate/external-secret.yaml`, `kv/shared/cloudflare`).

**The default connector image is a fork** (`ghcr.io/inherent-design/cloudflared`,
digest-pinned by the CRD), not Cloudflare's own. The fork is only required when
h2c is configured, which nginx does not use, so the official image is available
if the supply chain matters more than staying on the tested default.
