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
The control-plane source ranges the kube-apiserver's Pod Proxy connects from, as a
comma-separated list of CIDRs passed to the backend as
AGENTENV_POOL_PROXY_SOURCE_CIDRS.

A pooled environment's per-environment NetworkPolicy admits envd/noVNC to these
addresses only. The apiserver runs with hostNetwork, so no namespaceSelector and no
podSelector can name it: the peer has to be an address range. That is why this is an
explicit input rather than a constant, and why an unresolved value is allowed to stay
empty.

Resolution order:
  1. agentenv.pool.proxySourceCIDRs, when the operator set it. Use this when the
     control plane is not reachable at lookup time (an offline render), or when the
     apiserver is reached through a different address than its node IP.
  2. the InternalIP of every node labelled control-plane/master, as /32. This is the
     apiserver's host address in the ordinary kubeadm/k0s layout.
  3. empty. A pooled environment then gets no Pod Proxy ingress at all and its envd
     port stays closed, which is the safe default: a port-only rule is exactly the
     hole this setting removes.
Nothing here hardcodes a cluster's network: the addresses come from the cluster being
installed or from the operator, never from this template.
*/}}
{{- define "kubecube.agentenvPoolProxySourceCIDRs" -}}
{{- $raw := dig "pool" "proxySourceCIDRs" (list) (dig "local" dict (.Values.agentenv | default dict)) -}}
{{- if kindIs "string" $raw -}}
{{- $raw = splitList "," $raw -}}
{{- end -}}
{{- $configured := list -}}
{{- range $item := $raw -}}
{{- $cidr := trim (toString $item) -}}
{{- if $cidr -}}
{{- $configured = append $configured $cidr -}}
{{- end -}}
{{- end -}}
{{- if $configured -}}
{{- join "," $configured -}}
{{- else -}}
{{- $detected := list -}}
{{- $nodes := lookup "v1" "Node" "" "" -}}
{{- if $nodes -}}
{{- range $nodeName, $node := $nodes -}}
{{- $labels := default dict (deepCopy (default dict $node.metadata.labels)) -}}
{{- $isControlPlane := or (hasKey $labels "node-role.kubernetes.io/control-plane") (hasKey $labels "node-role.kubernetes.io/master") -}}
{{- if $isControlPlane -}}
{{- range $address := default list $node.status.addresses -}}
{{- if eq (toString (default "" $address.type)) "InternalIP" -}}
{{- $ip := trim (toString (default "" $address.address)) -}}
{{- if $ip -}}
{{- $detected = append $detected (printf "%s/32" $ip) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- join "," (uniq $detected) -}}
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
