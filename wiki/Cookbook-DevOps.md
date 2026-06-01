# Cookbook: DevOps Patterns

> Production-ready DevOps automation patterns built with AstraBash. Each recipe is
> battle-tested and production-grade.

---

## Table of Contents

- [Deployment Script Pattern](#deployment-script-pattern)
- [Rolling Deployment with Health Checks](#rolling-deployment-with-health-checks)
- [Service Health Dashboard](#service-health-dashboard)
- [CI Pipeline Orchestrator](#ci-pipeline-orchestrator)
- [Log Aggregator](#log-aggregator)
- [Environment Bootstrapper](#environment-bootstrapper)
- [Database Migration Runner](#database-migration-runner)
- [Backup Orchestrator](#backup-orchestrator)
- [Incident Response Automation](#incident-response-automation)
- [Release Tagging and Changelog](#release-tagging-and-changelog)

---

## Deployment Script Pattern

Production-safe deployment with concurrency prevention, health checks, and notifications:

```bash
#!/usr/bin/env bash
# deploy.sh — production deployment script
set -euo pipefail

source astrabash.sh
ab::import log http retry format notify

ENVIRONMENT="${1:?Usage: deploy.sh ENVIRONMENT VERSION}"
VERSION="${2:?Usage: deploy.sh ENVIRONMENT VERSION}"
SERVICE_URL="${SERVICE_URL:?SERVICE_URL environment variable required}"
SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"

# ── Pre-flight checks ─────────────────────────────────────────────────────────
ab::log::info "Pre-flight checks..."
ab::env::require KUBECONFIG DOCKER_REGISTRY

# ── Prevent concurrent deployments ────────────────────────────────────────────
export AB_LOCK_DIR="/var/run/deploys"
mkdir -p "${AB_LOCK_DIR}"

LOCK_NAME="deploy_${ENVIRONMENT}"
if ! ab::lock::try_acquire "${LOCK_NAME}"; then
  holder_pid="$(cat "${AB_LOCK_DIR}/${LOCK_NAME}.lock/pid" 2>/dev/null || echo 'unknown')"
  ab::log::fatal "Deployment to ${ENVIRONMENT} already in progress (PID: ${holder_pid})"
fi
trap 'ab::lock::release "${LOCK_NAME}"' EXIT

# ── Deployment ────────────────────────────────────────────────────────────────
START_MS="$(ab::compat::hrtime_ms)"
ab::log::section "Deploying ${VERSION} to ${ENVIRONMENT}"

notify_slack() {
  local status="$1" color="$2" message="$3"
  [[ -z "${SLACK_WEBHOOK}" ]] && return 0
  ab::http::post "${SLACK_WEBHOOK}" \
    "{\"attachments\":[{\"color\":\"${color}\",\"title\":\"Deploy: ${status}\",\"text\":\"${message}\"}]}" \
    "Content-Type: application/json" &>/dev/null || true
}

notify_slack "STARTING" "#3AA3E3" "Deploying ${VERSION} to ${ENVIRONMENT}..."

# Apply Kubernetes manifests
ab::log::info "Applying Kubernetes manifests..."
kubectl set image deployment/my-app "app=my-app:${VERSION}" \
  --namespace="${ENVIRONMENT}" \
  --record

# Wait for rollout
ab::log::info "Waiting for rollout..."
ab::retry::run \
  --attempts 60 \
  --delay 10 \
  --timeout 600 \
  bash -c "kubectl rollout status deployment/my-app --namespace='${ENVIRONMENT}' --timeout=5s"

# Health check
ab::log::info "Running health checks..."
ab::retry::run \
  --attempts 12 \
  --delay 5 \
  bash -c "
    status_code=\$(curl -s -o /dev/null -w '%{http_code}' '${SERVICE_URL}/health')
    [[ \"\${status_code}\" == '200' ]]
  "

# ── Success ───────────────────────────────────────────────────────────────────
ELAPSED=$(( $(ab::compat::hrtime_ms) - START_MS ))
MSG="${ENVIRONMENT}: ${VERSION} deployed in $(ab::format::duration_ms "${ELAPSED}")"

ab::log::success "${MSG}"
notify_slack "SUCCESS" "good" "${MSG}"
```

---

## Rolling Deployment with Health Checks

Deploy to multiple servers sequentially with health verification:

```bash
#!/usr/bin/env bash
# rolling-deploy.sh — rolling deployment across multiple hosts
set -euo pipefail

source astrabash.sh
ab::import log http retry task

SERVERS=( "web1.example.com" "web2.example.com" "web3.example.com" )
SERVICE="${1:?SERVICE argument required}"
VERSION="${2:?VERSION argument required}"
HEALTH_PATH="${3:-/health}"
PAUSE_SECS="${4:-30}"

ab::log::section "Rolling deployment: ${SERVICE} v${VERSION}"
ab::log::info "Servers: ${SERVERS[*]}"
ab::log::info "Pause between servers: ${PAUSE_SECS}s"

deploy_to_server() {
  local server="$1"

  ab::log::info "Deploying to ${server}..."
  ssh -o StrictHostKeyChecking=no "${server}" bash << EOF
    set -euo pipefail
    cd /opt/${SERVICE}
    git fetch --tags
    git checkout "v${VERSION}"
    systemctl restart ${SERVICE}
EOF

  # Wait for service to restart
  sleep 5

  # Health check
  ab::log::info "Health checking ${server}..."
  ab::retry::run \
    --attempts 12 \
    --delay 5 \
    bash -c "
      code=\$(curl -sf -o /dev/null -w '%{http_code}' 'http://${server}${HEALTH_PATH}' 2>/dev/null || echo 0)
      [[ \"\${code}\" == '200' ]]
    "
  ab::log::success "${server}: healthy"
}

failed_servers=()
for server in "${SERVERS[@]}"; do
  if ! deploy_to_server "${server}"; then
    ab::log::error "${server}: deployment FAILED"
    failed_servers+=( "${server}" )
  else
    # Pause between deployments (allow traffic to settle)
    if [[ "${server}" != "${SERVERS[-1]}" ]]; then
      ab::log::info "Pausing ${PAUSE_SECS}s before next server..."
      sleep "${PAUSE_SECS}"
    fi
  fi
done

if [[ "${#failed_servers[@]}" -gt 0 ]]; then
  ab::log::fatal "Deployment failed on: ${failed_servers[*]}"
fi
ab::log::success "Rolling deployment complete: ${#SERVERS[@]} servers updated"
```

---

## Service Health Dashboard

Real-time health check across all services in parallel:

```bash
#!/usr/bin/env bash
# health-dashboard.sh — parallel service health check
set -euo pipefail

source astrabash.sh
ab::import log task format color

declare -A SERVICES=(
  [api]="https://api.example.com/health"
  [auth]="https://auth.example.com/health"
  [cdn]="https://cdn.example.com/health"
  [worker]="https://worker.example.com/health"
  [db-proxy]="https://db-proxy.example.com/health"
  [redis]="https://redis.example.com/health"
)

TIMEOUT="${1:-10}"   # seconds per health check

# Start all health checks in parallel
declare -A tids=()
for name in "${!SERVICES[@]}"; do
  url="${SERVICES[${name}]}"
  ab::task::run_async bash -c "
    START=\$(date +%s%N)
    CODE=\$(curl -s -o /dev/null -w '%{http_code}' --max-time '${TIMEOUT}' '${url}' 2>/dev/null || echo 'ERR')
    END=\$(date +%s%N)
    MS=\$(( (END - START) / 1000000 ))
    printf '%s %d' \"\${CODE}\" \"\${MS}\"
  "
  tids["${name}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
printf '\n'
printf '=%.0s' {1..60}; printf '\n'
printf '  Service Health Report — %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
printf '=%.0s' {1..60}; printf '\n'

all_healthy=true

for name in $(echo "${!SERVICES[@]}" | tr ' ' '\n' | sort); do
  ab::task::wait "${tids[${name}]}" $(( TIMEOUT + 5 )) || true
  result="$(ab::task::output "${tids[${name}]}" 2>/dev/null || echo "ERR 0")"
  code="${result%% *}"
  ms="${result##* }"

  local latency_str; latency_str="$(ab::format::duration_ms "${ms}")"

  if [[ "${code}" == "200" ]]; then
    printf '  \033[32m●\033[0m %-15s %s  (%s)\n' "${name}" "OK" "${latency_str}"
  elif [[ "${code}" == "ERR" ]]; then
    printf '  \033[31m●\033[0m %-15s %s\n' "${name}" "UNREACHABLE"
    all_healthy=false
  else
    printf '  \033[33m●\033[0m %-15s %s  (%s)\n' "${name}" "HTTP ${code}" "${latency_str}"
    all_healthy=false
  fi
done

printf '=%.0s' {1..60}; printf '\n'

if "${all_healthy}"; then
  ab::log::success "All services healthy"
  exit 0
else
  ab::log::error "Some services are unhealthy"
  exit 1
fi
```

---

## CI Pipeline Orchestrator

Run CI pipeline stages with timing, logging, and failure reporting:

```bash
#!/usr/bin/env bash
# pipeline.sh — CI pipeline orchestrator
set -euo pipefail

export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"
export AB_PLUGINS_ENABLED=0
source astrabash.sh
ab::import log format time

PIPELINE_NAME="${PIPELINE_NAME:-build}"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
LOG_DIR="${LOG_DIR:-/tmp/ci-logs/${TIMESTAMP}}"
mkdir -p "${LOG_DIR}"

# Stage runner with timing and structured output
run_stage() {
  local name="$1"; shift
  local log_file="${LOG_DIR}/${name// /-}.log"
  local start_ms; start_ms="$(ab::compat::hrtime_ms)"

  printf '  ▶ %-25s' "${name}"

  local exit_code=0
  "$@" > "${log_file}" 2>&1 || exit_code=$?

  local elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
  local elapsed_str; elapsed_str="$(ab::format::duration_ms "${elapsed}")"

  if [[ "${exit_code}" -eq 0 ]]; then
    printf '\033[32m✔\033[0m %s\n' "${elapsed_str}"
    return 0
  else
    printf '\033[31m✖\033[0m %s (exit %d)\n' "${elapsed_str}" "${exit_code}"
    printf '  Last 10 lines of output:\n'
    tail -10 "${log_file}" | sed 's/^/    /'
    return "${exit_code}"
  fi
}

PIPELINE_START="$(ab::compat::hrtime_ms)"
FAILED=0

printf '\n'
ab::log::section "CI Pipeline: ${PIPELINE_NAME} [${TIMESTAMP}]"
printf '\n'

# Define your stages
run_stage "Lint"           make lint           || FAILED=$(( FAILED + 1 ))
run_stage "Format Check"   make fmt-check      || FAILED=$(( FAILED + 1 ))
run_stage "Validate"       bash bin/ab validate || FAILED=$(( FAILED + 1 ))
run_stage "Unit Tests"     make test           || FAILED=$(( FAILED + 1 ))
run_stage "Health Gate"    make test-health    || FAILED=$(( FAILED + 1 ))

if [[ "${FAILED}" -eq 0 && "${SKIP_BUILD:-0}" != "1" ]]; then
  run_stage "Build"        make build          || FAILED=$(( FAILED + 1 ))
fi

ELAPSED=$(( $(ab::compat::hrtime_ms) - PIPELINE_START ))
printf '\n'
printf '=%.0s' {1..50}; printf '\n'
if [[ "${FAILED}" -eq 0 ]]; then
  ab::log::success "Pipeline PASSED — $(ab::format::duration_ms "${ELAPSED}")"
else
  ab::log::error "Pipeline FAILED — ${FAILED} stage(s) — $(ab::format::duration_ms "${ELAPSED}")"
  ab::log::error "Logs: ${LOG_DIR}"
fi
printf '=%.0s' {1..50}; printf '\n\n'

exit "${FAILED}"
```

---

## Database Migration Runner

Run database migrations safely with locking and rollback support:

```bash
#!/usr/bin/env bash
# migrate.sh — database migration runner
set -euo pipefail

source astrabash.sh
ab::import log store format

MIGRATIONS_DIR="${1:-./migrations}"
DB_URL="${DATABASE_URL:?DATABASE_URL is required}"

export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"

# Get applied migrations from store
get_applied() {
  ab::store::get "applied_migrations" 2>/dev/null || echo ""
}

# Mark a migration as applied
mark_applied() {
  local migration="$1"
  local applied; applied="$(get_applied)"
  ab::store::set "applied_migrations" "${applied} ${migration}"
}

# Check if migration is applied
is_applied() {
  local migration="$1"
  local applied; applied="$(get_applied)"
  [[ " ${applied} " == *" ${migration} "* ]]
}

# Run a single migration
run_migration() {
  local file="$1"
  local name; name="$(basename "${file}" .sql)"

  if is_applied "${name}"; then
    ab::log::debug "Skipping (already applied): ${name}"
    return 0
  fi

  ab::log::info "Running: ${name}"
  psql "${DB_URL}" -f "${file}" || {
    ab::log::error "Migration failed: ${name}"
    return 1
  }

  mark_applied "${name}"
  ab::log::success "Applied: ${name}"
}

# Main: run all pending migrations in order
if ! ab::lock::acquire "db_migration" 60; then
  ab::log::fatal "Another migration is running (could not acquire lock in 60s)"
fi
trap 'ab::lock::release "db_migration"' EXIT

ab::log::section "Running Database Migrations"
ab::log::info "Migrations directory: ${MIGRATIONS_DIR}"

mapfile -t migration_files < <(find "${MIGRATIONS_DIR}" -name '*.sql' | sort)
ab::log::info "Found ${#migration_files[@]} migration files"

applied=0
failed=0
for file in "${migration_files[@]}"; do
  if run_migration "${file}"; then
    applied=$(( applied + 1 ))
  else
    failed=$(( failed + 1 ))
    break   # stop on first failure
  fi
done

printf '\n'
ab::log::info "Applied: ${applied} migrations"
[[ "${failed}" -gt 0 ]] && ab::log::fatal "${failed} migration(s) failed"
ab::log::success "All migrations complete"
```

---

## Backup Orchestrator

Coordinate backup of multiple services in parallel:

```bash
#!/usr/bin/env bash
# backup.sh — parallel backup orchestrator
set -euo pipefail

source astrabash.sh
ab::import log task format time

BACKUP_DIR="${BACKUP_DIR:-/var/backups/myapp}"
DATE="$(date +%Y%m%d_%H%M%S)"
BACKUP_PATH="${BACKUP_DIR}/${DATE}"
RETENTION_DAYS="${RETENTION_DAYS:-30}"

mkdir -p "${BACKUP_PATH}"

ab::log::section "Backup: ${DATE}"
START_MS="$(ab::compat::hrtime_ms)"

# ── Backup functions ──────────────────────────────────────────────────────────

backup_database() {
  ab::log::info "[db] Starting backup..."
  pg_dump "${DATABASE_URL:?}" | gzip > "${BACKUP_PATH}/database.sql.gz"
  local size; size="$(wc -c < "${BACKUP_PATH}/database.sql.gz")"
  ab::log::success "[db] $(ab::format::bytes "${size}")"
}

backup_uploads() {
  ab::log::info "[uploads] Starting backup..."
  tar -czf "${BACKUP_PATH}/uploads.tar.gz" -C "/var/uploads" . 2>/dev/null
  local size; size="$(wc -c < "${BACKUP_PATH}/uploads.tar.gz")"
  ab::log::success "[uploads] $(ab::format::bytes "${size}")"
}

backup_config() {
  ab::log::info "[config] Starting backup..."
  tar -czf "${BACKUP_PATH}/config.tar.gz" \
    /etc/myapp/ /etc/nginx/sites-available/ 2>/dev/null
  local size; size="$(wc -c < "${BACKUP_PATH}/config.tar.gz")"
  ab::log::success "[config] $(ab::format::bytes "${size}")"
}

# ── Run backups in parallel ───────────────────────────────────────────────────

ab::task::run_async backup_database; T_DB="${_AB_TASK_LAST_ID}"
ab::task::run_async backup_uploads;  T_UPL="${_AB_TASK_LAST_ID}"
ab::task::run_async backup_config;   T_CFG="${_AB_TASK_LAST_ID}"

# Wait for all backups
failed=0
for name_tid in "database:${T_DB}" "uploads:${T_UPL}" "config:${T_CFG}"; do
  name="${name_tid%%:*}"
  tid="${name_tid##*:}"
  ab::task::wait "${tid}" 3600 || {
    ab::log::error "Backup failed: ${name}"
    failed=$(( failed + 1 ))
  }
done

# ── Summary ───────────────────────────────────────────────────────────────────
ELAPSED=$(( $(ab::compat::hrtime_ms) - START_MS ))
TOTAL_SIZE="$(du -sh "${BACKUP_PATH}" | cut -f1)"

ab::log::info "Backup location: ${BACKUP_PATH}"
ab::log::info "Total size: ${TOTAL_SIZE}"
ab::log::info "Elapsed: $(ab::format::duration_ms "${ELAPSED}")"

# ── Retention: remove old backups ─────────────────────────────────────────────
ab::log::info "Cleaning up backups older than ${RETENTION_DAYS} days..."
find "${BACKUP_DIR}" -maxdepth 1 -type d -mtime "+${RETENTION_DAYS}" \
  -exec rm -rf {} + 2>/dev/null || true

[[ "${failed}" -gt 0 ]] && ab::log::fatal "${failed} backup(s) failed"
ab::log::success "Backup complete"
```

---

## Incident Response Automation

Automated incident detection and initial response:

```bash
#!/usr/bin/env bash
# incident.sh — automated incident response
set -euo pipefail

source astrabash.sh
ab::import log http task notify

SERVICES_FILE="${1:-services.txt}"
CHECK_INTERVAL="${2:-60}"

on_incident_detected() {
  local service="$1" code="$2"

  ab::log::error "INCIDENT: ${service} returned ${code}"

  # Parallel: collect diagnostics
  ab::task::run_async bash -c "kubectl logs deployment/${service} --tail=100"
  T_LOGS="${_AB_TASK_LAST_ID}"

  ab::task::run_async bash -c "kubectl describe deployment/${service}"
  T_DESC="${_AB_TASK_LAST_ID}"

  # Notify on-call
  if [[ -n "${PAGERDUTY_KEY:-}" ]]; then
    ab::http::post "https://events.pagerduty.com/v2/enqueue" \
      "{\"routing_key\":\"${PAGERDUTY_KEY}\",\"event_action\":\"trigger\",
        \"payload\":{\"summary\":\"${service} returned ${code}\",\"severity\":\"critical\",
        \"source\":\"$(hostname)\"}}" \
      "Content-Type: application/json" &>/dev/null || true
  fi

  # Wait for diagnostics and log them
  ab::task::wait "${T_LOGS}" 30 || true
  ab::task::wait "${T_DESC}" 30 || true

  local logs; logs="$(ab::task::output "${T_LOGS}")"
  local desc; desc="$(ab::task::output "${T_DESC}")"

  printf '\n--- Last 100 log lines for %s ---\n%s\n' "${service}" "${logs}" \
    >> "/var/log/incidents/${service}.log"
  printf '\n--- kubectl describe for %s ---\n%s\n' "${service}" "${desc}" \
    >> "/var/log/incidents/${service}.log"

  ab::log::info "Diagnostics saved to /var/log/incidents/${service}.log"
}

mkdir -p /var/log/incidents

ab::log::info "Incident monitor started (check interval: ${CHECK_INTERVAL}s)"

while true; do
  while IFS=: read -r service url; do
    [[ -z "${service}" || "${service}" =~ ^#.* ]] && continue

    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "${url}" 2>/dev/null || echo ERR)"
    if [[ "${code}" != "200" ]]; then
      on_incident_detected "${service}" "${code}"
    fi
  done < "${SERVICES_FILE}"

  sleep "${CHECK_INTERVAL}"
done
```
