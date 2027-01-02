{{- define "nest.name" -}}
{{- printf "%s-onec" .Release.Name | trimSuffix "-" -}}
{{- end -}}
{{- define "nest.pod" -}}
automountServiceAccountToken: false
imagePullSecrets: {{ .Values.imagePullSecrets | toJson }}
nodeSelector: {kubernetes.io/arch: amd64, kubernetes.io/os: linux}
terminationGracePeriodSeconds: 45
securityContext:
  runAsNonRoot: true
  runAsUser: 999
  runAsGroup: 999
  fsGroup: 999
  seccompProfile: {type: RuntimeDefault}
{{- end -}}
{{- define "nest.container" -}}
imagePullPolicy: {{ .Values.pullPolicy }}
securityContext:
  allowPrivilegeEscalation: false
  capabilities: {drop: ["ALL"]}
resources: {{ .Values.resources | toJson }}
{{- end -}}
