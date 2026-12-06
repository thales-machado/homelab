# Kubernetes: seireitei

One control-plane node, `urahara`, kubeadm on the 1.37 line, built 2026-11-23.
The reasoning lives in `docs/adr/0001-kubernetes-platform.md`; this file is the part
an operator needs at the keyboard.

`k8s/cluster/kubeadm-config.yaml` is the source of truth, and the phases that
apply it are idempotent: `kubeadm init phase etcd local --config <file>`
rewrites the static Pod manifest, `kubeadm init phase upload-config kubeadm
--config <file>` updates the in-cluster `kubeadm-config` ConfigMap that
`kubeadm upgrade` reads later. Changing only the manifest means the next
upgrade silently reverts it. Run the second phase after the first has settled:
rewriting the etcd manifest restarts etcd, and the upload phase fails with
`context deadline exceeded` if it runs while the API server has no etcd.

**Restarting the API server is followed by a cilium-operator restart, always.**
`kubeadm init phase control-plane apiserver` (or anything that rewrites the
static manifest) also restarts cilium-operator, and on 2026-12-04 its Gateway
API controller came back without reconciling new routes (see "After the API
server restarts" below; v1.20.5 retries CRD discovery for 30 s, so the cause is
elsewhere and is not fixed upstream yet). So the procedure is: apply the phase,
wait for `kubectl get --raw /readyz`, then
`kubectl -n kube-system rollout restart deploy/cilium-operator` and confirm an
`HTTPRoute` still shows `Accepted`. Recheck when Cilium is upgraded.

The file carries no leading `---`. kubeadm splits on the separator and a
comment-only first document fails with "kind and apiVersion is mandatory".
`extraArgs` is a list of `name`/`value` pairs in `v1beta4`, not a map.

**The CRI is the host's own containerd**, shared with the ~40 Docker
containers, with the CRI plugin already enabled and `SystemdCgroup` already
true. The namespaces (`moby` and `k8s.io`) do not mix, and restarting
containerd drops no container, because running containers are children of
`containerd-shim` rather than of the daemon. A dedicated runtime was weighed
and rejected: it would be a bespoke unit no documentation covers, and this
repo's own postmortems are mostly about bespoke pieces breaking later.

**`systemReserved` carries the Docker containers.** The kubelet cannot see
them, so without it the scheduler believes the whole 28 GiB is free and fills
the host until the OOM killer picks a victim, which could be Pi-hole or
Traefik. With `kubeReserved` 2Gi, `systemReserved` 14Gi and eviction at 1Gi,
allocatable lands at 11.2 GiB of 28.2 GiB.

**etcd metrics are scraped from outside the cluster**, by VictoriaMetrics on
zangetsu, job `etcd-seireitei` against `192.168.15.215:2381`. Port 2381 is the
unauthenticated metrics listener, not the client port 2379, and it is bound to
the host IP rather than `0.0.0.0`. The `seireitei-etcd-slow-fsync` rule has
`noDataState: Alerting` for that reason: silence means etcd stopped answering.
`/source/opt/seireitei/*` is excluded in `scripts/backup/restic-excludes.txt`,
and the `--device-read-bps` cap on the Restic DAG stays (PM-0010).

**Cilium replaces kube-proxy**, which `kubeadm init` skips via `skipPhases`.
`k8sServiceHost`/`k8sServicePort` are mandatory in the values: without them the
agent cannot reach the API server, because the ClusterIP it would use is the
service it has not provided yet. LoadBalancer addresses come from
`192.168.15.240/29` with `allowFirstLastIPs: "No"`, so the usable range is
`.241`-`.246`. The L2 announcement policy matches `^eth0$`, the LAN interface.
`node.kubernetes.io/exclude-from-external-load-balancers` is removed from the
node: kubeadm adds it to every control plane and announcement implementations
skip a node that carries it, so on a single node no LoadBalancer address would
ever appear (PM-0005). Check it again after every `kubeadm upgrade`.

**Traffic from the Gateway arrives as `reserved:ingress`, not as `host`.**
Cilium's Envoy runs in the host network, so its pod carries the node's address
and looks like the host, but the identity it presents to a backend is the
reserved `ingress` one. A namespace policy that allows only `host` passes the
kubelet's probes, passes a `curl` from the node, and silently drops every
request from the Gateway: Envoy answers 503 with `connection timeout` and
`cilium-dbg envoy admin clusters` shows the right endpoint with
`cx_connect_fail` equal to `cx_total`. Ingress rules need `host` for probes and
`ingress` for the Gateway.

**`fromEndpoints: [{}]` in a CiliumNetworkPolicy is allow-all, not
same-namespace.** An empty selector matches every endpoint, and the policy map
shows `match all` in `cilium-dbg monitor --type policy-verdict`. To mean the
namespace, say so: `matchLabels: {io.kubernetes.pod.namespace: <ns>}`. The
argocd policy carried that mistake from 2026-11-23 and was the only reason the
Gateway reached it at all.

**A `ResourceQuota` is sized for a rolling update, not for the steady state.**
A Deployment's new pod starts before the old one goes away, so the namespace
briefly holds twice the pods. A quota that fits only one blocks its own
rollout: the new ReplicaSet never creates a pod, the old one keeps its
replica, and the stale pod is what `kubectl get pods` keeps showing. Deleting
that pod changes nothing, because the old ReplicaSet recreates it.

**Every namespace is created with four things, not one.** Pod Security
Standards at `restricted`, a default-deny NetworkPolicy, a `ResourceQuota` and a
`LimitRange`, all from day one, because Cilium makes the policy cheap and
retrofitting any of them onto a running application is what makes people skip
it.

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: <app>
  labels:
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/enforce-version: latest
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: default-deny, namespace: <app>}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-dns, namespace: <app>}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector:
            matchLabels: {kubernetes.io/metadata.name: kube-system}
          podSelector:
            matchLabels: {k8s-app: kube-dns}
      ports:
        - {protocol: UDP, port: 53}
        - {protocol: TCP, port: 53}
```

`allow-dns` is not optional and not a detail: a default-deny Egress policy blocks
port 53 as well, so without it every pod in the namespace resolves nothing and
the failure looks like the application being broken rather than the policy. Add
it in the same commit as the deny, never after.

**Cluster logs reach Loki through the Alloy that already runs on the host.**
seireitei's containers belong to containerd's `k8s.io` namespace, so Alloy's
Docker discovery cannot see them, but their logs are files under
`/var/log/pods/<ns>_<pod>_<uid>/<container>/N.log`. `local.file_match` plus
`discovery.relabel` on `__path__` gives namespace, pod and container; what is
lost is enrichment from pod labels and annotations, which would need the
Kubernetes API. The bind mount is a per-host override on urahara, and the block
matches nothing on a host without that directory.

Alloy keeps its read positions in `--storage.path`, bind-mounted to
`/opt/apps/grafana-alloy`. Without it every recreation re-reads every log from
the beginning and Loki rejects whatever is past its retention window with 400,
dropping the whole batch. ([incident 2026-11-23](../docs/incidents/2026-11-23-alloy-replayed-log-history.md))

**Argo CD's login comes from the host's `.env`, not from Git.** The built-in
`admin` account cannot be renamed, so `scripts/setup/setup-k8s-secrets.sh`
creates a local account named `ADMIN_USER` and sets the same bcrypt password on
both. A local account can log in but has no rights until RBAC grants them, so
the script also writes `policy.csv`. It patches `argocd-cm` and `argocd-rbac-cm`
in place, which a `helm upgrade` of the chart rewrites: rerun the script after
one. Keeping the account name out of the repository is deliberate, since the
repository is public and that name is reused across the homelab.

**cert-manager's DNS-01 self-check must bypass the cluster's own DNS.** The
`thalespm.me` stub zone sends every lookup to Pi-hole, whose split-horizon view
breaks authoritative-nameserver discovery, so a challenge sits in
`Waiting for DNS-01 challenge propagation` while the TXT record is in fact
public and answering from 1.1.1.1, 8.8.8.8 and Pi-hole itself. The fix is on
cert-manager, not on the policy: `--dns01-recursive-nameservers=1.1.1.1:53,8.8.8.8:53`
and `--dns01-recursive-nameservers-only`. The namespace policy must also allow
egress to `world` on port 53, not only 443: the self-check queries the
authoritative servers directly.

**A Gateway's address is pinned in the Gateway, and Cilium honours it.**
`spec.addresses` with `type: IPAddress` gets that address out of the pool, which
is what lets a Pi-hole record point at it. Prove a new certificate path against
`letsencrypt-staging` before `letsencrypt`: a failed production attempt spends
real quota.

**Gateway API CRDs go in before Cilium's `gatewayAPI.enabled`.** The chart only
renders the `GatewayClass` when the CRD already exists at template time, so
enabling the feature first leaves `enable-gateway-api: true` in `cilium-config`,
no `GatewayClass`, no error anywhere, and nothing working. Cilium 1.20.5 expects
Gateway API v1.6.3 (standard channel); a version mismatch fails the operator on
a kube-proxy-free cluster, which this one is. Order: CRDs, then `helm upgrade`,
then restart `cilium-operator` and the `cilium` DaemonSet.

**After the API server restarts, check that cilium-operator still reconciles
Gateway API.** The operator restarts with it, and on 2026-12-04 its CRD check
hit the API server while it was still down, logged `Failed to check GatewayAPI
CRDs due to transient error, will retry`, and never retried. Routes that
already existed kept serving, so nothing looked wrong; a new `HTTPRoute` got
no status at all and its host answered 404. `kubectl -n kube-system logs
deploy/cilium-operator | grep -i "reconcil"` should show Gateway activity after
the restart; if it does not, `kubectl -n kube-system rollout restart
deploy/cilium-operator` fixes it without dropping traffic (the agents carry the
datapath).

**A LoadBalancer address does not answer ICMP.** Cilium answers ARP for it and
forwards only the ports the Service declares, so `ping` to `.241`-`.246` fails
by design. Monitoring a cluster service with an ICMP check creates a permanent
false alert.

**Moving a Docker service to the cluster, in order.** Done three times on
2026-11-23/24 (the site, openspeedtest, it-tools) and the steps are stable.
Publish in the cluster first and leave DNS pointing at Traefik: the hostname is
the same on both paths, so Pi-hole alone decides who serves and the cutover has
no window. Verify with `curl --resolve <host>:443:192.168.15.241` before
touching anything else. Then, in one commit: the Pi-hole record moves to
`.241`, the `cross-host.yml` router and service go, and the line leaves the
host's `include:`. A deploy does not remove the container (no
`--remove-orphans`), so `docker rm -f` it by hand. Homepage keeps its entry but
loses `server:`/`container:`, which read container status from the Docker
socket and would report the service down forever; Homepage mounts from
`/opt/apps`, so that change needs `homelab-cp` before the restart. A public
hostname additionally waits for DockFlare's rule to be expired by hand.
