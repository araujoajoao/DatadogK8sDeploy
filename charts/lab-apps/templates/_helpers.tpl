{{/*
lab-apps.resolve — merges `defaults` with `apps.<name>` (per top-level key override,
honoring 0/false/"") and fills derived values.
Uso: {{- $v := deepCopy $.Values.defaults }}
     {{- include "lab-apps.resolve" (dict "v" $v "name" $name "app" $app) }}
The $v dict is changed in place; the helper emits no text.
*/}}
{{- define "lab-apps.resolve" -}}
{{- $v := .v -}}
{{- range $k, $val := (.app | default dict) }}
{{- $_ := set $v $k $val }}
{{- end }}
{{- $_ := set $v "name" .name }}
{{- if not $v.dd_env }}{{ $_ := set $v "dd_env" $v.namespace }}{{ end }}
{{- if not $v.image_name }}{{ $_ := set $v "image_name" $v.name }}{{ end }}
{{- if not $v.log_source }}{{ $_ := set $v "log_source" $v.name }}{{ end }}
{{- if not $v.log_service }}{{ $_ := set $v "log_service" $v.name }}{{ end }}
{{- if and $v.config_data (not $v.configenv) }}{{ $_ := set $v "configenv" (printf "%s-env" $v.name) }}{{ end }}
{{- if not $v.service_port }}{{ $_ := set $v "service_port" $v.container_port }}{{ end }}
{{- end -}}

{{/* Full image: [registry/]image_name:tag */}}
{{- define "lab-apps.image" -}}
{{- if .image_registry }}{{ .image_registry }}/{{ end }}{{ .image_name }}:{{ .tag }}
{{- end -}}

{{/* Common labels (the selector only uses `name`) */}}
{{- define "lab-apps.labels" -}}
name: {{ .name }}
app: {{ .name }}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/version: {{ .tag | quote }}
app.kubernetes.io/part-of: lab-apps
app.kubernetes.io/managed-by: Helm
tags.datadoghq.com/env: {{ .dd_env | quote }}
tags.datadoghq.com/service: {{ .name | quote }}
tags.datadoghq.com/version: {{ .tag | quote }}
{{- with .apm_language }}
lab-apps/apm-language: {{ . | quote }}
{{- end }}
{{- end -}}
