{{/*
Expand the name of the chart.
*/}}
{{- define "oneconnect.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "oneconnect.fullname" -}}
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
{{- define "oneconnect.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "oneconnect.labels" -}}
helm.sh/chart: {{ include "oneconnect.chart" . }}
{{ include "oneconnect.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "oneconnect.selectorLabels" -}}
app.kubernetes.io/name: {{ include "oneconnect.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "oneconnect.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "oneconnect.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Generate Docker Hub secret.
Only used with dockerHub.createSecret: true. The images are public, so an empty
username or token would only make every pull fail: Docker Hub rejects invalid
credentials instead of pulling anonymously.
*/}}
{{- define "oneconnect.imagePullSecret" }}
{{- with .Values.dockerHub }}
{{- $username := required "dockerHub.username is required when dockerHub.createSecret is true. The images are public: set dockerHub.createSecret=false to pull them without a Docker Hub account" .username }}
{{- $token := required "dockerHub.token is required when dockerHub.createSecret is true. The images are public: set dockerHub.createSecret=false to pull them without a Docker Hub account" .token }}
{{- printf "{\"auths\":{\"%s\":{\"username\":\"%s\",\"password\":\"%s\",\"auth\":\"%s\"}}}" .registry $username $token (printf "%s:%s" $username $token | b64enc) | b64enc }}
{{- end }}
{{- end }}

{{/*
bcrypt hash of the password of a default account (defaultAccounts.*), the format of
prd_auth.user.password ($2a$10$, like the BCryptPasswordEncoder of auth).
- The rules are the ones of the console (PasswordPolicyService of auth): 12 to 64 characters,
  with an uppercase letter, a lowercase letter, a number and a special character.
- bcrypt reads at most 72 bytes, and htpasswd returns an error text instead of a hash past
  that, so the hash is checked too.
- A new salt on each render: the Secret changes on every helm upgrade, and the Job sets the
  same password again.
Usage: include "oneconnect.defaultAccountHash" (list "defaultAccounts.adminPassword" .Values.defaultAccounts.adminPassword)
*/}}
{{- define "oneconnect.defaultAccountHash" -}}
{{- $name := index . 0 -}}
{{- $password := required (printf "%s is required: the password of a default account of the console (see defaultAccounts in values.yaml)" $name) (index . 1) -}}
{{- $chars := len (splitList "" $password) -}}
{{- if or (lt $chars 12) (gt $chars 64) (gt (len $password) 72) (not (regexMatch "\\p{Lu}" $password)) (not (regexMatch "\\p{Ll}" $password)) (not (regexMatch "\\p{Nd}" $password)) (not (regexMatch "[^\\p{L}\\p{Nd}]" $password)) -}}
{{- fail (printf "%s must have 12 to 64 characters (at most 72 bytes), with an uppercase letter, a lowercase letter, a number and a special character" $name) -}}
{{- end -}}
{{- $hash := htpasswd "x" $password | trimPrefix "x:" -}}
{{- if not (regexMatch "^\\$2a\\$10\\$[./A-Za-z0-9]{53}$" $hash) -}}
{{- fail (printf "%s: could not hash it with bcrypt" $name) -}}
{{- end -}}
{{- $hash -}}
{{- end }}

{{/*
Common tolerations
*/}}
{{- define "oneconnect.tolerations" -}}
{{- if .Values.scheduling.tolerations }}
tolerations:
{{ toYaml .Values.scheduling.tolerations | indent 2 }}
{{- end }}
{{- end }}

{{/*
Common affinity
*/}}
{{- define "oneconnect.affinity" -}}
{{- $affinity := dict }}
{{- if .Values.scheduling.nodeAffinity.enabled }}
{{- $_ := set $affinity "nodeAffinity" .Values.scheduling.nodeAffinity.rules }}
{{- end }}
{{- if .Values.scheduling.podAffinity.enabled }}
{{- $_ := set $affinity "podAffinity" .Values.scheduling.podAffinity.rules }}
{{- end }}
{{- if .Values.scheduling.podAntiAffinity.enabled }}
{{- $_ := set $affinity "podAntiAffinity" .Values.scheduling.podAntiAffinity.rules }}
{{- end }}
{{- if $affinity }}
affinity:
{{ toYaml $affinity | indent 2 }}
{{- end }}
{{- end }}

{{/*
Database connection URL for auth database (MariaDB Connector/J: jdbc:mariadb:// prefix)
*/}}
{{- define "oneconnect.database.authUrl" -}}
jdbc:mariadb://database.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.database.port }}/prd_auth?useSSL=false&allowPublicKeyRetrieval=true&nullDatabaseMeansCurrent=true
{{- end }}

{{/*
Database connection URL for builder database (MariaDB Connector/J: jdbc:mariadb:// prefix)
*/}}
{{- define "oneconnect.database.builderUrl" -}}
jdbc:mariadb://database.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.database.port }}/prd_builder?useSSL=false&allowPublicKeyRetrieval=true&nullDatabaseMeansCurrent=true
{{- end }}

{{/*
Database connection URL for cwcback database (MariaDB Connector/J: jdbc:mariadb:// prefix)
*/}}
{{- define "oneconnect.database.cwcbackUrl" -}}
jdbc:mariadb://database.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.database.port }}/prd_cwcback?useSSL=false&allowPublicKeyRetrieval=true&nullDatabaseMeansCurrent=true
{{- end }}

{{/*
Database connection URL for metrics database (MariaDB Connector/J: jdbc:mariadb:// prefix)
*/}}
{{- define "oneconnect.database.metricsUrl" -}}
jdbc:mariadb://database.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.database.port }}/prd_metrics?useSSL=false&allowPublicKeyRetrieval=true&nullDatabaseMeansCurrent=true
{{- end }}

{{/*
Database connection URL for logs database (MariaDB Connector/J: jdbc:mariadb:// prefix)
*/}}
{{- define "oneconnect.database.logsUrl" -}}
jdbc:mariadb://database.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.database.port }}/prd_logs?useSSL=false&allowPublicKeyRetrieval=true&nullDatabaseMeansCurrent=true
{{- end }}

{{/*
API Gateway URL (internal)
*/}}
{{- define "oneconnect.apigateway.url" -}}
http://apigateway.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.services.apigateway.port }}
{{- end }}

{{/*
Frontend URL (internal) - will be overridden if LoadBalancer is used
*/}}
{{- define "oneconnect.frontend.url" -}}
http://frontendoneconnect.{{ .Values.global.namespace }}.svc.cluster.local:{{ .Values.services.frontend.port }}
{{- end }}

{{/*
Common security context
*/}}
{{- define "oneconnect.securityContext" -}}
runAsNonRoot: true
runAsUser: 1000
allowPrivilegeEscalation: false
{{- end }}

{{/*
Common readiness probe for TCP
*/}}
{{- define "oneconnect.readinessProbe" -}}
{{- $port := .port }}
{{- $initialDelay := .initialDelaySeconds | default 300 }}
{{- $period := .periodSeconds | default 10 }}
readinessProbe:
  tcpSocket:
    port: {{ $port }}
  initialDelaySeconds: {{ $initialDelay }}
  periodSeconds: {{ $period }}
{{- end }}

{{/*
Image pull policy
*/}}
{{- define "oneconnect.imagePullPolicy" -}}
{{- .pullPolicy | default "IfNotPresent" }}
{{- end }}

{{/*
Database init container - waits for the database to be ready and configured
*/}}
{{- define "oneconnect.database.initContainer" -}}
- name: wait-for-database
  image: mariadb:12.3.3
  command:
  - /bin/sh
  - -c
  - |
    set -e
    echo "=== Waiting for the database to be ready and configured ==="
    MAX_RETRIES=60
    RETRY_COUNT=0
    
    # Wait for the database to accept connections with user credentials
    echo "Checking database connectivity and user privileges..."
    until mariadb -h database.{{ .Values.global.namespace }}.svc.cluster.local -u${DB_USER} -p${DB_PASSWORD} -e "SELECT 1" >/dev/null 2>&1; do
      RETRY_COUNT=$((RETRY_COUNT+1))
      if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
        echo "ERROR: Database user not ready after $((MAX_RETRIES * 5)) seconds"
        echo ""
        echo "Troubleshooting steps:"
        echo "1. Check database pod: kubectl get pods -n {{ .Values.global.namespace }} -l app=database"
        echo "2. Check database logs: kubectl logs -n {{ .Values.global.namespace }} -l app=database"
        echo "3. Check config job: kubectl get jobs -n {{ .Values.global.namespace }}"
        echo "4. Check config logs: kubectl logs -n {{ .Values.global.namespace }} -l app=database-config"
        exit 1
      fi
      
      # Show progress every 10 attempts
      if [ $((RETRY_COUNT % 10)) -eq 0 ]; then
        echo "Still waiting for the database... (attempt $RETRY_COUNT/$MAX_RETRIES, elapsed: $((RETRY_COUNT * 5))s)"
      fi
      sleep 5
    done
    
    echo "✓ Database is ready and user has proper privileges!"
  env:
  - name: DB_USER
    valueFrom:
      secretKeyRef:
        name: {{ include "oneconnect.databaseSecretName" . }}
        key: username
  - name: DB_PASSWORD
    valueFrom:
      secretKeyRef:
        name: {{ include "oneconnect.databaseSecretName" . }}
        key: password
  {{- include "oneconnect.databaseClientSecurityContext" . | nindent 2 }}
{{- end }}

{{/*
LoadBalancer annotations controlled by networking.loadBalancer.type.
- internal: adds the cloud-provider internal annotation.
- external: removes internal/private annotations so the cloud provider creates a public LB by default.
*/}}
{{- define "oneconnect.loadBalancerAnnotations" -}}
{{- $lb := .Values.networking.loadBalancer -}}
{{- $lbType := default "internal" $lb.type -}}
{{- $provider := default "" .Values.cloudProvider -}}
{{- $annotations := dict -}}
{{- range $key, $value := $lb.annotations }}
  {{- if and (ne $key "service.beta.kubernetes.io/aws-load-balancer-internal") (ne $key "service.beta.kubernetes.io/azure-load-balancer-internal") (ne $key "networking.gke.io/load-balancer-type") }}
    {{- $_ := set $annotations $key $value -}}
  {{- end }}
{{- end }}
{{- if eq $lbType "internal" }}
  {{- if eq $provider "aws" }}
    {{- $_ := set $annotations "service.beta.kubernetes.io/aws-load-balancer-internal" "true" -}}
  {{- else if eq $provider "azure" }}
    {{- $_ := set $annotations "service.beta.kubernetes.io/azure-load-balancer-internal" "true" -}}
  {{- else if eq $provider "gcp" }}
    {{- $_ := set $annotations "networking.gke.io/load-balancer-type" "Internal" -}}
  {{- end }}
{{- end }}
{{- if $annotations }}
annotations:
{{- toYaml $annotations | nindent 2 }}
{{- end }}
{{- end }}

{{/*
Secret names. Set database.existingSecret / appSecrets.existingSecret to use a Secret
managed outside the chart (e.g. AWS Secrets Manager via External Secrets).
*/}}
{{- define "oneconnect.databaseSecretName" -}}
{{- .Values.database.existingSecret | default "database-secret" -}}
{{- end }}

{{- define "oneconnect.appSecretName" -}}
{{- .Values.appSecrets.existingSecret | default "oneconnect-app-secrets" -}}
{{- end }}

{{/*
Pod security context (SOC 2 C-MC.60, Trivy KSV-0118).
*/}}
{{- define "oneconnect.podSecurityContext" -}}
securityContext:
  runAsNonRoot: true
  seccompProfile:
    type: RuntimeDefault
{{- end }}

{{/*
Container security context for short-lived database client containers (init container, config job).
*/}}
{{- define "oneconnect.databaseClientSecurityContext" -}}
securityContext:
  runAsNonRoot: true
  runAsUser: 999
  runAsGroup: 999
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities:
    drop:
      - ALL
{{- end }}
