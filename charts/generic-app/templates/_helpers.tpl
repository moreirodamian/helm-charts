{{- define "name" -}}
{{- $name := .Values.name | required "A service name is required. (.Values.name)" -}}
{{- printf "%s" $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "instance" -}}
{{- $env := .Values.deployEnv | required "A deployEnv is required. (.Values.deployEnv)" -}}
{{- $region := .Values.region | required "A region is required. (.Values.region)" -}}
{{- printf "%s-%s" $env $region | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "common-labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/name: {{ include "name" . }}
app.kubernetes.io/instance: {{ include "instance" . }}
{{- end -}}

{{- define "selector-labels" -}}
app.kubernetes.io/name: {{ include "name" . }}
app.kubernetes.io/instance: {{ include "instance" . }}
{{- end -}}

{{- define "migrations-labels" -}}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/name: {{ include "name" . }}
app.kubernetes.io/instance: {{ include "instance" . }}
{{- end -}}

{{- define "app.image" -}}
{{- $imageRegistry := .Values.app.image.registry | required "Image registry is required. (.Values.app.image.registry)" -}}
{{- $imageName := .Values.app.image.name | default .Values.name | default "dummy" -}}
{{- $imageTag := .Values.app.image.tag | toString | default "latest" -}}
{{- $imageTemp := printf "%s/%s:%s" $imageRegistry $imageName $imageTag -}}
{{- if hasPrefix "sha:" $imageTag }}
  {{- $imageTemp = printf "%s/%s@%s" $imageRegistry $imageName $imageTag -}}
{{- end }}
{{- $image := $imageTemp | replace "registry.hub.docker.com/" "" -}}
{{- printf "%s" $image -}}
{{- end -}}

{{- define "cron.image" -}}
{{- if and .Values.cron.image .Values.cron.image.registry .Values.cron.image.name }}
  {{- $imageRegistry := .Values.cron.image.registry -}}
  {{- $imageName := .Values.cron.image.name -}}
  {{- $imageTag := .Values.cron.image.tag | toString | default "latest" -}}
  {{- $imageTemp := printf "%s/%s:%s" $imageRegistry $imageName $imageTag -}}
  {{- if hasPrefix "sha:" $imageTag }}
    {{- $imageTemp = printf "%s/%s@%s" $imageRegistry $imageName $imageTag -}}
  {{- end }}
  {{- $image := $imageTemp | replace "registry.hub.docker.com/" "" -}}
  {{- printf "%s" $image -}}
{{- else }}
  {{- include "app.image" . -}}
{{- end }}
{{- end -}}

{{- define "migrations.image" -}}
{{- if and .Values.migrations.image .Values.migrations.image.registry .Values.migrations.image.name }}
  {{- $imageRegistry := .Values.migrations.image.registry -}}
  {{- $imageName := .Values.migrations.image.name -}}
  {{- $imageTag := .Values.migrations.image.tag | toString | default "latest" -}}
  {{- $imageTemp := printf "%s/%s:%s" $imageRegistry $imageName $imageTag -}}
  {{- if hasPrefix "sha:" $imageTag }}
    {{- $imageTemp = printf "%s/%s@%s" $imageRegistry $imageName $imageTag -}}
  {{- end }}
  {{- $image := $imageTemp | replace "registry.hub.docker.com/" "" -}}
  {{- printf "%s" $image -}}
{{- else }}
  {{- include "app.image" . -}}
{{- end }}
{{- end -}}

{{/*
Worker image: uses worker-specific image if provided, otherwise falls back to app.image.
Expects a dict with keys: worker (the worker item), root (the root context $).
*/}}
{{- define "worker.image" -}}
{{- $worker := .worker -}}
{{- $root := .root -}}
{{- if and $worker.image $worker.image.registry $worker.image.name }}
  {{- $imageRegistry := $worker.image.registry -}}
  {{- $imageName := $worker.image.name -}}
  {{- $imageTag := $worker.image.tag | toString | default "latest" -}}
  {{- $imageTemp := printf "%s/%s:%s" $imageRegistry $imageName $imageTag -}}
  {{- if hasPrefix "sha:" $imageTag }}
    {{- $imageTemp = printf "%s/%s@%s" $imageRegistry $imageName $imageTag -}}
  {{- end }}
  {{- $image := $imageTemp | replace "registry.hub.docker.com/" "" -}}
  {{- printf "%s" $image -}}
{{- else }}
  {{- include "app.image" $root -}}
{{- end }}
{{- end -}}

{{/*
Worker selector labels: name + instance + component.
Expects a dict with keys: root (the root context $), workerName (string).
*/}}
{{/*
App pod labels: common-labels + component=app.
Used for API/app pod templates to distinguish from worker pods.
*/}}
{{- define "app-pod-labels" -}}
{{ include "common-labels" . }}
app.kubernetes.io/component: app
{{- end -}}

{{/*
Service selector labels: selector-labels + component=app.
Ensures the Service only routes traffic to app pods, not workers.
*/}}
{{- define "service-selector-labels" -}}
{{ include "selector-labels" . }}
app.kubernetes.io/component: app
{{- end -}}

{{- define "worker-selector-labels" -}}
app.kubernetes.io/name: {{ include "name" .root }}
app.kubernetes.io/instance: {{ include "instance" .root }}
app.kubernetes.io/component: {{ .workerName }}
{{- end -}}

{{/*
Worker metadata labels: chart + managed-by + name + instance + component.
Expects a dict with keys: root (the root context $), workerName (string).
*/}}
{{- define "worker-labels" -}}
helm.sh/chart: {{ .root.Chart.Name }}-{{ .root.Chart.Version | replace "+" "_" }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
app.kubernetes.io/name: {{ include "name" .root }}
app.kubernetes.io/instance: {{ include "instance" .root }}
app.kubernetes.io/component: {{ .workerName }}
{{- end -}}

{{/*
ListenerSet with one HTTPS listener per host, attached to a Gateway that allows
ListenerSets (Gateway spec.allowedListeners). Lets each app bring its own
hostname and certificate, the way an Ingress did.
Expects a dict: root, name, hosts (list of hostnames), config (listenerSet
values: gateway, port, tlsSecretName, clusterIssuer, annotations),
defaultSecret.
*/}}
{{- define "generic-app.listenerSet" -}}
{{- $root := .root -}}
{{- $cfg := .config -}}
{{- $gw := $cfg.gateway | default dict -}}
---
apiVersion: gateway.networking.k8s.io/v1
kind: ListenerSet
metadata:
  name: {{ .name }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "common-labels" $root | nindent 4 }}
  {{- if or $cfg.clusterIssuer $cfg.annotations }}
  annotations:
    {{- with $cfg.clusterIssuer }}
    cert-manager.io/cluster-issuer: {{ . | quote }}
    {{- end }}
    {{- range $k, $v := $cfg.annotations }}
    {{ $k }}: {{ $v | quote }}
    {{- end }}
  {{- end }}
spec:
  parentRef:
    name: {{ $gw.name | default "shared" }}
    namespace: {{ $gw.namespace | default "envoy-gateway-system" }}
  listeners:
    {{- range $i, $host := .hosts }}
    - name: https-{{ $i }}
      hostname: {{ $host | quote }}
      port: {{ $cfg.port | default 443 }}
      protocol: HTTPS
      tls:
        mode: Terminate
        certificateRefs:
          - name: {{ $cfg.tlsSecretName | default $.defaultSecret }}
      allowedRoutes:
        namespaces:
          from: Same
    {{- end }}
{{- end -}}
