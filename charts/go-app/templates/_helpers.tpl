{{/*
EN-US: Resource name: fullnameOverride or the release name, cut to the DNS label limit.
PT-BR: Nome dos recursos: fullnameOverride ou o nome do release, cortado no limite de DNS.
*/}}
{{- define "go-app.fullname" -}}
{{- default .Release.Name .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
EN-US: Stable selector labels. Never change them after the first deploy (selectors are immutable).
PT-BR: Labels do seletor. Não mude depois do primeiro deploy (seletores são imutáveis).
*/}}
{{- define "go-app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "go-app.fullname" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
EN-US: Labels for every object: selector labels plus version and chart.
PT-BR: Labels de todos os objetos: as do seletor mais versão e chart.
*/}}
{{- define "go-app.labels" -}}
{{ include "go-app.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}
