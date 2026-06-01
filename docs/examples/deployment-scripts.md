# Example: Deployment Scripts

Production-ready deployment automation using AstraBash.

---

## Blue-Green Deployment

```bash
#!/usr/bin/env bash
# blue-green-deploy.sh — zero-downtime blue-green deployment
set -euo pipefail

source astrabash.sh
ab::import log http retry notify

SERVICE="${1:?Usage: blue-green-deploy.sh SERVICE VERSION}"
VERSION="${2:?Usage: blue-green-deploy.sh SERVICE VERSION}"
NAMESPACE="${NAMESPACE:-production}"
HEALTH_URL="${HEALTH_URL:-https://api.example.com/health}"
DEPLOY_TIMEOUT="${DEPLOY_TIMEOUT:-300}"

ab::log::section "Blue-Green Deployment"
ab::log::info "Service:   ${SERVICE}"
ab::log::info "Version:   ${VERSION}"
ab::log::info "Namespace: ${NAMESPACE}"

# Prevent concurrent deployments to same namespace
if ! ab::lock::acquire "deploy_${NAMESPACE}" 0; then
  ab::log::fatal "Another deployment to ${NAMESPACE} is already running"
fi
trap 'ab::lock::release "deploy_${NAMESPACE}"; ab::log::warn "Lock released"' EXIT

start_ms="$(ab::compat::hrtime_ms)"

# Determine current and target slots
current_slot="$(kubectl get service "${SERVICE}" \
  -n "${NAMESPACE}" \
  -o jsonpath='{.spec.selector.slot}' 2>/dev/null || echo "blue")"

if [[ "${current_slot}" == "blue" ]]; then
  target_slot="green"
else
  target_slot="blue"
fi

ab::log::info "Current slot: ${current_slot} → Target slot: ${target_slot}"

# Deploy to target slot
ab::log::info "Deploying ${SERVICE}:${VERSION} to ${target_slot} slot..."
kubectl set image "deployment/${SERVICE}-${target_slot}" \
  "${SERVICE}=${SERVICE}:${VERSION}" \
  --namespace="${NAMESPACE}"

# Wait for rollout
ab::log::info "Waiting for rollout (timeout: ${DEPLOY_TIMEOUT}s)..."
kubectl rollout status "deployment/${SERVICE}-${target_slot}" \
  --namespace="${NAMESPACE}" \
  --timeout="${DEPLOY_TIMEOUT}s"

# Health check on new slot
target_url="$(kubectl get service "${SERVICE}-${target_slot}" \
  -n "${NAMESPACE}" \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)"

if [[ -n "${target_url}" ]]; then
  ab::log::info "Health-checking new slot at ${target_url}..."
  ab::retry::run --attempts 20 --delay 5 \
    bash -c "ab::http::status_code 'http://${target_url}/health' | grep -q '^200$'"
  ab::log::success "New slot is healthy"
fi

# Switch traffic
ab::log::info "Switching traffic to ${target_slot}..."
kubectl patch service "${SERVICE}" \
  -n "${NAMESPACE}" \
  --type=json \
  -p "[{\"op\":\"replace\",\"path\":\"/spec/selector/slot\",\"value\":\"${target_slot}\"}]"

# Verify traffic switch
ab::log::info "Verifying traffic switch..."
ab::retry::run --attempts 10 --delay 3 \
  bash -c "ab::http::status_code '${HEALTH_URL}' | grep -q '^200$'"

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::success "Deployment complete in $(ab::format::duration_ms "${elapsed}")"
ab::log::info "Active slot: ${target_slot}"

ab::notify::success "Deployment Complete" \
  "${SERVICE}:${VERSION} → ${NAMESPACE} (${target_slot})"

ab::lock::release "deploy_${NAMESPACE}"
trap - EXIT
```

---

## Database Migration Runner

```bash
#!/usr/bin/env bash
# db-migrate.sh — safe database migration with backup and rollback
set -euo pipefail

source astrabash.sh
ab::import log store

DB_URL="${DATABASE_URL:?DATABASE_URL is required}"
MIGRATIONS_DIR="${MIGRATIONS_DIR:-migrations}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/db}"

ab::log::section "Database Migration"

# Record migration state
STATE_KEY="db_migration_$(echo "${DB_URL}" | md5sum | cut -d' ' -f1)"

get_current_version() {
  psql "${DB_URL}" -tAc "SELECT version FROM schema_migrations ORDER BY id DESC LIMIT 1" 2>/dev/null || echo "0"
}

# Find pending migrations
current="$(get_current_version)"
ab::log::info "Current schema version: ${current}"

mapfile -t pending < <(
  find "${MIGRATIONS_DIR}" -name '*.sql' -type f | sort | \
  awk -F/ '{print $NF}' | \
  awk -F_ '{if ($1 > "'"${current}"'") print}' | sort
)

if [[ "${#pending[@]}" -eq 0 ]]; then
  ab::log::success "No pending migrations"
  exit 0
fi

ab::log::info "Pending migrations: ${#pending[@]}"
printf '%s\n' "${pending[@]}" | while read -r m; do
  ab::log::info "  → ${m}"
done

# Backup before migrating
if [[ -n "${BACKUP_DIR}" ]]; then
  ab::log::info "Creating backup..."
  mkdir -p "${BACKUP_DIR}"
  BACKUP_FILE="${BACKUP_DIR}/pre-migration-$(date +%Y%m%d-%H%M%S).dump"
  pg_dump "${DB_URL}" -Fc -f "${BACKUP_FILE}"
  ab::log::success "Backup created: ${BACKUP_FILE}"
  ab::store::set "${STATE_KEY}_backup" "${BACKUP_FILE}" 86400
fi

# Apply migrations
applied=0
for migration in "${pending[@]}"; do
  ab::log::info "Applying: ${migration}..."

  if psql "${DB_URL}" -f "${MIGRATIONS_DIR}/${migration}"; then
    applied=$(( applied + 1 ))
    ab::log::success "Applied: ${migration}"
  else
    ab::log::error "Migration failed: ${migration}"

    if [[ -f "${BACKUP_FILE:-}" ]]; then
      ab::log::warn "Rolling back from backup: ${BACKUP_FILE}"
      pg_restore "${DB_URL}" -c -d "${DB_URL%%/*}" "${BACKUP_FILE}" || true
    fi

    ab::log::fatal "Migration aborted — ${applied} migrations applied before failure"
  fi
done

new_version="$(get_current_version)"
ab::log::success "Migration complete: ${current} → ${new_version} (${applied} applied)"
```

---

## Multi-Environment Release Orchestrator

```bash
#!/usr/bin/env bash
# release-pipeline.sh — staged release across environments
set -euo pipefail

source astrabash.sh
ab::import log http notify task

SERVICE="${1:?Usage: release-pipeline.sh SERVICE VERSION}"
VERSION="${2:?Usage: release-pipeline.sh SERVICE VERSION}"

ENVS=("staging" "canary" "production")
HEALTH_BASE_URL="${HEALTH_BASE_URL:-https://health.example.com}"
CANARY_WAIT="${CANARY_WAIT:-300}"  # 5 minutes at canary

ab::log::section "Release Pipeline: ${SERVICE} v${VERSION}"

deploy_to_env() {
  local env="$1"
  local service="$2"
  local version="$3"

  ab::log::info "Deploying to ${env}..."

  # Deploy (replace with your actual deployment command)
  kubectl set image "deployment/${service}" \
    "${service}=${service}:${version}" \
    --namespace="${env}"

  kubectl rollout status "deployment/${service}" \
    --namespace="${env}" \
    --timeout=180s

  # Wait for health
  local health_url="${HEALTH_BASE_URL}/${env}/${service}/health"
  ab::retry::run --attempts 30 --delay 5 \
    bash -c "ab::http::status_code '${health_url}' | grep -q '^200$'"

  ab::log::success "Deployed to ${env}"
}

# Gate: verify environment health before proceeding
verify_env() {
  local env="$1"
  local metrics_url="${HEALTH_BASE_URL}/${env}/metrics"
  local error_rate

  error_rate="$(ab::http::get "${metrics_url}" | \
    jq -r '.error_rate // 0' 2>/dev/null || echo "0")"

  if (( $(echo "${error_rate} > 0.01" | bc -l) )); then
    ab::log::error "${env} error rate too high: ${error_rate}"
    return 1
  fi

  ab::log::success "${env} metrics OK (error rate: ${error_rate})"
}

# Pipeline execution
for env in "${ENVS[@]}"; do
  ab::log::section "Stage: ${env}"

  deploy_to_env "${env}" "${SERVICE}" "${VERSION}"

  if [[ "${env}" == "canary" ]]; then
    ab::log::info "Observing canary for ${CANARY_WAIT}s..."
    sleep "${CANARY_WAIT}"
    verify_env "${env}" || ab::log::fatal "Canary failed — halting release"
  fi

  ab::log::success "Stage ${env}: PASSED"
done

ab::log::section "Release Complete"
ab::log::success "${SERVICE} v${VERSION} released to all environments"
ab::notify::success "Release Complete" "${SERVICE} v${VERSION} is live"
```
