{{- define "kubecube.operatorNotes" }}
Release {{ .Release.Name }} in {{ include "kubecube.namespace" . }} (revision {{ .Release.Revision }}).
{{- if eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.kubecube) "true" }}
{{- if eq (include "kubecube.valueEnabled" .Values.global.componentsEnable.frontend) "true" }}
{{- if or (not .Values.global.nodeIP) (eq .Values.global.nodeIP "x.x.x.x") }}
Set global.nodeIP to a reachable node before accessing the console.
{{- else if .Values.frontend.tls.enabled }}
Console https://{{ .Values.global.nodeIP }}:{{ .Values.frontend.tls.httpsNodePort }}
{{- else }}
Development console http://{{ .Values.global.nodeIP }}:30080
{{- end }}
Use your configured administrator credentials and change any initial password after login.
{{- end }}
{{- if eq (include "kubecube.valueEnabled" .Values.kubecube.env.wardenRegisterModeEnable) "true" }}
kubecube.env.wardenRegisterModeEnable=true (member registration).
Start onboarding on the pivot, then run its generated bootstrap command on the member.
{{- else }}
kubecube.env.wardenRegisterModeEnable=false (pivot-managed installation).
Import the member kubeconfig on the pivot and monitor the warden deployment.
{{- end }}
{{- if .Release.IsUpgrade }}
Upgrade each member separately. Compare the previous CRD schemas before migrating instances.
{{- end }}
{{- else }}
Member {{ .Values.warden.containers.warden.args.cluster }}.
Verify kubectl -n {{ include "kubecube.namespace" . }} rollout status deployment/warden on this cluster.
On the pivot check kubectl get clusters.cluster.kubecube.io {{ .Values.warden.containers.warden.args.cluster }}.
{{- end }}
{{- end }}

{{- define "kubecube.secretSource" -}}
{{- if .external -}}external reference
{{- else if and .value (ne .value .placeholder) -}}configured value (replaces stored value)
{{- else -}}retain if present, otherwise initialize
{{- end -}}
{{- end }}
