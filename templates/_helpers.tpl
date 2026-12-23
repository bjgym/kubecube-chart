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
{{- $ak := trim (default "" .Values.agentenv.cubeServiceAccount.accessKey) -}}
{{- $sk := trim (default "" .Values.agentenv.cubeServiceAccount.secretKey) -}}
{{- if and $ak $sk -}}
explicit
{{- else if or $ak $sk -}}
{{- fail "agentenv.cubeServiceAccount.accessKey and secretKey must be set together or both left empty" -}}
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
The dedicated-namespace pool used by local dedicated_ns and AI working
environments. It is an explicit list of namespaces Helm pre-provisions; the
backend receives it as AGENTENV_LOCAL_NAMESPACE_POOL (comma separated) and may
only place dedicated environments there. Shared environments still use
agentenv.local.namespace.
*/}}
{{- define "kubecube.agentenvLocalNamespacePool" -}}
{{- /*
An existing release upgraded with `helm upgrade --reuse-values` carries the values
it was installed with, and a release installed before this key existed has no
agentenv.local.namespacePool at all. Failing on that would refuse the upgrade that
introduces the pool, so an ABSENT key falls back to the chart's own default.

An explicitly supplied but useless value is different: it is an operator choosing
something broken, and it fails here with a message about the pool rather than
rendering nothing or dying later with an unrelated error. That covers the empty
string (which splitList turns into one empty element), an empty list, an empty
entry inside a list, and the malformed names the range below rejects.
*/}}
{{- $present := hasKey .Values.agentenv.local "namespacePool" -}}
{{- $raw := .Values.agentenv.local.namespacePool -}}
{{- if kindIs "string" $raw -}}
{{- $raw = splitList "," $raw -}}
{{- end -}}
{{- $raw = default (list) $raw -}}
{{- $usable := list -}}
{{- range $item := $raw -}}
{{- if trim (toString $item) -}}
{{- $usable = append $usable (trim (toString $item)) -}}
{{- end -}}
{{- end -}}
{{- if not $usable -}}
{{- if $present -}}
{{- fail "agentenv.local.namespacePool must name at least one dedicated workspace namespace (it was set but names none)" -}}
{{- end -}}
{{- $usable = list "agentenv-isolated-0" "agentenv-isolated-1" -}}
{{- else if lt (len $usable) (len $raw) -}}
{{- fail (printf "agentenv.local.namespacePool contains an empty entry: %v" $raw) -}}
{{- end -}}
{{- $source := include "kubecube.agentenvLocalNamespace" . -}}
{{- $seen := dict -}}
{{- $out := list -}}
{{- range $usable -}}
{{- $name := . -}}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$" $name) -}}
{{- fail (printf "agentenv.local.namespacePool contains invalid namespace name %q" $name) -}}
{{- end -}}
{{- if eq $name $source -}}
{{- fail (printf "agentenv.local.namespacePool must not include the source workspace %q" $source) -}}
{{- end -}}
{{- if hasKey $seen $name -}}
{{- fail (printf "agentenv.local.namespacePool contains duplicate namespace %q" $name) -}}
{{- end -}}
{{- $_ := set $seen $name true -}}
{{- $out = append $out $name -}}
{{- end -}}
{{- join "," $out -}}
{{- end -}}

{{/*
The namespaced Role rules the local orchestrator ServiceAccount gets in the
source workspace and in every pre-provisioned dedicated namespace. These are
the exact resources local_service.go allows; the create verb is required
because Kubernetes authorizes a server-side-apply PATCH that creates an absent
object as both create and patch. Keep this list identical in every pool
namespace.
*/}}
{{- define "kubecube.agentenvLocalRoleRules" -}}
- apiGroups: [""]
  resources: [services, configmaps, secrets, persistentvolumeclaims]
  verbs: [get, create, patch, delete]
- apiGroups: [""]
  resources: [pods]
  verbs: [get, list]
- apiGroups: [""]
  resources: [pods/proxy]
  verbs: [get, create, update]
- apiGroups: [apps]
  resources: [deployments, statefulsets, daemonsets]
  verbs: [get, create, patch, delete]
- apiGroups: [batch]
  resources: [jobs]
  verbs: [get, create, patch, delete]
- apiGroups: [networking.k8s.io]
  resources: [networkpolicies, ingresses]
  verbs: [get, create, patch, delete]
- apiGroups: [app.kubecube.io]
  resources: [agentenvironments]
  verbs: [get, create, patch, delete]
{{- end -}}

{{/*
Pool namespaces additionally allow listing the whitelisted environment
resources plus deleting leftover runtime Pods. The backend uses that to verify
a pool namespace is completely empty before it can be reused, so a previous
tenant/environment can never leak resources into the next one. This list is
deliberately separate from the shared-workspace rules above: the shared
agentenv-workloads Role is not expanded. Cleanup must ignore Kubernetes-managed
defaults such as the kube-root-ca.crt ConfigMap and the default ServiceAccount;
only environment-owned resources may be removed.
*/}}
{{/*
Guardrail defaults for a pool namespace. They live here as well as in values.yaml
because `helm upgrade --reuse-values` replays the values a release was installed
with: a release installed before the pool existed has no
agentenv.local.pool subtree, and the chart defaults never reach it. The numbers
match render.RenderDedicatedScope and cover a 2 CPU / 4 Gi environment including
its init containers.
*/}}
{{- define "kubecube.agentenvLocalPoolQuotaDefault" -}}
pods: "20"
requests.cpu: "4"
requests.memory: "8Gi"
limits.cpu: "8"
limits.memory: "16Gi"
persistentvolumeclaims: "4"
services.loadbalancers: "0"
{{- end -}}

{{- define "kubecube.agentenvLocalPoolLimitRangeDefault" -}}
default:
  cpu: "500m"
  memory: "1Gi"
defaultRequest:
  cpu: "100m"
  memory: "256Mi"
max:
  cpu: "4"
  memory: "8Gi"
{{- end -}}

{{- define "kubecube.agentenvLocalPoolRoleRules" -}}
# The verbs are exactly what platform/local_service.go's pool branch authorizes:
# it admits GET/PATCH/DELETE on localPoolListable, plus pods/proxy. `create` is
# added because Kubernetes authorizes a server-side-apply PATCH that creates an
# absent object as both create and patch. `list` is added because the reuse proof
# lists every kind before and after cleanup; without it a namespace could never
# be verified empty and released.
- apiGroups: [""]
  resources: [services, configmaps, secrets, persistentvolumeclaims]
  verbs: [get, list, create, patch, delete]
# Read-only. local_service.go never issues a Pod DELETE: its pool branch would
# admit one, but the cleanup path only deletes objects whose name matches the
# environment prefix regexp, and a pooled environment's objects keep their
# canonical names (runtime, agentenv-env, ...). A rule nothing can reach is a
# standing permission to delete arbitrary Pods in a tenant namespace, so it is
# not granted.
- apiGroups: [""]
  resources: [pods]
  verbs: [get, list]
- apiGroups: [""]
  resources: [pods/proxy]
  verbs: [get, create, update]
- apiGroups: [apps]
  resources: [deployments, statefulsets, daemonsets]
  verbs: [get, list, create, patch, delete]
- apiGroups: [batch]
  resources: [jobs]
  verbs: [get, list, create, patch, delete]
- apiGroups: [networking.k8s.io]
  resources: [networkpolicies, ingresses]
  verbs: [get, list, create, patch, delete]
- apiGroups: [app.kubecube.io]
  resources: [agentenvironments]
  verbs: [get, list, create, patch, delete]
{{- end -}}
