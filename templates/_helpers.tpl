{{/*
Expand the name of the chart.
*/}}
{{- define "kubecube.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "kubecube.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "kubecube.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "kubecube.labels" -}}
helm.sh/chart: {{ include "kubecube.chart" . }}
{{ include "kubecube.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "kubecube.selectorLabels" -}}
app.kubernetes.io/name: {{ include "kubecube.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "kubecube.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "kubecube.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Allow the release namespace to be overridden for multi-namespace deployments in combined charts.
The value is declared under `global`; a root-level `namespaceOverride` is still honoured so
overrides written against the older path keep working.
*/}}
{{- define "kubecube.namespace" -}}
  {{- if .Values.global.namespaceOverride -}}
    {{- .Values.global.namespaceOverride -}}
  {{- else if .Values.namespaceOverride -}}
    {{- .Values.namespaceOverride -}}
  {{- else -}}
    {{- .Release.Namespace -}}
  {{- end -}}
{{- end -}}

{{/*
Accepts both the chart's string feature values and Helm --set boolean values.
*/}}
{{- define "kubecube.valueEnabled" -}}
{{- if or (eq (toString .) "true") (eq (toString .) "enabled") -}}true{{- else -}}false{{- end -}}
{{- end -}}

{{- define "kubecube.webhook.caBundle" -}}
{{- if eq .Values.global.certs.mode "auto" }}
caBundle: {{ print "{{ ca_crt }}" }}
{{- end }}
{{- if eq .Values.global.certs.mode "custom" }}
caBundle: {{ required "global.certs.custom.caCrt must be set when global.certs.mode is custom" .Values.global.certs.custom.caCrt | b64enc }}
{{- end }}
{{- end -}}

{{/*
The cube endpoint netmgmt talks to. An empty netmgmt.cubeURL means the cube
Service of the release namespace on its secure port; the process always speaks
verified HTTPS to cube and has no plaintext fallback.
*/}}
{{- define "kubecube.netmgmtCubeURL" -}}
{{- default (printf "https://kubecube.%s.svc.cluster.local:%v" (include "kubecube.namespace" .) .Values.kubecube.args.securePort) .Values.netmgmt.cubeURL -}}
{{- end -}}

{{/*
The TLS server name netmgmt verifies cube's certificate with. It defaults to the
host of the rendered cube URL because a port is never part of a certificate
name, and cube's auto-generated certificate is issued for
*.<namespace>.svc.cluster.local.
*/}}
{{- define "kubecube.netmgmtCubeTLSServerName" -}}
{{- if .Values.netmgmt.cubeTLSServerName -}}
{{- .Values.netmgmt.cubeTLSServerName -}}
{{- else -}}
{{- $url := include "kubecube.netmgmtCubeURL" . | trim -}}
{{- $host := regexReplaceAll "^[a-zA-Z][a-zA-Z0-9+.-]*://" $url "" -}}
{{- regexReplaceAll "[:/].*$" $host "" -}}
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvCubeURL" -}}
{{- default (printf "https://kubecube.%s.svc.cluster.local:%v" (include "kubecube.namespace" .) .Values.kubecube.args.securePort) .Values.agentenv.cubeURL -}}
{{- end -}}

{{- define "kubecube.agentenvCubeTLSServerName" -}}
{{- if .Values.agentenv.cubeTLSServerName -}}
{{- .Values.agentenv.cubeTLSServerName -}}
{{- else -}}
{{- $url := include "kubecube.agentenvCubeURL" . | trim -}}
{{- $host := regexReplaceAll "^[a-zA-Z][a-zA-Z0-9+.-]*://" $url "" -}}
{{- regexReplaceAll "[:/].*$" $host "" -}}
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvAuditURL" -}}
{{- if .Values.agentenv.auditURL -}}
{{- .Values.agentenv.auditURL -}}
{{- else if eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.audit) "true" -}}
{{- printf "http://audit.%s.svc.cluster.local:8888" (include "kubecube.namespace" .) -}}
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvSecretName" -}}
{{- if .Values.agentenv.db.existingSecret -}}
{{- .Values.agentenv.db.existingSecret -}}
{{- else -}}
agentenv-secrets
{{- end -}}
{{- end -}}
