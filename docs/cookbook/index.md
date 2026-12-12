# Cookbook

Real-world, production-grade examples for common automation tasks.

---

> **Arabic cookbook | كتاب الوصفات:** a complete Arabic-language cookbook with 26
> fully-executed recipes lives in [كتاب الوصفات](ar.md) — every script verified
> by running it before publishing.

## Recipes by Category

- [File Processing](#file-processing)
- [Network & API](#network--api)
- [DevOps & CI/CD](#devops--cicd)
- [System Administration](#system-administration)
- [Parallel Execution](#parallel-execution)
- [Logging & Monitoring](#logging--monitoring)
- [Data Processing](#data-processing)
- [Git Automation](#git-automation)
- [Docker Workflows](#docker-workflows)

---

## File Processing

### Batch Process Files in Parallel

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log arr

# Find all CSV files
ab::arr::push csv_files $(find /data -name '*.csv' -type f)
count="$(ab::arr::length csv_files)"
ab::log::info "Found ${count} files to process"

# Process in parallel (4 workers)
declare -a task_ids=()
ab::arr::each csv_files process_one_file() {
  local file="$1"
  ab::task::run_async bash -c "
    ab::import log
    ab::log::info 'Processing ${file}...'
    # ... actual processing ...
    sort '${file}' -o '${file}.sorted'
    ab::log::success 'Done: ${file}'
  "
  task_ids+=("${_AB_TASK_LAST_ID}")
}

# Wait for all tasks
for tid in "${task_ids[@]}"; do
  ab::task::wait "${tid}"
  if ab::task::is_failed "${tid}"; then
    ab::log::error "Task ${tid} failed: $(ab::task::output "${tid}")"
  fi
done

ab::log::success "All ${count} files processed"
```

### Safe Concurrent File Writes

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

LOG_FILE="/var/log/myapp/combined.log"
export AB_LOCK_DIR="/var/run/myapp/locks"

append_log_safely() {
  local message="$1"
  if ab::lock::acquire "logfile" 5; then
    printf '%s %s\n' "$(date -Iseconds)" "${message}" >> "${LOG_FILE}"
    ab::lock::release "logfile"
  else
    ab::log::error "Could not acquire log lock — message dropped: ${message}"
  fi
}

# Usable from multiple concurrent processes
append_log_safely "Server started"
```

### Find and Process Large Files

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log format store

# Cache expensive find results
CACHE_KEY="large_files_$(date +%Y%m%d)"

if ab::store::has "${CACHE_KEY}"; then
  ab::log::info "Using cached file list"
  mapfile -t large_files < <(ab::store::get "${CACHE_KEY}")
else
  ab::log::info "Scanning for large files..."
  mapfile -t large_files < <(find /data -type f -size +100M)
  ab::store::set "${CACHE_KEY}" "$(printf '%s\n' "${large_files[@]}")" 3600
fi

for file in "${large_files[@]}"; do
  size="$(ab::format::bytes "$(wc -c < "${file}")")"
  ab::log::info "Large file: ${file} (${size})"
done
```

---

## Network & API

### Robust HTTP Polling

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log http retry

check_service() {
  local url="$1"
  local code
  code="$(ab::http::status_code "${url}")"
  [[ "${code}" == "200" ]]
}

wait_for_service() {
  local url="$1"
  local max_wait="${2:-60}"

  ab::log::info "Waiting for ${url} to be healthy (up to ${max_wait}s)..."

  ab::retry::run \
    --attempts 30 \
    --delay 2 \
    --timeout "${max_wait}" \
    check_service "${url}"

  ab::log::success "Service is healthy: ${url}"
}

wait_for_service "https://api.example.com/health"
```

### Fetch and Parse JSON API

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log http json

API_URL="https://api.github.com/repos/Alqudimi/AstraBash"
TOKEN="${GITHUB_TOKEN:-}"

headers=("Accept: application/vnd.github.v3+json")
[[ -n "${TOKEN}" ]] && headers+=("Authorization: token ${TOKEN}")

ab::log::info "Fetching repository info..."
response="$(ab::http::get "${API_URL}" "${headers[@]}")"

name="$(ab::json::get "${response}" ".name")"
stars="$(ab::json::get "${response}" ".stargazers_count")"
forks="$(ab::json::get "${response}" ".forks_count")"

ab::log::success "Repo: ${name} | Stars: ${stars} | Forks: ${forks}"
```

### Parallel API Calls

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log http json

endpoints=(
  "https://api.example.com/users"
  "https://api.example.com/orders"
  "https://api.example.com/products"
  "https://api.example.com/analytics"
)

declare -A task_map=()

# Start all requests in parallel
for endpoint in "${endpoints[@]}"; do
  ab::task::run_async ab::http::get "${endpoint}"
  task_map["${endpoint}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
for endpoint in "${endpoints[@]}"; do
  tid="${task_map[${endpoint}]}"
  ab::task::wait "${tid}"

  if ab::task::is_done "${tid}"; then
    data="$(ab::task::output "${tid}")"
    count="$(ab::json::get "${data}" ".count" 2>/dev/null || echo "?")"
    ab::log::success "${endpoint}: ${count} records"
  else
    ab::log::error "${endpoint}: request failed"
  fi
done
```

---

## DevOps & CI/CD

### Complete Deployment Script

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log str time notify

ENVIRONMENT="${1:?Usage: deploy.sh ENVIRONMENT}"
SERVICE="${2:?Usage: deploy.sh ENVIRONMENT SERVICE}"
VERSION="${3:-latest}"

ab::log::section "Deployment: ${SERVICE} → ${ENVIRONMENT}"
start_ms="$(ab::compat::hrtime_ms)"

# Validate environment
case "${ENVIRONMENT}" in
  staging|production) ;;
  *) ab::log::fatal "Unknown environment: ${ENVIRONMENT}" ;;
esac

# Pre-deployment checks
ab::log::info "Running pre-deployment checks..."
if ! ab::lock::acquire "deploy_${ENVIRONMENT}" 30; then
  ab::log::fatal "Another deployment to ${ENVIRONMENT} is in progress"
fi

trap 'ab::lock::release "deploy_${ENVIRONMENT}"; ab::log::warn "Deployment interrupted"' EXIT

# Build
ab::log::info "Building ${SERVICE}:${VERSION}..."
docker build -t "${SERVICE}:${VERSION}" .

# Test
ab::log::info "Running smoke tests..."
bash tests/smoke.sh "${SERVICE}:${VERSION}"

# Deploy
ab::log::info "Deploying to ${ENVIRONMENT}..."
kubectl set image "deployment/${SERVICE}" \
  "${SERVICE}=${SERVICE}:${VERSION}" \
  --namespace="${ENVIRONMENT}"

# Verify rollout
ab::log::info "Waiting for rollout to complete..."
kubectl rollout status "deployment/${SERVICE}" \
  --namespace="${ENVIRONMENT}" \
  --timeout=300s

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::success "Deployed ${SERVICE}:${VERSION} → ${ENVIRONMENT} in ${elapsed}ms"

ab::notify::success "Deployment complete" \
  "${SERVICE}:${VERSION} → ${ENVIRONMENT}"

ab::lock::release "deploy_${ENVIRONMENT}"
trap - EXIT
```

### CI Health Check Script

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log assert http

BASE_URL="${1:-http://localhost:8080}"

ab::log::section "Health Checks: ${BASE_URL}"

# API endpoints
check_endpoint() {
  local path="$1"
  local expected_code="${2:-200}"
  local code
  code="$(ab::http::status_code "${BASE_URL}${path}")"
  ab::assert::equals "${expected_code}" "${code}" "GET ${path} → ${code}"
}

check_endpoint "/health"          200
check_endpoint "/api/v1/status"   200
check_endpoint "/api/v1/version"  200
check_endpoint "/nonexistent"     404

ab::log::success "All health checks passed"
```

### Release Automation

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log git str

# Validate we're on main branch
branch="$(ab::git::branch)"
ab::assert::equals "main" "${branch}" "Must be on main branch"

# Validate working tree is clean
if ! ab::git::is_clean; then
  ab::log::fatal "Working tree has uncommitted changes"
fi

# Get current version
CURRENT_VERSION="$(grep 'AB_VERSION=' astrabash.sh | head -1 | cut -d'"' -f2)"
ab::log::info "Current version: ${CURRENT_VERSION}"

# Read new version from argument or prompt
NEW_VERSION="${1:-}"
if [[ -z "${NEW_VERSION}" ]]; then
  read -r -p "Enter new version (current: ${CURRENT_VERSION}): " NEW_VERSION
fi

ab::log::info "Releasing version: ${NEW_VERSION}"

# Update version in astrabash.sh
sed -i "s/AB_VERSION=\"${CURRENT_VERSION}\"/AB_VERSION=\"${NEW_VERSION}\"/" astrabash.sh

# Run QA
ab::log::info "Running full QA pipeline..."
make qa

# Build release
ab::log::info "Building release archive..."
make release

# Commit and tag
ab::git::commit -am "chore: release v${NEW_VERSION}"
ab::git::tag "v${NEW_VERSION}" "Release v${NEW_VERSION}"

ab::log::success "Release v${NEW_VERSION} ready — push and create GitHub release"
```

---

## System Administration

### System Monitoring Dashboard

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log format store sys

monitor_loop() {
  local interval="${1:-60}"

  while true; do
    ab::log::section "System Monitor — $(date)"

    # CPU (1-minute load average)
    cpu_load="$(awk '{print $1}' /proc/loadavg)"
    ab::log::info "Load avg: ${cpu_load}"

    # Memory
    mem_total="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
    mem_avail="$(awk '/MemAvailable/ {print $2}' /proc/meminfo)"
    mem_used=$(( mem_total - mem_avail ))
    mem_pct="$(ab::format::percent "${mem_used}" "${mem_total}")"
    ab::log::info "Memory: $(ab::format::bytes $(( mem_used * 1024 ))) / $(ab::format::bytes $(( mem_total * 1024 ))) (${mem_pct})"

    # Disk usage
    disk_usage="$(df -h / | awk 'NR==2 {print $5, "used of", $2}')"
    ab::log::info "Disk: ${disk_usage}"

    # Store metrics
    ab::store::set "monitor:cpu_load"    "${cpu_load}"    "${interval}"
    ab::store::set "monitor:mem_pct"     "${mem_pct}"     "${interval}"

    sleep "${interval}"
  done
}

monitor_loop 30
```

### Service Watchdog

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log notify retry

SERVICE_NAME="${1:?Usage: watchdog.sh SERVICE_NAME}"
RESTART_CMD="${2:-systemctl restart ${SERVICE_NAME}}"

is_running() {
  systemctl is-active --quiet "${SERVICE_NAME}"
}

on_failure() {
  ab::log::error "${SERVICE_NAME} is DOWN — attempting restart"
  ab::notify::error "Service Down" "${SERVICE_NAME} is not running"

  if eval "${RESTART_CMD}"; then
    ab::log::success "${SERVICE_NAME} restarted"
    ab::notify::success "Service Restarted" "${SERVICE_NAME} is back online"
  else
    ab::log::fatal "${SERVICE_NAME} restart failed"
  fi
}

ab::log::info "Watching ${SERVICE_NAME}..."

while true; do
  if ! is_running; then
    on_failure
  fi
  sleep 30
done
```

---

## Parallel Execution

### Map-Reduce Over Files

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log math

# Count lines in all log files in parallel
log_dir="${1:-/var/log}"
declare -A task_map=()

# Map phase — start one task per file
while IFS= read -r logfile; do
  ab::task::run_async wc -l "${logfile}"
  task_map["${logfile}"]="${_AB_TASK_LAST_ID}"
done < <(find "${log_dir}" -name '*.log' -type f)

# Reduce phase — sum all results
total_lines=0
for logfile in "${!task_map[@]}"; do
  tid="${task_map[${logfile}]}"
  ab::task::wait "${tid}"
  lines="$(ab::task::output "${tid}" | awk '{print $1}')"
  total_lines=$(( total_lines + lines ))
  ab::log::info "${logfile}: ${lines} lines"
done

ab::log::success "Total log lines: $(ab::format::number "${total_lines}")"
```

### Worker Pool for HTTP Requests

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

URLs=(
  "https://api.service1.com/health"
  "https://api.service2.com/health"
  "https://api.service3.com/health"
  "https://api.service4.com/health"
  "https://api.service5.com/health"
  "https://api.service6.com/health"
)

check_url() {
  local url="$1"
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' "${url}" 2>/dev/null)"
  printf '%s %s\n' "${url}" "${code}"
}
export -f check_url

# Check all URLs with 3 concurrent workers
printf '%s\n' "${URLs[@]}" | ab::task::run_pool 3 check_url
```

---

## Git Automation

### Automated Repository Analysis

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log git format

ab::log::section "Repository Analysis"

# Basic stats
commit_count="$(git rev-list --count HEAD)"
branch_count="$(git branch -r | wc -l)"
tag_count="$(git tag | wc -l)"
first_commit="$(git log --reverse --format='%ai' | head -1 | cut -d' ' -f1)"
last_commit="$(git log -1 --format='%ai' | cut -d' ' -f1)"

ab::log::info "Commits:       $(ab::format::number "${commit_count}")"
ab::log::info "Remote branches: ${branch_count}"
ab::log::info "Tags:          ${tag_count}"
ab::log::info "First commit:  ${first_commit}"
ab::log::info "Last commit:   ${last_commit}"

# Top contributors
ab::log::section "Top Contributors"
git log --format='%an' | sort | uniq -c | sort -rn | head -10

# File churn
ab::log::section "Most Changed Files"
git log --name-only --format='' | sort | uniq -c | sort -rn | head -10
```

---

## Docker Workflows

### Multi-Service Docker Build

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

REGISTRY="${DOCKER_REGISTRY:-docker.io}"
TAG="${VERSION:-latest}"

services=(api worker frontend)

build_service() {
  local service="$1"
  local image="${REGISTRY}/myapp-${service}:${TAG}"

  ab::log::info "Building ${image}..."
  if docker build -t "${image}" \
    --file "services/${service}/Dockerfile" \
    --build-arg "VERSION=${TAG}" \
    "services/${service}/" 2>&1; then
    printf '%s OK\n' "${service}"
  else
    printf '%s FAILED\n' "${service}"
    return 1
  fi
}
export -f build_service
export REGISTRY TAG

start_ms="$(ab::compat::hrtime_ms)"

declare -A task_map=()
for svc in "${services[@]}"; do
  ab::task::run_async build_service "${svc}"
  task_map["${svc}"]="${_AB_TASK_LAST_ID}"
done

failed=0
for svc in "${services[@]}"; do
  tid="${task_map[${svc}]}"
  ab::task::wait "${tid}"
  result="$(ab::task::output "${tid}")"

  if ab::task::is_failed "${tid}"; then
    ab::log::error "Build failed: ${svc}"
    failed=$(( failed + 1 ))
  else
    ab::log::success "Built: ${svc}"
  fi
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::info "Total build time: $(ab::format::duration_ms "${elapsed}")"

[[ "${failed}" -eq 0 ]] || ab::log::fatal "${failed} service(s) failed to build"
ab::log::success "All ${#services[@]} services built successfully"
```
