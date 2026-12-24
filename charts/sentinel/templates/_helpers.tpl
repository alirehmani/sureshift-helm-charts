{{- define "sre.name" -}}
{{- printf "%s-sre" .Release.Name -}}
{{- end -}}
{{- define "sre.global" -}}
{{- printf "%s-%s" (include "sre.name" .) (sha256sum .Release.Namespace | trunc 10) -}}
{{- end -}}
{{- define "sre.labels" -}}
app.kubernetes.io/name: sre
app.kubernetes.io/instance: {{ .Release.Name | quote }}
{{- end -}}
{{- define "sre.selector" -}}
{{ include "sre.labels" . }}
app.kubernetes.io/component: console
{{- end -}}
{{- define "sre.secure" -}}
runAsNonRoot: true
allowPrivilegeEscalation: false
capabilities: {drop: ["ALL"]}
readOnlyRootFilesystem: true
seccompProfile: {type: RuntimeDefault}
{{- end -}}
{{- define "sre.authMode" -}}
{{- if or (eq .Values.auth.mode "oidc") (and .Values.identity.existingSecret (empty .Values.auth.local.existingSecret)) -}}
oidc
{{- else -}}
password
{{- end -}}
{{- end -}}
{{- define "sre.validate" -}}
{{- $v := .Values -}}
{{- if or (not (has $v.mode (list "integration" "production"))) $v.metrics.enabled }}{{ fail "Use the integration or production profile and the Metrics API" }}{{ end -}}
{{- if gt (len .Release.Name) 48 }}{{ fail "release name must be at most 48 characters" }}{{ end -}}
{{- $prod := eq $v.mode "production" -}}
{{- with $v.diagnostics.ai }}
{{- if and .tokenFile (empty $v.diagnostics.sourceSecret) }}{{ fail "a token file requires an existing source Secret" }}{{ end }}
{{- if not (regexMatch (printf "^https://[^/:]+(:%d)?/[^?#]*chat/completions$" (int .port)) .endpoint) }}{{ fail "check the approved HTTPS endpoint and port" }}{{ end }}
{{- if and (ne (int .port) 443) (not (contains (printf ":%d/" (int .port)) .endpoint)) }}{{ fail "endpoint port mismatch" }}{{ end }}
{{- end }}
{{- if and $v.diagnostics.contextJobs.enabled (or (ne $v.mode "integration") (not $v.diagnostics.contextJobs.admissionConfirmed) (empty $v.diagnostics.contextJobs.namespaces)) }}{{ fail "diagnostic Jobs require integration mode, explicit restricted admission and namespaces" }}{{ end }}
{{- range $v.diagnostics.sources }}{{ if and (or .external .tokenFile .caFile .tenant) (empty .tlsName) }}{{ fail "managed/authenticated sources require TLS name" }}{{ end }}{{ if and (or .tokenFile .caFile) (empty $v.diagnostics.sourceSecret) }}{{ fail "source credentials require existing Secret" }}{{ end }}{{ end }}
{{- if has $v.mode (list "integration" "production") }}
{{- if or (not $v.collector.traces) (ne $v.discovery.scope "cluster") (ne $v.collector.accessMode "ReadWriteMany") }}{{ fail "integration requires cluster discovery, traces and a shared queue with per-node directories" }}{{ end }}
{{- if and $v.operations.webhookSecret (empty $v.operations.webhookIPs) }}{{ fail "allow webhook IPs before enabling delivery" }}{{ end }}
{{- end }}
{{- if and $v.collector.traces (or (not $v.collector.jetstream) (not $v.collector.durable) (not $v.collector.enabled)) }}{{ fail "traces require durable JetStream" }}{{ end -}}
{{- if and $v.collector.durable (not $v.collector.enabled) }}{{ fail "durable logs require collector.enabled" }}{{ end -}}
{{- range $t := $v.operations.targets }}
{{- if and (eq (default "" $t.protocol) "http") (empty $t.path) }}{{ fail "HTTP checks require an approved path" }}{{ end }}
{{- if and $t.tls (has (default "" $t.protocol) (list "mysql" "postgres")) }}{{ fail "negotiated database TLS is unsupported by active checks" }}{{ end }}
{{- end -}}
{{- if not (has $v.mode (list "kind" "integration" "production")) }}{{ fail "mode must be kind, integration or production" }}{{ end -}}
{{- if not (regexMatch "^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,99}$" $v.clusterID) }}{{ fail "clusterID required" }}{{ end -}}
{{- if not (has $v.discovery.scope (list "cluster" "namespace")) }}{{ fail "invalid scope" }}{{ end -}}
{{- if and (eq $v.discovery.scope "namespace") (or $v.discovery.nodes $v.discovery.volumes $v.database.existingSecret) }}{{ fail "cluster resources and shared database history require cluster scope" }}{{ end -}}
{{- range $v.images }}
{{- if or (empty .) (and (ne $v.mode "kind") (not (regexMatch "^[a-z0-9._:/-]+@sha256:[a-f0-9]{64}$" .))) }}{{ fail "set both images, with immutable digests in production" }}{{ end -}}
{{- end }}
{{- if eq (include "sre.authMode" .) "oidc" -}}
{{- if not $prod }}{{ fail "OIDC requires production mode" }}{{ end }}
{{- if $v.auth.local.existingSecret }}{{ fail "choose a single authentication method" }}{{ end }}
{{- if or (not (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?$" $v.identity.origin)) (not (regexMatch "^https://[a-zA-Z0-9.-]+(/[^?#]*)?$" $v.identity.issuer)) (empty $v.identity.clientID) (empty $v.identity.existingSecret) (empty $v.identity.groups) }}{{ fail "HTTPS origin, HTTPS issuer, clientID, existingSecret and group mapping required" }}{{ end -}}
{{- range $g,$role := $v.identity.groups }}{{ if or (eq $g "*") (empty $g) (not (has $role (list "viewer" "responder" "administrator"))) }}{{ fail "invalid group mapping" }}{{ end }}{{ end -}}
{{- if or (empty $v.network.issuerCIDRs) (empty $v.network.ingressNamespace) (empty $v.network.ingressLabels) }}{{ fail "configure exact trusted ingress and issuer egress" }}{{ end }}
{{- else }}
{{- if or $v.identity.origin $v.identity.issuer $v.identity.clientID $v.identity.groups $v.identity.existingSecret }}{{ fail "local admin cannot use OIDC settings" }}{{ end }}
{{- if or (empty $v.auth.local.existingSecret) (ne $v.auth.local.username "admin") }}{{ fail "local admin requires existingSecret containing password verifier" }}{{ end }}
{{- if not (or (regexMatch "^https://[a-zA-Z0-9.-]+(:[0-9]+)?$" $v.auth.origin) (and (not $prod) (regexMatch "^http://(127[.]0[.]0[.]1|localhost)(:[0-9]+)?$" $v.auth.origin))) }}{{ fail "admin origin must use HTTPS or evaluation loopback" }}{{ end }}
{{- if and $prod (or (empty $v.network.ingressNamespace) (empty $v.network.ingressLabels)) }}{{ fail "configure exact trusted ingress" }}{{ end }}
{{- end }}
{{- if and (not $prod) $v.database.existingSecret }}{{ fail "database credentials require production mode" }}{{ end }}
{{- if and $v.database.existingSecret (empty $v.network.databaseCIDRs) }}{{ fail "provide database egress" }}{{ end }}
{{- if or (empty $v.network.dnsLabels) (empty $v.network.dnsNamespace) }}{{ fail "DNS selector required" }}{{ end }}
{{- range (concat $v.network.databaseCIDRs $v.network.issuerCIDRs $v.network.dnsIPs) }}{{ if not (regexMatch "^[a-f0-9A-F.:]+/(32|128)$" .) }}{{ fail "only single-host CIDRs allowed" }}{{ end }}{{ end -}}
{{- end -}}

{{- define "sre.agent" -}}
{{ include "sre.labels" . }}
app.kubernetes.io/component: log-agent
{{- end -}}

{{- define "sre.pullSecrets" -}}
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
  {{- range . }}
  - name: {{ . | quote }}
  {{- end }}
{{- end }}
{{- end }}
