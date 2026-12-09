{{/* Where the api runs, as its answer says. The chart's own key,
environmentLabel, comes first, so it works as any chart with plain helm; then
the environment's label setting, which Muster gives every release as
global.muster.settings.label; either with the instance's namespace. Without
both, global.environment. */}}
{{- define "api.environment" -}}
{{- $label := .Values.environmentLabel | default (dig "muster" "settings" "label" "" .Values.global) -}}
{{- if $label -}}
{{ $label }} {{ .Release.Namespace }}
{{- else -}}
{{ .Values.global.environment }}
{{- end -}}
{{- end -}}
