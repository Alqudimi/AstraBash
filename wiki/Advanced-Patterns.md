# Advanced Patterns

> Deep-dive patterns for power users. These recipes solve complex real-world problems
> using AstraBash's full capability stack.

---

## Table of Contents

- [1. Layered Configuration System](#1-layered-configuration-system)
- [2. Self-Healing Scripts](#2-self-healing-scripts)
- [3. Event-Driven Architecture](#3-event-driven-architecture)
- [4. Leader Election with Locks](#4-leader-election-with-locks)
- [5. Distributed Work Queue](#5-distributed-work-queue)
- [6. Multi-Stage Pipeline with Fan-Out/Fan-In](#6-multi-stage-pipeline-with-fan-outfan-in)
- [7. Plugin-Based Extension System](#7-plugin-based-extension-system)
- [8. Dynamic Module Loading](#8-dynamic-module-loading)
- [9. Zero-Downtime Hot Reload](#9-zero-downtime-hot-reload)
- [10. Recursive Task Tree](#10-recursive-task-tree)

---

## 1. Layered Configuration System

Build configs that merge defaults → file → environment → CLI args (later layers win):

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log str arr dotenv

# Configuration with layer precedence
declare -A CONFIG=()

load_config() {
  local env="${1:-development}"

  # ── Layer 1: Compiled-in defaults (lowest priority) ──────────────────────
  CONFIG=(
    [db_host]="localhost"
    [db_port]="5432"
    [db_name]="myapp_${env}"
    [log_level]="info"
    [workers]="4"
    [timeout]="30"
    [cache_ttl]="3600"
  )

  # ── Layer 2: Base config file ─────────────────────────────────────────────
  _load_ini_layer "config/base.ini"

  # ── Layer 3: Environment config file ─────────────────────────────────────
  _load_ini_layer "config/${env}.ini"

  # ── Layer 4: .env file ────────────────────────────────────────────────────
  ab::error::suppress ab::dotenv::load ".env.${env}"

  # ── Layer 5: Individual environment variables (highest priority) ──────────
  [[ -n "${DB_HOST:-}"    ]] && CONFIG[db_host]="${DB_HOST}"
  [[ -n "${DB_PORT:-}"    ]] && CONFIG[db_port]="${DB_PORT}"
  [[ -n "${DB_NAME:-}"    ]] && CONFIG[db_name]="${DB_NAME}"
  [[ -n "${LOG_LEVEL:-}"  ]] && CONFIG[log_level]="${LOG_LEVEL}"
  [[ -n "${WORKERS:-}"    ]] && CONFIG[workers]="${WORKERS}"

  ab::log::debug "Config loaded (env=${env}, keys=${#CONFIG[@]})"
}

_load_ini_layer() {
  local file="$1"
  [[ -f "${file}" ]] || return 0

  while IFS='=' read -r key value; do
    [[ -z "${key}" || "${key}" =~ ^[[:space:]]*# ]] && continue
    key="$(ab::str::trim "${key}")"
    value="$(ab::str::trim "${value}")"
    CONFIG["${key}"]="${value}"
  done < "${file}"

  ab::log::debug "Loaded config layer: ${file}"
}

# Access config values
config_get() {
  local key="${1:?}"
  local default="${2:-}"
  local value="${CONFIG[${key}]:-${default}}"
  if [[ -z "${value}" && -z "${default}" ]]; then
    ab::error::throw "Required config key missing: ${key}"
  fi
  printf '%s' "${value}"
}

# Usage
load_config "${APP_ENV:-development}"

DB_URL="postgres://$(config_get db_host):$(config_get db_port)/$(config_get db_name)"
ab::log::info "Database: ${DB_URL}"
ab::log::info "Workers: $(config_get workers)"
```

---

## 2. Self-Healing Scripts

Detect and recover from common failures automatically:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log retry http

# ── Service health monitoring and auto-recovery ────────────────────────────
ensure_service_ready() {
  local service_name="$1"
  local health_url="$2"
  local restart_cmd="${3:-}"
  local max_wait_secs="${4:-120}"

  # Check if already healthy
  if ab::retry::run --attempts 1 --timeout 5 \
      bash -c "ab::http::status_code '${health_url}' | grep -q '^200$'" 2>/dev/null; then
    ab::log::debug "${service_name} already healthy"
    return 0
  fi

  ab::log::warn "${service_name} not responding"

  # Attempt restart if command provided
  if [[ -n "${restart_cmd}" ]]; then
    ab::log::info "Attempting to restart ${service_name}..."
    eval "${restart_cmd}" || ab::log::warn "Restart command failed"
    sleep 5
  fi

  # Wait for recovery
  ab::log::info "Waiting for ${service_name} to become healthy (max ${max_wait_secs}s)..."
  if ab::retry::run \
      --attempts $(( max_wait_secs / 5 )) \
      --delay 5 \
      --timeout "${max_wait_secs}" \
      bash -c "ab::http::status_code '${health_url}' | grep -q '^200$'" 2>/dev/null; then
    ab::log::success "${service_name} is healthy"
    return 0
  fi

  ab::error::throw "${service_name} failed to recover after ${max_wait_secs}s"
}

# Self-heal all dependencies before running main logic
ensure_service_ready "Database"  "http://db-proxy/health"      "systemctl restart postgresql" 60
ensure_service_ready "Redis"     "http://redis-proxy/health"   "systemctl restart redis"      30
ensure_service_ready "API"       "https://api.example.com/health" ""                          30

ab::log::success "All dependencies healthy — proceeding"
```

---

## 3. Event-Driven Architecture

Use events to decouple components:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log http json task

# ── Define event names as constants ──────────────────────────────────────────
readonly EVT_USER_CREATED="APP_USER_CREATED"
readonly EVT_USER_DELETED="APP_USER_DELETED"
readonly EVT_ORDER_PLACED="APP_ORDER_PLACED"
readonly EVT_ORDER_SHIPPED="APP_ORDER_SHIPPED"
readonly EVT_PAYMENT_FAILED="APP_PAYMENT_FAILED"

# ── Handlers ─────────────────────────────────────────────────────────────────

# User created: send welcome email
on_user_created_email() {
  local user_id="$1" email="$2" name="$3"
  ab::task::run_async bash -c "
    ab::http::post '${MAIL_API}/send' \
      '{\"to\":\"${email}\",\"template\":\"welcome\",\"name\":\"${name}\"}' \
      'Authorization: Bearer ${MAIL_API_KEY}'
  " 2>/dev/null || true
}

# User created: provision default resources
on_user_created_provision() {
  local user_id="$1"
  ab::task::run_async bash -c "
    ab::http::post '${PROVISIONING_API}/users/${user_id}/provision' '{}' \
      'Authorization: Bearer ${PROVISIONING_KEY}'
  " 2>/dev/null || true
}

# Order placed: reserve inventory
on_order_placed_inventory() {
  local order_id="$1" user_id="$2"
  ab::log::info "Reserving inventory for order ${order_id}"
  ab::http::post "${INVENTORY_API}/reserve" \
    "{\"order_id\":\"${order_id}\"}" \
    "Authorization: Bearer ${INVENTORY_KEY}" &>/dev/null || true
}

# Payment failed: notify user + fraud check
on_payment_failed() {
  local user_id="$1" amount="$2" reason="$3"
  ab::log::warn "Payment failed: user=${user_id} amount=${amount} reason=${reason}"
  ab::events::emit_async "NOTIFICATION_SEND" "${user_id}" "payment_failed" "${reason}"
  ab::events::emit_async "FRAUD_CHECK" "${user_id}" "${amount}"
}

# ── Subscribe ─────────────────────────────────────────────────────────────────
ab::events::on "${EVT_USER_CREATED}"   on_user_created_email
ab::events::on "${EVT_USER_CREATED}"   on_user_created_provision
ab::events::on "${EVT_ORDER_PLACED}"   on_order_placed_inventory
ab::events::on "${EVT_PAYMENT_FAILED}" on_payment_failed

# ── Domain functions ──────────────────────────────────────────────────────────
create_user() {
  local name="$1" email="$2"
  local user_id; user_id="$(generate_uuid)"

  # Do the core work
  db_insert_user "${user_id}" "${name}" "${email}"

  # Emit event — all handlers run automatically
  ab::events::emit "${EVT_USER_CREATED}" "${user_id}" "${email}" "${name}"
  printf '%s' "${user_id}"
}

place_order() {
  local user_id="$1"; shift
  local items=( "$@" )
  local order_id; order_id="$(generate_uuid)"

  db_insert_order "${order_id}" "${user_id}" "${items[@]}"
  ab::events::emit "${EVT_ORDER_PLACED}" "${order_id}" "${user_id}"
  printf '%s' "${order_id}"
}
```

---

## 4. Leader Election with Locks

Elect a leader among concurrent processes:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

export AB_LOCK_DIR="/var/run/myapp/election"
mkdir -p "${AB_LOCK_DIR}"

LEADER_LOCK="cluster_leader"
LEASE_TTL=30   # leader holds lock for 30 seconds

am_leader=false

try_become_leader() {
  if ab::lock::try_acquire "${LEADER_LOCK}"; then
    am_leader=true
    ab::log::info "Elected as LEADER (PID $$)"
    return 0
  fi

  local holder_pid; holder_pid="$(cat "${AB_LOCK_DIR}/${LEADER_LOCK}.lock/pid" 2>/dev/null || echo '?')"
  ab::log::info "FOLLOWER — current leader PID: ${holder_pid}"
  return 1
}

leader_work() {
  ab::log::info "Running leader-only task: sync cluster state"
  sync_cluster_state
  run_scheduled_maintenance
}

follower_work() {
  ab::log::info "Running follower work: serving requests"
  serve_read_requests
}

# Main election loop
cleanup() {
  if "${am_leader}"; then
    ab::lock::release "${LEADER_LOCK}" 2>/dev/null || true
    ab::log::info "Released leadership"
  fi
}
ab::signal::on EXIT cleanup
ab::signal::on SIGTERM cleanup

while true; do
  if try_become_leader; then
    # I'm the leader — do leader work, then relinquish
    leader_work

    # Re-run election loop every LEASE_TTL/2 seconds (heartbeat)
    sleep $(( LEASE_TTL / 2 ))
    ab::lock::release "${LEADER_LOCK}" || true
    am_leader=false
  else
    # I'm a follower — do follower work
    follower_work
    sleep 5   # check leadership again in 5 seconds
  fi
done
```

---

## 5. Distributed Work Queue

Process work items reliably with multiple workers:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log task format

export AB_LOCK_DIR="/var/run/work-queue/locks"
mkdir -p "${AB_LOCK_DIR}"

QUEUE_DIR="/var/run/work-queue/pending"
PROCESSING_DIR="/var/run/work-queue/processing"
DONE_DIR="/var/run/work-queue/done"
FAILED_DIR="/var/run/work-queue/failed"

for dir in "${QUEUE_DIR}" "${PROCESSING_DIR}" "${DONE_DIR}" "${FAILED_DIR}"; do
  mkdir -p "${dir}"
done

# Enqueue a work item
enqueue() {
  local payload="${1:?}"
  local item_id; item_id="$(date +%s%N)"
  printf '%s' "${payload}" > "${QUEUE_DIR}/${item_id}.json"
  ab::log::debug "Enqueued item: ${item_id}"
  printf '%s' "${item_id}"
}

# Worker: process one item
process_next_item() {
  local worker_id="${1:?}"

  # Find the oldest pending item
  local item_file; item_file="$(find "${QUEUE_DIR}" -name '*.json' -type f | sort | head -1)"
  [[ -z "${item_file}" ]] && return 1   # queue empty

  local item_id; item_id="$(basename "${item_file}" .json)"

  # Atomic claim: move to processing
  if ! ab::lock::try_acquire "item_${item_id}"; then
    return 1   # another worker got it
  fi

  mv "${item_file}" "${PROCESSING_DIR}/${item_id}.json" 2>/dev/null || {
    ab::lock::release "item_${item_id}" || true
    return 1   # already moved by another worker
  }

  ab::log::info "[worker-${worker_id}] Processing item: ${item_id}"

  # Do the work
  local payload; payload="$(cat "${PROCESSING_DIR}/${item_id}.json")"
  local success=true

  process_work_item "${payload}" || success=false

  # Mark outcome
  if "${success}"; then
    mv "${PROCESSING_DIR}/${item_id}.json" "${DONE_DIR}/${item_id}.json"
    ab::log::success "[worker-${worker_id}] Done: ${item_id}"
  else
    mv "${PROCESSING_DIR}/${item_id}.json" "${FAILED_DIR}/${item_id}.json"
    ab::log::error "[worker-${worker_id}] Failed: ${item_id}"
  fi

  ab::lock::release "item_${item_id}" || true
  return 0
}

# Run N workers in parallel
NUM_WORKERS="${1:-4}"
ab::log::info "Starting ${NUM_WORKERS} workers"

while true; do
  declare -a tids=()
  for i in $(seq 1 "${NUM_WORKERS}"); do
    ab::task::run_async process_next_item "${i}"
    tids+=( "${_AB_TASK_LAST_ID}" )
  done
  for tid in "${tids[@]}"; do
    ab::task::wait "${tid}" 60 || true
  done
  sleep 1
done
```

---

## 6. Multi-Stage Pipeline with Fan-Out/Fan-In

A data processing pipeline with parallel stages:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log task format

# Pipeline: fetch → validate → transform → load
# Each stage runs concurrently for all items

run_pipeline() {
  local input_file="${1:?}"
  declare -a items=()
  mapfile -t items < "${input_file}"

  local total="${#items[@]}"
  ab::log::info "Pipeline starting: ${total} items"
  local start_ms; start_ms="$(ab::compat::hrtime_ms)"

  # ── Stage 1: Fetch (parallel) ─────────────────────────────────────────────
  ab::log::info "Stage 1/3: Fetch"
  declare -a fetch_tids=()
  for item in "${items[@]}"; do
    ab::task::run_async fetch_item "${item}"
    fetch_tids+=( "${_AB_TASK_LAST_ID}" )
  done
  declare -a fetched=()
  for i in "${!items[@]}"; do
    if ab::task::wait "${fetch_tids[$i]}" 30; then
      fetched+=( "$(ab::task::output "${fetch_tids[$i]}")" )
    else
      ab::log::warn "Fetch failed for item: ${items[$i]}"
    fi
  done
  ab::log::success "Stage 1: ${#fetched[@]}/${total} fetched"

  # ── Stage 2: Validate + Transform (parallel) ──────────────────────────────
  ab::log::info "Stage 2/3: Validate + Transform"
  declare -a transform_tids=()
  for item_data in "${fetched[@]}"; do
    ab::task::run_async validate_and_transform "${item_data}"
    transform_tids+=( "${_AB_TASK_LAST_ID}" )
  done
  declare -a transformed=()
  for tid in "${transform_tids[@]}"; do
    if ab::task::wait "${tid}" 30 && ab::task::is_done "${tid}"; then
      transformed+=( "$(ab::task::output "${tid}")" )
    fi
  done
  ab::log::success "Stage 2: ${#transformed[@]}/${#fetched[@]} transformed"

  # ── Stage 3: Load (sequential — database writes) ──────────────────────────
  ab::log::info "Stage 3/3: Load"
  local loaded=0
  ab::lock::acquire "database_writer" 60

  for item_data in "${transformed[@]}"; do
    load_to_database "${item_data}" && loaded=$(( loaded + 1 )) || true
  done

  ab::lock::release "database_writer"
  ab::log::success "Stage 3: ${loaded}/${#transformed[@]} loaded"

  local elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
  ab::log::success "Pipeline complete: ${loaded}/${total} items in $(ab::format::duration_ms "${elapsed}")"
}
```

---

## 7. Plugin-Based Extension System

Design scripts that third parties can extend without modifying core:

```bash
#!/usr/bin/env bash
# extensible-build.sh
set -euo pipefail
source astrabash.sh
ab::import log

# ── Extension hook registry ───────────────────────────────────────────────────
declare -a _PRE_BUILD_HOOKS=()
declare -a _POST_BUILD_HOOKS=()
declare -a _ON_SUCCESS_HOOKS=()
declare -a _ON_FAILURE_HOOKS=()

register_pre_build()   { _PRE_BUILD_HOOKS+=("$1"); }
register_post_build()  { _POST_BUILD_HOOKS+=("$1"); }
register_on_success()  { _ON_SUCCESS_HOOKS+=("$1"); }
register_on_failure()  { _ON_FAILURE_HOOKS+=("$1"); }

run_hooks() {
  local phase="$1"; shift
  local -n hook_array="$1"; shift

  for hook in "${hook_array[@]:-}"; do
    ab::log::debug "Running ${phase} hook: ${hook}"
    "${hook}" "$@" || {
      ab::log::warn "Hook failed: ${hook} (continuing)"
    }
  done
}

# ── Load user extensions ──────────────────────────────────────────────────────
EXTENSIONS_DIR="${BUILD_EXTENSIONS_DIR:-${HOME}/.build-extensions}"
if [[ -d "${EXTENSIONS_DIR}" ]]; then
  for ext in "${EXTENSIONS_DIR}"/*.sh; do
    [[ -f "${ext}" ]] && source "${ext}" && ab::log::debug "Loaded extension: ${ext}"
  done
fi

# ── Build pipeline ────────────────────────────────────────────────────────────
build() {
  run_hooks "pre-build" _PRE_BUILD_HOOKS

  ab::log::info "Building..."
  if make build; then
    run_hooks "post-build" _POST_BUILD_HOOKS
    run_hooks "on-success" _ON_SUCCESS_HOOKS
    ab::log::success "Build succeeded"
  else
    run_hooks "on-failure" _ON_FAILURE_HOOKS "build"
    ab::error::throw "Build failed"
  fi
}

# ── Example extension: ~/.build-extensions/notify.sh ─────────────────────────
# on_build_success() { notify-send "Build succeeded" ""; }
# on_build_failure() { notify-send "Build FAILED" ""; }
# register_on_success on_build_success
# register_on_failure on_build_failure

build
```

---

## 8. Dynamic Module Loading

Load modules based on environment, capability, or feature flags:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

# ── Capability-based loading ──────────────────────────────────────────────────
if ab::capability::has docker; then
  ab::import docker
  ab::log::info "Docker support enabled"
  HAS_DOCKER=1
else
  ab::log::warn "Docker not available — container features disabled"
  HAS_DOCKER=0
fi

if ab::capability::has notify; then
  ab::import notify
  NOTIFY_CMD="ab::notify"
else
  NOTIFY_CMD="ab::log::info"   # fallback to logging
fi

# ── Feature-flag based loading ────────────────────────────────────────────────
if [[ "${FEATURE_METRICS:-0}" == "1" ]]; then
  ab::import bench
  ab::bench::start "main"
  ab::signal::on EXIT 'ab::bench::stop "main"; ab::bench::report'
fi

if [[ "${FEATURE_PROFILING:-0}" == "1" ]]; then
  AB_PROFILER_ENABLED=1
  ab::profiler::checkpoint "modules_loaded"
fi

# ── User module directory ─────────────────────────────────────────────────────
if [[ -d "${AB_USER_MODULES_DIR:-${HOME}/.local/share/astrabash/modules}" ]]; then
  export AB_MODULES_EXTRA="${HOME}/.local/share/astrabash/modules"
  ab::log::debug "Loaded user module directory: ${AB_MODULES_EXTRA}"
fi

# ── Lazy conditional import ───────────────────────────────────────────────────
get_json_data() {
  # Import json module only when first needed
  ab::registry::is_loaded json || ab::import json
  ab::json::get "$@"
}
```

---

## 9. Zero-Downtime Hot Reload

Reload configuration or modules without restarting:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log store

# Track configuration version
CONFIG_VERSION=0
CONFIG_HASH=""

reload_config() {
  local new_hash; new_hash="$(sha256sum config.sh | cut -d' ' -f1)"

  if [[ "${new_hash}" == "${CONFIG_HASH}" ]]; then
    ab::log::debug "Config unchanged (hash=${new_hash:0:8})"
    return 0
  fi

  ab::log::info "Config changed — reloading (hash=${new_hash:0:8})"

  # Validate before applying
  if ! bash -n config.sh; then
    ab::log::error "Config has syntax errors — keeping current config"
    return 1
  fi

  # Apply new config
  CONFIG_HASH="${new_hash}"
  CONFIG_VERSION=$(( CONFIG_VERSION + 1 ))
  source config.sh

  ab::events::emit "CONFIG_RELOADED" "${CONFIG_VERSION}"
  ab::log::success "Config reloaded (v${CONFIG_VERSION})"
}

# Hot-reload on SIGHUP
hot_reload() {
  ab::log::info "SIGHUP received — hot reloading"
  reload_config
}
ab::signal::on SIGHUP hot_reload

# Periodic auto-reload check
auto_reload_loop() {
  while true; do
    sleep 30
    reload_config || true
  done
}
ab::task::run_async auto_reload_loop
_AB_AUTO_RELOAD_TID="${_AB_TASK_LAST_ID}"

# Main application loop
ab::log::info "Starting with hot-reload enabled"
ab::log::info "Send SIGHUP to reload config: kill -HUP $$"
reload_config   # initial load

while true; do
  do_main_work
  sleep 1
done
```

---

## 10. Recursive Task Tree

Process hierarchical data with recursive parallelism:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log task format

# Process a directory tree, running tasks in parallel at each level
process_tree() {
  local dir="${1:?}"
  local depth="${2:-0}"
  local max_depth="${3:-5}"
  local indent; indent="$(printf '%*s' "$(( depth * 2 ))" '')"

  [[ "${depth}" -ge "${max_depth}" ]] && return 0

  ab::log::info "${indent}Processing: ${dir}"

  # ── Process files in this directory (parallel) ────────────────────────────
  declare -a file_tids=()
  while IFS= read -r file; do
    ab::task::run_async process_file "${file}"
    file_tids+=( "${_AB_TASK_LAST_ID}" )
  done < <(find "${dir}" -maxdepth 1 -type f | sort)

  # ── Recurse into subdirectories (parallel) ────────────────────────────────
  declare -a dir_tids=()
  while IFS= read -r subdir; do
    ab::task::run_async process_tree "${subdir}" "$(( depth + 1 ))" "${max_depth}"
    dir_tids+=( "${_AB_TASK_LAST_ID}" )
  done < <(find "${dir}" -maxdepth 1 -mindepth 1 -type d | sort)

  # ── Wait for all (files + subdirs) ────────────────────────────────────────
  local success=0 total=0
  for tid in "${file_tids[@]:-}" "${dir_tids[@]:-}"; do
    total=$(( total + 1 ))
    ab::task::wait "${tid}" 300 && success=$(( success + 1 )) || true
  done

  ab::log::debug "${indent}Done: ${success}/${total} tasks in ${dir}"
}

# Process entire tree in parallel
ab::log::info "Starting parallel tree processor"
START_MS="$(ab::compat::hrtime_ms)"

process_tree "${1:-.}"

ELAPSED=$(( $(ab::compat::hrtime_ms) - START_MS ))
ab::log::success "Tree processed in $(ab::format::duration_ms "${ELAPSED}")"
```
