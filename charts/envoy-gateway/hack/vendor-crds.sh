#!/usr/bin/env bash
# Regenerates files/crds/ from the upstream gateway-crds-helm chart.
# Usage: hack/vendor-crds.sh <envoy-gateway-version>   (e.g. 1.10.0)
# The ValidatingAdmissionPolicy "safe-upgrades" shipped with Gateway API is
# intentionally dropped: on DOKS the Gateway API CRDs are reconciled by the
# managed Cilium, and we do not want an admission policy in that path.
#
# Annotations are added here with yq (which preserves integer types) instead of
# in the Helm template: round-tripping CRDs through fromYaml/toYaml turns large
# integers into floats (4294967295 -> 4.294967295e+09).
#   - argocd sync-wave -10 / ServerSideApply / Prune=false: applied first,
#     server-side (they exceed the last-applied annotation limit), never pruned
#     nor deleted with the Application.
#   - helm.sh/resource-policy keep: deleting a CRD deletes every object using it.
#   - doks.digitalocean.com/install-policy external (Gateway API only): DOKS
#     installs and reconciles Gateway API CRDs (Cilium, bundle v1.2.1); this
#     tells it to keep our newer bundle. Harmless on non-DOKS clusters.
set -euo pipefail
version="${1:?usage: $0 <envoy-gateway-version>}"
here="$(cd "$(dirname "$0")/.." && pwd)"
annotate='.metadata.annotations["argocd.argoproj.io/sync-wave"] = "-10"
  | .metadata.annotations["argocd.argoproj.io/sync-options"] = "ServerSideApply=true,Prune=false,Delete=false"
  | .metadata.annotations["helm.sh/resource-policy"] = "keep"'
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
helm pull oci://docker.io/envoyproxy/gateway-crds-helm --version "$version" --untar -d "$tmp" >/dev/null
helm template crds "$tmp/gateway-crds-helm" \
  --set crds.gatewayAPI.enabled=true --set crds.gatewayAPI.channel=experimental \
  | yq 'select(.kind == "CustomResourceDefinition")
      | .metadata.annotations["doks.digitalocean.com/install-policy"] = "external"
      | '"$annotate" > "$here/files/crds/gateway-api.yaml"
helm template crds "$tmp/gateway-crds-helm" --set crds.envoyGateway.enabled=true \
  | yq 'select(.kind == "CustomResourceDefinition") | '"$annotate" > "$here/files/crds/envoy-gateway.yaml"
echo "Vendored: $(grep -c '^kind: CustomResourceDefinition' "$here/files/crds/gateway-api.yaml") Gateway API CRDs, $(grep -c '^kind: CustomResourceDefinition' "$here/files/crds/envoy-gateway.yaml") Envoy Gateway CRDs"
