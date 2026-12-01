# envoy-gateway

[Envoy Gateway](https://gateway.envoyproxy.io/) (Gateway API) packaged as the replacement for ingress-nginx
(retired upstream in March 2026, unpatched for CVE-2026-123007 "nginx2root").

What it deploys:

- **CRDs** (vendored in `files/crds/`, regenerate with `hack/vendor-crds.sh <eg-version>`):
  Gateway API **v1.6.1 experimental** (TCPRoute/UDPRoute/TLSRoute v1, ListenerSet, BackendTLSPolicy) and Envoy Gateway's own CRDs.
  Rendered as templates with `ServerSideApply=true,Prune=false,Delete=false`, sync-wave `-10` and `helm.sh/resource-policy: keep`.
- **Controller**: upstream `oci://docker.io/envoyproxy/gateway-helm` as a dependency (`gateway-helm.crds.enabled=false`).
- **GatewayClass** `envoy`, and per entry in `gateways`: an `EnvoyProxy` (Envoy Deployment + DigitalOcean LoadBalancer Service),
  the `Gateway`, and optional gateway-wide `ClientTrafficPolicy` / `BackendTrafficPolicy` / HTTP→HTTPS redirect.
- **cert-manager `Certificate`s** in the release namespace (`certificates`), referenced by the listeners.
- **`extraObjects`**: TCPRoute/UDPRoute, ReferenceGrants, anything else.

## DigitalOcean Kubernetes (DOKS)

DOKS installs and reconciles the Gateway API CRDs through its managed Cilium (bundle **v1.2.1**, no TCPRoute/UDPRoute).
DigitalOcean's docs warn that replacing them can crash-loop the Cilium operator **if `TLSRoute v1alpha2` disappears**
(new nodes then get no pod CIDR). The vendored v1.6.1 experimental bundle still serves `TLSRoute v1alpha2`, and every Gateway API CRD
carries `doks.digitalocean.com/install-policy: external` so DOKS keeps it instead of reverting to its own bundle.
After installing on a DOKS cluster, check the `cilium-operator` pods and scale the node pool once to confirm new nodes get a pod CIDR.

## Load balancers

Each Gateway is its own DO load balancer (`gateways.<name>.loadBalancer`). `loadBalancer.id` makes the Envoy Service **adopt an
existing DO LB** (keeps its public IP — use it for clients/devices that have the IP hard-coded). Listener ports are exposed on the
LB as-is, TCP and UDP can be mixed.

## Apps

`generic-app` ≥ 2.6.0 renders HTTPRoutes from its existing `ingress.hosts` with:

```yaml
httpRoute:
  enabled: true
  parentRefs:
    - name: <gateway>
      namespace: envoy-gateway-system
```

The Ingress and the HTTPRoute can coexist, so traffic moves from ingress-nginx to Envoy with a DNS change.
