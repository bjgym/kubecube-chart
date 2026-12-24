{{/* Explicit credentials take precedence over provisioning a new user. */}}
{{- define "kubecube.agentenvManagedIdentity" -}}
{{- $account := .Values.agentenv.cubeServiceAccount | default dict -}}
{{- if ne (empty $account.accessKey) (empty $account.secretKey) -}}
{{- fail "set both AgentEnv service keys or leave both empty" -}}
{{- end -}}
{{- if and $account.accessKey .Values.agentenv.db.existingSecret (not $account.existingSecret) -}}
{{- fail "use agentenv.cubeServiceAccount.existingSecret instead of inline service keys with agentenv.db.existingSecret" -}}
{{- end -}}
{{- if and (eq (include "kubecube.valueEnabled" $account.create) "true") (not $account.existingSecret) (not $account.accessKey) -}}
true
{{- end -}}
{{- end -}}

{{- define "kubecube.agentenvServiceSecret" -}}
{{- if eq (include "kubecube.agentenvManagedIdentity" .) "true" -}}
agentenv-orchestrator-keys
{{- else -}}
{{- default "" .Values.agentenv.cubeServiceAccount.existingSecret | trim -}}
{{- end -}}
{{- end -}}

{{/* KubeCube users are cluster scoped. Keep names distinct across releases. */}}
{{- define "kubecube.agentenvServiceUser" -}}
{{- printf "agentenv-orchestrator-%s" (printf "%s/%s" .Release.Namespace .Release.Name | sha256sum | trunc 12) -}}
{{- end -}}
