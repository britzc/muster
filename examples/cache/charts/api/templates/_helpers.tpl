{{/* Where the api runs: the environment's label setting and the instance's
namespace when there is one (temp), else global.environment. */}}
{{- define "api.environment" -}}
{{- $label := dig "env" "label" "" .Values.global -}}
{{- if $label -}}
{{ $label }} {{ .Release.Namespace }}
{{- else -}}
{{ .Values.global.environment }}
{{- end -}}
{{- end -}}
