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

{{/*
Rewrite an image reference to use global.imageRegistryOverride. Bare image names
gain the library namespace; full references keep their repository path.
*/}}
{{- define "kubecube.rewriteImage" -}}
{{- $img := .image -}}
{{- $override := trimSuffix "/" (default "" .root.Values.global.imageRegistryOverride) -}}
{{- if not $override -}}
{{- $img -}}
{{- else if hasPrefix (printf "%s/" $override) $img -}}
{{- $img -}}
{{- else -}}
{{- $parts := splitList "/" $img -}}
{{- if eq (len $parts) 1 -}}
{{- printf "%s/library/%s" $override $img -}}
{{- else -}}
{{- $first := first $parts -}}
{{- if or (contains "." $first) (contains ":" $first) (eq $first "localhost") -}}
{{- printf "%s/%s" $override (join "/" (rest $parts)) -}}
{{- else -}}
{{- printf "%s/%s" $override $img -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Resolve a platform image from global.hub/global.images, an optional full reference
override, and global.imageRegistryOverride.
*/}}
{{- define "kubecube.hubImage" -}}
{{- $raw := default "" .override -}}
{{- if not $raw -}}
{{- if contains "/" .name -}}
{{- $raw = .name -}}
{{- else -}}
{{- $raw = printf "%s/%s/%s" .root.Values.global.hub.registry .root.Values.global.hub.project .name -}}
{{- end -}}
{{- end -}}
{{- include "kubecube.rewriteImage" (dict "image" $raw "root" .root) -}}
{{- end -}}

{{/*
Return the registry host used to pull all images.
*/}}
{{- define "kubecube.effectiveRegistryHost" -}}
{{- $override := trimSuffix "/" (default "" .Values.global.imageRegistryOverride) -}}
{{- if $override -}}
{{- first (splitList "/" $override) -}}
{{- else -}}
{{- .Values.global.hub.registry -}}
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvPreviewDNSIP" -}}
{{- default .Values.global.nodeIP .Values.agentenv.preview.dns.dnsIP -}}
{{- end -}}

{{- define "kubecube.agentenvPreviewIngressIP" -}}
{{- default .Values.global.nodeIP .Values.agentenv.preview.dns.ingressIP -}}
{{- end -}}

{{- define "kubecube.jwtSecretName" -}}
{{- default "kubecube-jwt-secret" .Values.global.existingJwtSecret -}}
{{- end -}}

{{- define "kubecube.kubeconfigsSecretName" -}}
{{- default "kubeconfigs" .Values.global.existingKubeconfigsSecret -}}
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
verified HTTPS to cube and has no plaintext fallback. The default ends in a
dot so a resolver search suffix cannot rewrite the cluster FQDN.
*/}}
{{- define "kubecube.netmgmtCubeURL" -}}
{{- default (printf "https://kubecube.%s.svc.cluster.local.:%v" (include "kubecube.namespace" .) .Values.kubecube.args.securePort) .Values.netmgmt.cubeURL -}}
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
{{- $host = regexReplaceAll "[:/].*$" $host "" -}}
{{- trimSuffix "." $host -}}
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

{{/*
AgentEnv is a pivot-side optional component, rendered only when both its own
switch and kubecube are enabled.
*/}}
{{- define "kubecube.agentenvEnabled" -}}
{{- if and (eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.agentenv) "true") (eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.kubecube) "true") -}}
true
{{- else -}}
false
{{- end -}}
{{- end -}}

{{/*
AgentEnv's service credential mode:
  explicit - the operator supplied cubeServiceAccount.accessKey and secretKey
  local    - no explicit AK/SK, so the dedicated ServiceAccount token is used
  none     - local orchestration was explicitly turned off and no AK/SK is set

A half-set AK/SK pair is refused instead of silently falling back: one empty
key is a configuration mistake, not a choice of mode.
*/}}
{{- define "kubecube.agentenvCredentialMode" -}}
{{- $account := .Values.agentenv.cubeServiceAccount | default dict -}}
{{- $ak := trim (default "" $account.accessKey) -}}
{{- $sk := trim (default "" $account.secretKey) -}}
{{- if ne (empty $ak) (empty $sk) -}}
{{- fail "agentenv.cubeServiceAccount.accessKey and secretKey must be set together or both left empty" -}}
{{- else if trim (default "" $account.existingSecret) -}}
explicit
{{- else if $ak -}}
explicit
{{- else if eq (include "kubecube.valueEnabled" $account.create) "true" -}}
managed
{{- else if eq (include "kubecube.valueEnabled" .Values.agentenv.local.enabled) "true" -}}
local
{{- else -}}
none
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvLocalNamespace" -}}
{{- default "agentenv-workloads" .Values.agentenv.local.namespace -}}
{{- end -}}

{{- define "kubecube.agentenvLocalServiceAccountName" -}}
{{- default "agentenv-orchestrator" .Values.agentenv.local.serviceAccountName -}}
{{- end -}}

{{- define "kubecube.agentenvLocalCluster" -}}
{{- default (default (default "pivot-cluster" .Values.warden.containers.warden.args.cluster) .Values.agentenv.pivotCluster) .Values.agentenv.local.cluster -}}
{{- end -}}

{{- define "kubecube.agentenvLocalWorkspaceOwnership" -}}
{{- $tenant := trim (default "" .Values.agentenv.local.workspace.tenant) -}}
{{- $project := trim (default "" .Values.agentenv.local.workspace.project) -}}
{{- if or $tenant $project -}}
{{- if or (not $tenant) (not $project) -}}
{{- fail "agentenv.local.workspace.tenant and project must be set together or both left empty" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Whether the embedded agentenv tool source should be rendered. The component
needs both platform switches, and the feature has its own disable switch.
*/}}
{{- define "kubecube.agentenvToolSourceEnabled" -}}
{{- if and (eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.agentenv) "true") (eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.kubecube) "true") (eq (include "kubecube.valueEnabled" .Values.agentenv.toolSource.enabled) "true") -}}
true
{{- end -}}
{{- end -}}

The in-cluster endpoint cube calls to execute environment tools. Its path is
the internal surface agentenv mounts at /mcp/internal/environment; cube reads
this URL through AGENTENV_MCP_INTERNAL_URL in
pkg/apiserver/cubeapi/agent/environment.go. It is internal only and is not the
public /mcp or /mcp/platform surface.
*/}}
{{- define "kubecube.agentenvInternalMCPURL" -}}
{{- if .Values.agentenv.internalMCPURL -}}
{{- .Values.agentenv.internalMCPURL -}}
{{- else -}}
{{- printf "http://agentenv.%s.svc.cluster.local:8080/mcp/internal/environment" (include "kubecube.namespace" .) -}}
{{- end -}}
{{- end -}}

{{/*
The Secret name shared by cube and agentenv for signing and verifying the
bounded internal environment grant. Only those two Deployments read it.
*/}}
{{- define "kubecube.mcpEnvironmentSecretName" -}}
{{- default "kubecube-mcp-environment" .Values.agentenv.mcpEnvironmentSecret.secretName -}}
{{- end -}}
