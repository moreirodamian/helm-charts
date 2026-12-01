{{- define "envoy-gateway.labels" -}}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: envoy-gateway
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{/* Argo CD sync options for custom resources whose CRDs are applied in the same sync. */}}
{{- define "envoy-gateway.crAnnotations" -}}
argocd.argoproj.io/sync-wave: {{ . | default "5" | quote }}
argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true
{{- end -}}
