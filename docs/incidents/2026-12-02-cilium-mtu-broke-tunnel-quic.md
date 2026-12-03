# Cilium dropped the pod MTU and the seireitei tunnel lost QUIC

## Summary

`thalesmachado.net`, `it-tools.thalespm.me` and the cfgate canary answered 530 (Cloudflare 1033). `thalesmachado.net` was down from 2026-12-02 18:54 UTC to 2026-12-03 23:02 UTC; the canary flapped until 2026-12-03 09:13 and then stayed down. Pods, Argo CD and the cfgate controller were healthy throughout; only the two `seireitei-cloudflared` pods were failing, every dial ending in `failed to dial to edge with quic: timeout`.

## Root cause

With `devices` and `MTU` on auto-detection, Cilium follows the devices that exist on the host. After urahara rebooted, the agent started at 18:48 UTC with `eth0` only and the tunnel connected over QUIC at 18:49. The `tailscale` container started later, and at 18:50:30 Cilium added `tailscale0` (MTU 1280) to its devices. The pod MTU fell to 1280 and the pod route to 1230, too small for cloudflared's QUIC. The DockFlare tunnel on the same host, on a Docker network at 1500, kept working over QUIC.

Confirmed by the fix: with only the MTU changed, and `tailscale0` still in the devices, the same cloudflared pods reconnected over QUIC. The exact packet that was too large was not captured.

Uptime Kuma also has `thalesmachado.net` down from 2026-11-30 17:02 to 2026-12-02 18:47 UTC. It may be the same cause; it was not investigated.

## Fix

`MTU: 1500` in `k8s/cluster/cilium-values.yaml` (Helm revision 4), then `kubectl -n kube-system rollout restart ds/cilium`: the chart changes only the ConfigMap, so the agent does not restart by itself. `devices` stays on auto because Tailscale clients may reach the LAN Gateway (`192.168.15.241`) through `tailscale0`. Argo CD still opens over Tailscale after the change (Thales, 2026-12-03).

A `rollout restart` of `seireitei-cloudflared` is undone by the cfgate controller.

## Rule it produced

Pin Cilium's `MTU` on a host that also runs Tailscale. When a tunnel times out over QUIC, compare `ip route` in the pod's network namespace with the host before blaming the ISP.

## Follow-up

Uptime Kuma showed the monitors red for over a day and Thales reports no WhatsApp alert. They have a notification attached, with `resend_interval` 0; why the first one did not arrive was not investigated. See "Review alert coverage" in the [backlog](../backlog.md).
