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

{{/* Older releases can omit cloudIDE entirely under --reuse-values. */}}
{{- define "kubecube.agentenvCloudIDEEnabled" -}}
{{- $ide := default dict .Values.agentenv.cloudIDE -}}
{{- $vscode := default dict (default dict $ide.providers).vscode -}}
{{- and (eq (include "kubecube.valueEnabled" $ide.enabled) "true") (eq (include "kubecube.valueEnabled" (dig "enabled" true $vscode)) "true") -}}
{{- end -}}

{{/* The same bare DNS suffix is used by the ticket issuer and nginx. */}}
{{- define "kubecube.agentenvIDEDomain" -}}
{{- if and (eq (include "kubecube.agentenvEnabled" .) "true") (eq (include "kubecube.agentenvCloudIDEEnabled" .) "true") -}}
{{- $access := default dict .Values.agentenv.cloudIDE.access -}}
{{- $domain := default "" $access.domain | trim | lower | trimSuffix "." -}}
{{- if $domain -}}
{{- $label := "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?" -}}
{{- if or (gt (len $domain) 253) (not (regexMatch (printf "^%s([.]%s)+$" $label $label) $domain)) -}}
{{- fail "agentenv.cloudIDE.access.domain must be a bare DNS suffix, e.g. ide.example.com" -}}
{{- end -}}
{{- $domain -}}
{{- end -}}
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

{{/*
The managed-identity local AI-pool opt-in. It is additive: the credential mode
remains managed, so the AK/SK identity and sharedNamespaces grants stay in
place. It activates only for the managed identity, when local.enabled and the
opt-in flag are true, and when namespacePool contains at least one name. An
empty pool leaves it off instead of invoking the strict local-pool validation.
*/}}
{{- define "kubecube.agentenvAIPoolWithManagedIdentity" -}}
{{- $pool := .Values.agentenv.local.namespacePool | default (list) -}}
{{- if kindIs "string" $pool -}}
{{- $pool = splitList "," $pool -}}
{{- end -}}
{{- $nonEmpty := false -}}
{{- range $name := $pool -}}
{{- if ne (trim (toString $name)) "" -}}
{{- $nonEmpty = true -}}
{{- end -}}
{{- end -}}
{{- if and (eq (include "kubecube.agentenvEnabled" .) "true") (eq (include "kubecube.agentenvCredentialMode" .) "managed") (eq (include "kubecube.valueEnabled" .Values.agentenv.local.enabled) "true") (eq (include "kubecube.valueEnabled" .Values.agentenv.local.aiPoolWithManagedIdentity) "true") $nonEmpty -}}
true
{{- end -}}
{{- end -}}

{{/*
Whether the restricted local orchestrator identity, workspace, namespace pool
and their NetworkPolicies are rendered. This is ordinary local mode or the
managed-identity AI-pool opt-in above; the credential mode still governs
whether the managed AK/SK references remain in the Deployment.
*/}}
{{- define "kubecube.agentenvLocalOrchestrator" -}}
{{- if or (eq (include "kubecube.agentenvCredentialMode" .) "local") (eq (include "kubecube.agentenvAIPoolWithManagedIdentity" .) "true") -}}
true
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

{{/*
The control-plane source ranges the kube-apiserver's Pod Proxy connects from, as a
comma-separated list of CIDRs passed to the backend as
AGENTENV_POOL_PROXY_SOURCE_CIDRS.

A pooled environment's per-environment NetworkPolicy admits envd/noVNC to these
addresses only. The apiserver runs with hostNetwork, so no namespaceSelector and no
podSelector can name it: the peer has to be an address range.

The range is NOT the node's InternalIP in every cluster. Measured on a Calico IPIP
pivot: the apiserver is hostNetwork on 172.20.0.37, yet every request it makes to a
Pod on another node leaves through the `tunl0` tunnel with source 10.244.47.0/32, so
a policy naming 172.20.0.37/32 blocks the Pod Proxy entirely. A chart cannot run
`ip route get`, so guessing here would produce a policy that silently breaks seed in
exactly the clusters where it matters.

Resolution order:
  1. agentenv.local.pool.proxySourceCIDRs, when the operator set it. The one-click
     installer fills this in from the cluster it just built (see
     detect_control_plane_cidrs, which prefers the IPIP tunnel address), so an
     ordinary install never needs a human to copy an address.
  2. empty. A pooled environment then gets no Pod Proxy ingress at all and its envd
     port stays closed, which is the safe default: an unreachable seed is a visible
     failure, an address guessed from the wrong interface is a broken cluster, and a
     port-only rule is a silent hole in the tenant boundary.
Nothing here hardcodes a cluster's network.
*/}}
{{- define "kubecube.agentenvPoolProxySourceCIDRs" -}}
{{- $raw := dig "pool" "proxySourceCIDRs" (list) (dig "local" dict (.Values.agentenv | default dict)) -}}
{{- if kindIs "string" $raw -}}
{{- $raw = splitList "," $raw -}}
{{- end -}}
{{- $out := list -}}
{{- range $item := $raw -}}
{{- $cidr := trim (toString $item) -}}
{{- if $cidr -}}
{{- $out = append $out $cidr -}}
{{- end -}}
{{- end -}}
{{- join "," $out -}}
{{- end -}}

{{/*
The dedicated-namespace pool used by local dedicated_ns and AI working
environments. It is an explicit list of namespaces Helm pre-provisions; the
backend receives it as AGENTENV_LOCAL_NAMESPACE_POOL (comma separated) and may
only place dedicated environments there. Shared environments still use
agentenv.local.namespace.
*/}}
{{- define "kubecube.agentenvLocalNamespacePool" -}}
{{- $raw := .Values.agentenv.local.namespacePool -}}
{{- if kindIs "string" $raw -}}
{{- $raw = splitList "," $raw -}}
{{- end -}}
{{- if not $raw -}}
{{- fail "agentenv.local.namespacePool must name at least one dedicated workspace namespace when local mode is enabled" -}}
{{- end -}}
{{- $source := include "kubecube.agentenvLocalNamespace" . -}}
{{- $seen := dict -}}
{{- $out := list -}}
{{- range $raw -}}
{{- $name := trim (toString .) -}}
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
Additional caller-authorized workspaces for the managed AI pool. These are
source namespaces only and never change ServiceAccount grants or placement.
*/}}
{{- define "kubecube.agentenvAISourceNamespaces" -}}
{{- $raw := dig "aiSourceNamespaces" (list) .Values.agentenv.local -}}
{{- if not (kindIs "slice" $raw) -}}
{{- fail "agentenv.local.aiSourceNamespaces must be a list of namespace names" -}}
{{- end -}}
{{- $source := include "kubecube.agentenvLocalNamespace" . -}}
{{- $release := include "kubecube.namespace" . -}}
{{- $pool := splitList "," (include "kubecube.agentenvLocalNamespacePool" .) -}}
{{- $seen := dict -}}
{{- range $name := $raw -}}
{{- if or (not (kindIs "string" $name)) (not (regexMatch "^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$" $name)) -}}
{{- fail (printf "agentenv.local.aiSourceNamespaces contains an invalid namespace %v" $name) -}}
{{- end -}}
{{- if or (eq $name $source) (eq $name $release) (hasPrefix "kube-" $name) (has $name $pool) (hasKey $seen $name) -}}
{{- fail (printf "agentenv.local.aiSourceNamespaces contains a reserved or duplicate namespace %q" $name) -}}
{{- end -}}
{{- $_ := set $seen $name true -}}
{{- end -}}
{{- join "," $raw -}}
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

{{/* A local AI runtime, also under the managed-identity AI-pool opt-in, can use the authenticated resource MCP endpoint without a public URL. */}}
{{- define "kubecube.agentenvPoolMCP" -}}
{{- if and (eq (include "kubecube.agentenvEnabled" .) "true") (eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.mcp) "true") (eq (include "kubecube.agentenvLocalOrchestrator" .) "true") (eq (include "kubecube.valueEnabled" .Values.agentenv.local.pool.networkPolicy.enabled) "true") (not .Values.agentenv.mcpURL) (not .Values.agentenv.publicBaseURL) (not .Values.kubecube.authConfig.global.host) -}}
true
{{- end -}}
{{- end -}}
