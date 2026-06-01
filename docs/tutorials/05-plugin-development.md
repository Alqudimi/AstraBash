# Tutorial 5: Plugin Development

Build a complete AstraBash plugin from scratch. By the end of this tutorial, you will have a production-quality plugin with lifecycle hooks, event subscriptions, a public API, and tests.

**Prerequisites:** Complete tutorials 1–4. Familiarity with the module system.

---

## What We're Building

A **deployment tracker plugin** (`deploy-tracker`) that:
- Hooks into `BOOT_COMPLETE` to initialize
- Subscribes to custom `DEPLOY_STARTED` and `DEPLOY_FINISHED` events
- Maintains a deploy history in the store
- Sends desktop notifications on completion
- Exposes a public API for querying deploy history

---

## Step 1: Plugin Structure

Create the plugin directory:

```bash
mkdir -p plugins/deploy-tracker
```

Every plugin needs two files:
```
plugins/deploy-tracker/
  plugin.manifest    ← metadata and dependency declaration
  plugin.sh          ← implementation
```

---

## Step 2: The Manifest

```bash
cat > plugins/deploy-tracker/plugin.manifest << 'EOF'
#!/usr/bin/env bash
# Plugin manifest: deploy-tracker

AB_PLUGIN_ID="deploy-tracker"
AB_PLUGIN_VERSION="1.0.0"
AB_PLUGIN_DESCRIPTION="Tracks deployment history with events and notifications"
AB_PLUGIN_AUTHOR="Abdulaziz Alqudimi"
AB_PLUGIN_MIN_RUNTIME="2.3.0"

# Modules auto-imported before on_activate() runs
AB_PLUGIN_DEPS=("log" "store" "time" "format")

# Optional deps — graceful degradation if unavailable
AB_PLUGIN_OPTIONAL_DEPS=("notify")

# Events we subscribe to
AB_PLUGIN_HOOKS=("BOOT_COMPLETE" "DEPLOY_STARTED" "DEPLOY_FINISHED")

# Public API surface
AB_PLUGIN_EXPORTS=(
  "ab::plugin::deploy_tracker::on_activate"
  "ab::plugin::deploy_tracker::on_deactivate"
  "ab::plugin::deploy_tracker::record_deploy"
  "ab::plugin::deploy_tracker::list_deploys"
  "ab::plugin::deploy_tracker::last_deploy"
  "ab::plugin::deploy_tracker::clear_history"
)
EOF
```

---

## Step 3: The Implementation

```bash
cat > plugins/deploy-tracker/plugin.sh << 'PLUGIN_EOF'
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin: deploy-tracker
# Tracks deployment history with events, store integration, and notifications
# =============================================================================

[[ -n "${_AB_PLUGIN_DEPLOY_TRACKER_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_DEPLOY_TRACKER_LOADED=1

# ── Internal State ────────────────────────────────────────────────────────────
_AB_PLUGIN_DT_ACTIVE=0
_AB_PLUGIN_DT_STORE_PREFIX="dt:deploy"
_AB_PLUGIN_DT_HISTORY_KEY="dt:history"
_AB_PLUGIN_DT_COUNT_KEY="dt:count"

# ── Lifecycle: Activation ─────────────────────────────────────────────────────

ab::plugin::deploy_tracker::on_activate() {
  # 1. Deps are already imported (from AB_PLUGIN_DEPS in manifest)
  #    Import optionals gracefully
  ab::compat::function_exists "ab::notify::available" || ab::import notify 2>/dev/null || true

  # 2. Subscribe to events
  ab::events::on "BOOT_COMPLETE"     "ab::plugin::deploy_tracker::_on_boot"
  ab::events::on "DEPLOY_STARTED"    "ab::plugin::deploy_tracker::_on_deploy_started"
  ab::events::on "DEPLOY_FINISHED"   "ab::plugin::deploy_tracker::_on_deploy_finished"

  # 3. Initialize store if needed
  ab::store::has "${_AB_PLUGIN_DT_COUNT_KEY}" || \
    ab::store::set "${_AB_PLUGIN_DT_COUNT_KEY}" "0"

  _AB_PLUGIN_DT_ACTIVE=1
  ab::log::debug "[deploy-tracker] Activated"
}

# ── Lifecycle: Deactivation ───────────────────────────────────────────────────

ab::plugin::deploy_tracker::on_deactivate() {
  # Always unsubscribe in on_deactivate to prevent leaked handlers
  ab::events::off "BOOT_COMPLETE"   "ab::plugin::deploy_tracker::_on_boot"
  ab::events::off "DEPLOY_STARTED"  "ab::plugin::deploy_tracker::_on_deploy_started"
  ab::events::off "DEPLOY_FINISHED" "ab::plugin::deploy_tracker::_on_deploy_finished"

  _AB_PLUGIN_DT_ACTIVE=0
  ab::log::debug "[deploy-tracker] Deactivated"
}

# ── Event Handlers ────────────────────────────────────────────────────────────

ab::plugin::deploy_tracker::_on_boot() {
  local count
  count="$(ab::store::get "${_AB_PLUGIN_DT_COUNT_KEY}")"
  ab::log::info "[deploy-tracker] Ready. Deploy history: ${count} entries"
}

ab::plugin::deploy_tracker::_on_deploy_started() {
  local service="${1:-unknown}"
  local version="${2:-unknown}"
  local env="${3:-unknown}"
  local timestamp
  timestamp="$(ab::time::now)"

  ab::log::info "[deploy-tracker] Deploy started: ${service}@${version} → ${env}"

  # Store in-progress deploy
  ab::store::set "dt:in_progress:${service}" \
    "${timestamp}:${service}:${version}:${env}:started"
}

ab::plugin::deploy_tracker::_on_deploy_finished() {
  local service="${1:-unknown}"
  local version="${2:-unknown}"
  local env="${3:-unknown}"
  local status="${4:-unknown}"   # success | failure

  local end_time start_record duration
  end_time="$(ab::time::now)"
  start_record="$(ab::store::get "dt:in_progress:${service}")"
  ab::store::delete "dt:in_progress:${service}"

  # Calculate duration if we have the start record
  if [[ -n "${start_record}" ]]; then
    local start_time
    start_time="${start_record%%:*}"
    duration="$(ab::time::diff "${start_time}" "${end_time}" seconds)"
  else
    duration=0
  fi

  # Record the completed deploy
  ab::plugin::deploy_tracker::record_deploy \
    "${service}" "${version}" "${env}" "${status}" \
    "${end_time}" "${duration}"

  # Desktop notification
  if ab::compat::function_exists "ab::notify::available" && \
     ab::notify::available; then
    if [[ "${status}" == "success" ]]; then
      ab::notify::success \
        "Deploy Complete" \
        "${service}@${version} → ${env} (${duration}s)"
    else
      ab::notify::error \
        "Deploy Failed" \
        "${service}@${version} → ${env}"
    fi
  fi
}

# ── Public API ────────────────────────────────────────────────────────────────

# record_deploy SERVICE VERSION ENV STATUS [TIMESTAMP] [DURATION_SECS]
ab::plugin::deploy_tracker::record_deploy() {
  local service="$1"
  local version="$2"
  local env="$3"
  local status="$4"
  local timestamp="${5:-$(ab::time::now)}"
  local duration="${6:-0}"

  # Build record: "timestamp:service:version:env:status:duration"
  local record="${timestamp}:${service}:${version}:${env}:${status}:${duration}"

  # Append to history list
  local history
  history="$(ab::store::get "${_AB_PLUGIN_DT_HISTORY_KEY}")"
  if [[ -n "${history}" ]]; then
    ab::store::set "${_AB_PLUGIN_DT_HISTORY_KEY}" "${history}"$'\n'"${record}"
  else
    ab::store::set "${_AB_PLUGIN_DT_HISTORY_KEY}" "${record}"
  fi

  # Increment counter
  local count
  count="$(ab::store::get "${_AB_PLUGIN_DT_COUNT_KEY}")"
  ab::store::set "${_AB_PLUGIN_DT_COUNT_KEY}" "$(( count + 1 ))"
}

# list_deploys [LIMIT]
ab::plugin::deploy_tracker::list_deploys() {
  local limit="${1:-10}"
  local history
  history="$(ab::store::get "${_AB_PLUGIN_DT_HISTORY_KEY}")"

  if [[ -z "${history}" ]]; then
    printf 'No deploy history\n'
    return 0
  fi

  printf '\n%-12s %-20s %-10s %-12s %-10s %s\n' \
    "TIMESTAMP" "SERVICE" "VERSION" "ENVIRONMENT" "STATUS" "DURATION"
  printf '%-12s %-20s %-10s %-12s %-10s %s\n' \
    "─────────" "───────" "───────" "───────────" "──────" "────────"

  local count=0
  while IFS=: read -r ts svc ver env status dur; do
    [[ "${count}" -ge "${limit}" ]] && break
    local ts_fmt
    ts_fmt="$(ab::time::format "${ts}" "%Y-%m-%d %H:%M")"
    local dur_fmt
    dur_fmt="$(ab::time::format_duration "${dur}")"
    local status_colored
    case "${status}" in
      success) status_colored="${status}" ;;  # add color if ab::color available
      failure) status_colored="${status}" ;;
      *)       status_colored="${status}" ;;
    esac
    printf '%-19s %-20s %-10s %-12s %-10s %s\n' \
      "${ts_fmt}" "${svc}" "${ver}" "${env}" "${status_colored}" "${dur_fmt}"
    count=$(( count + 1 ))
  done <<< "${history}"
  printf '\n'
}

# last_deploy [SERVICE]
ab::plugin::deploy_tracker::last_deploy() {
  local service="${1:-}"
  local history
  history="$(ab::store::get "${_AB_PLUGIN_DT_HISTORY_KEY}")"

  if [[ -n "${service}" ]]; then
    # Filter by service
    grep ":${service}:" <<< "${history}" | tail -1
  else
    # Last deploy overall
    tail -1 <<< "${history}"
  fi
}

# clear_history
ab::plugin::deploy_tracker::clear_history() {
  ab::store::delete "${_AB_PLUGIN_DT_HISTORY_KEY}"
  ab::store::set "${_AB_PLUGIN_DT_COUNT_KEY}" "0"
  ab::log::info "[deploy-tracker] History cleared"
}

PLUGIN_EOF
```

---

## Step 4: Using the Plugin

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh   # plugin is auto-loaded if AB_PLUGINS_ENABLED=1

ab::import log

deploy_service() {
  local service="$1" version="$2" env="$3"

  # Fire the start event — plugin records it
  ab::events::emit "DEPLOY_STARTED" "${service}" "${version}" "${env}"

  ab::log::info "Deploying ${service}@${version} → ${env}..."

  # Simulate deployment work
  sleep 2

  # For this example, randomly succeed or fail
  if (( RANDOM % 5 != 0 )); then
    ab::log::success "Deploy succeeded"
    ab::events::emit "DEPLOY_FINISHED" "${service}" "${version}" "${env}" "success"
  else
    ab::log::error "Deploy failed"
    ab::events::emit "DEPLOY_FINISHED" "${service}" "${version}" "${env}" "failure"
    return 1
  fi
}

# Deploy some services
deploy_service "api-gateway"  "v2.3.0" "production"
deploy_service "auth-service" "v1.5.0" "production"
deploy_service "data-pipeline" "v3.0.0" "staging"

# Show history
ab::plugin::deploy_tracker::list_deploys 10

# Query last deploy
LAST="$(ab::plugin::deploy_tracker::last_deploy "api-gateway")"
ab::log::info "Last api-gateway deploy: ${LAST}"
```

---

## Step 5: Writing Tests

```bash
cat > tests/plugins/test_deploy_tracker.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Important: enable only our plugin for testing
AB_BOOT_MODE=fast
AB_PLUGINS_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n' "$1"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1 (expected=$2 got=$3)"; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Plugin loaded"
ab::plugin::is_active "deploy-tracker" && _t_ok "plugin is active" || _t_fail "plugin not active"

_t_hdr "Record and query"

ab::plugin::deploy_tracker::record_deploy "api" "v1.0.0" "prod" "success" "$(ab::time::now)" "45"
ab::plugin::deploy_tracker::record_deploy "api" "v1.0.1" "prod" "failure" "$(ab::time::now)" "12"
ab::plugin::deploy_tracker::record_deploy "db"  "v2.0.0" "staging" "success" "$(ab::time::now)" "120"

LAST="$(ab::plugin::deploy_tracker::last_deploy "api")"
_t_eq "last api deploy recorded" "1" "$(echo "${LAST}" | grep -c "api")"

_t_hdr "Events"

ab::events::emit "DEPLOY_STARTED" "test-service" "v1.0" "dev"
ab::events::emit "DEPLOY_FINISHED" "test-service" "v1.0" "dev" "success"

LAST_TS="$(ab::plugin::deploy_tracker::last_deploy "test-service")"
_t_eq "event recorded via emit" "1" "$(echo "${LAST_TS}" | grep -c "test-service")"

_t_hdr "Clear history"

ab::plugin::deploy_tracker::clear_history
AFTER_CLEAR="$(ab::store::get "dt:history" 2>/dev/null || echo "")"
_t_eq "history cleared" "" "${AFTER_CLEAR}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
EOF
```

---

## Step 6: Plugin Best Practices

### Always use the load guard

```bash
[[ -n "${_AB_PLUGIN_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_<NAME>_LOADED=1
```

### Import modules inside `on_activate`, never at the top

```bash
# ❌ Wrong — modules may not exist yet at source time
ab::import log store

ab::plugin::myplugin::on_activate() { ... }

# ✅ Correct — import inside the lifecycle hook
ab::plugin::myplugin::on_activate() {
  ab::import log store
  ...
}
```

### Always unsubscribe in `on_deactivate`

```bash
ab::plugin::myplugin::on_deactivate() {
  # Mirror every ab::events::on call from on_activate
  ab::events::off "BOOT_COMPLETE" "ab::plugin::myplugin::_on_boot"
  ab::events::off "ERROR_THROWN"  "ab::plugin::myplugin::_on_error"
}
```

### Namespace all internal variables

```bash
# Good: _AB_PLUGIN_MYPLUGIN_STATE
# Bad:  MY_PLUGIN_STATE (no namespacing)
```

### Handle optional dependencies gracefully

```bash
# Don't require optional deps — degrade gracefully
if ab::compat::function_exists "ab::notify::send"; then
  ab::notify::send "Done" "Plugin finished"
fi
```

---

## Summary

You've built a complete, production-quality plugin that:
- ✅ Has proper load guards
- ✅ Imports dependencies in `on_activate`
- ✅ Unsubscribes in `on_deactivate`
- ✅ Handles optional dependencies gracefully
- ✅ Namespaces all internal state
- ✅ Has a public API with proper `ab::plugin::<name>::` prefixes
- ✅ Has a test file

**Next Steps:**
- [Tutorial 6: Runtime Contribution](06-contributing.md) — contribute to AstraBash core
- [Plugin API Reference](../../docs/plugin-system/creating-plugins.md) — complete plugin API
- [Event System](../../docs/event-system/index.md) — all built-in events
