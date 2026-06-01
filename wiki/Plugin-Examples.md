# Plugin Examples

Complete, runnable plugin examples ranging from simple to production-grade.

---

## Example 1: Auto-Timestamp Logger

Adds timestamps to all log output automatically:

```bash
# plugins/auto-timestamp/plugin.sh
[[ -n "${_AB_PLUGIN_AUTOTIMESTAMP_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_AUTOTIMESTAMP_LOADED=1

_ab_autotimestamp_original_log_info=""

on_activate() {
  # Intercept the log::info function to add timestamps
  _ab_autotimestamp_original_log_info="$(declare -f ab::log::info)"

  ab::log::info() {
    local ts
    ts="$(date +%H:%M:%S)"
    printf '[%s] %s\n' "${ts}" "$*" >&2
  }
  ab::log::debug "Auto-timestamp plugin activated"
}

on_deactivate() {
  # Restore original function
  eval "${_ab_autotimestamp_original_log_info}"
}
```

```bash
# plugins/auto-timestamp/plugin.manifest
PLUGIN_ID="auto-timestamp"
PLUGIN_VERSION="1.0.0"
PLUGIN_DESCRIPTION="Adds timestamps to all log output"
PLUGIN_AUTHOR="Example"
PLUGIN_DEPS=("log")
PLUGIN_HOOKS=("on_activate" "on_deactivate")
```

---

## Example 2: Audit Logger

Records all function calls to an audit file:

```bash
# plugins/audit-logger/plugin.sh
[[ -n "${_AB_PLUGIN_AUDITLOGGER_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_AUDITLOGGER_LOADED=1

AUDIT_LOG="${AB_AUDIT_LOG:-/var/log/astrabash-audit.log}"

_ab_audit_log() {
  local fn="$1"
  shift
  printf '[%s] [PID:%d] [USER:%s] CALL %s(%s)\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "$$" \
    "$(id -un)" \
    "${fn}" \
    "$*" >> "${AUDIT_LOG}"
}

on_activate() {
  # Subscribe to function call events
  ab::events::on "function.called" _ab_audit_log

  # Ensure audit log directory exists
  mkdir -p "$(dirname "${AUDIT_LOG}")"
  ab::log::info "Audit logging to: ${AUDIT_LOG}"
}

on_deactivate() {
  ab::events::off "function.called" _ab_audit_log
  ab::log::info "Audit logging stopped"
}
```

```bash
# plugins/audit-logger/plugin.manifest
PLUGIN_ID="audit-logger"
PLUGIN_VERSION="1.0.0"
PLUGIN_DESCRIPTION="Audit log all function calls"
PLUGIN_AUTHOR="Example"
PLUGIN_DEPS=("log")
PLUGIN_EVENTS_SUBSCRIBE=("function.called")
PLUGIN_HOOKS=("on_activate" "on_deactivate")
PLUGIN_ENV=("AB_AUDIT_LOG")
```

---

## Example 3: Slack Notifier

Sends AstraBash events to Slack:

```bash
# plugins/slack-notify/plugin.sh
[[ -n "${_AB_PLUGIN_SLACKNOTIFY_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_SLACKNOTIFY_LOADED=1

SLACK_WEBHOOK="${AB_SLACK_WEBHOOK:-}"
SLACK_CHANNEL="${AB_SLACK_CHANNEL:-#alerts}"
SLACK_USERNAME="${AB_SLACK_USERNAME:-AstraBash}"

_ab_slack_post() {
  local color="$1" title="$2" message="${3:-}"

  [[ -z "${SLACK_WEBHOOK}" ]] && return 0

  local payload
  payload="$(cat << EOF
{
  "channel": "${SLACK_CHANNEL}",
  "username": "${SLACK_USERNAME}",
  "attachments": [{
    "color": "${color}",
    "title": "${title}",
    "text": "${message}",
    "footer": "AstraBash on $(hostname) • $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  }]
}
EOF
)"

  curl -s -X POST \
    -H "Content-Type: application/json" \
    -d "${payload}" \
    "${SLACK_WEBHOOK}" &>/dev/null &
}

on_activate() {
  [[ -z "${SLACK_WEBHOOK}" ]] && {
    ab::log::warn "Slack plugin: AB_SLACK_WEBHOOK not set — disabling"
    return 0
  }

  # Subscribe to lifecycle events
  ab::events::on "script.error"    _ab_slack_error
  ab::events::on "deploy.complete" _ab_slack_deploy_complete
  ab::events::on "deploy.failed"   _ab_slack_deploy_failed

  ab::log::info "Slack notifications enabled → ${SLACK_CHANNEL}"
}

_ab_slack_error()           { _ab_slack_post "danger"  "Script Error"       "$1"; }
_ab_slack_deploy_complete() { _ab_slack_post "good"    "Deploy Complete"    "$1"; }
_ab_slack_deploy_failed()   { _ab_slack_post "danger"  "Deploy FAILED"      "$1"; }

on_deactivate() {
  ab::events::off "script.error"    _ab_slack_error
  ab::events::off "deploy.complete" _ab_slack_deploy_complete
  ab::events::off "deploy.failed"   _ab_slack_deploy_failed
}
```

```bash
# plugins/slack-notify/plugin.manifest
PLUGIN_ID="slack-notify"
PLUGIN_VERSION="1.2.0"
PLUGIN_DESCRIPTION="Send AstraBash events to Slack"
PLUGIN_AUTHOR="Example"
PLUGIN_DEPS=()
PLUGIN_EVENTS_SUBSCRIBE=("script.error" "deploy.complete" "deploy.failed")
PLUGIN_HOOKS=("on_activate" "on_deactivate")
PLUGIN_ENV=("AB_SLACK_WEBHOOK" "AB_SLACK_CHANNEL" "AB_SLACK_USERNAME")
```

**Usage:**
```bash
export AB_SLACK_WEBHOOK="https://hooks.slack.com/services/..."
export AB_SLACK_CHANNEL="#deployments"
source astrabash.sh  # plugin activates automatically

# Events now flow to Slack
ab::events::emit "deploy.complete" "v2.3.0 deployed to production"
ab::events::emit "deploy.failed"   "Rollout failed: health check timeout"
```

---

## Example 4: Performance Monitor

Tracks execution time of all module functions:

```bash
# plugins/perf-monitor/plugin.sh
[[ -n "${_AB_PLUGIN_PERFMONITOR_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_PERFMONITOR_LOADED=1

ab::compat::declare_assoc _AB_PERF_TIMES
ab::compat::declare_assoc _AB_PERF_CALLS

PERF_THRESHOLD_MS="${AB_PERF_THRESHOLD_MS:-100}"

_ab_perf_before() {
  local fn="$1"
  ab::compat::assoc_set _AB_PERF_TIMES "${fn}_start" \
    "$(ab::compat::hrtime_ms)"
}

_ab_perf_after() {
  local fn="$1"
  local start elapsed

  ab::compat::assoc_get _AB_PERF_TIMES "${fn}_start" start
  elapsed="$(( $(ab::compat::hrtime_ms) - start ))"

  local calls
  ab::compat::assoc_get_or _AB_PERF_CALLS "${fn}" calls 0
  ab::compat::assoc_set _AB_PERF_CALLS "${fn}" "$(( calls + 1 ))"

  local total
  ab::compat::assoc_get_or _AB_PERF_TIMES "${fn}_total" total 0
  ab::compat::assoc_set _AB_PERF_TIMES "${fn}_total" "$(( total + elapsed ))"

  if [[ "${elapsed}" -ge "${PERF_THRESHOLD_MS}" ]]; then
    ab::log::warn "[perf] ${fn}: ${elapsed}ms (threshold: ${PERF_THRESHOLD_MS}ms)"
  fi
}

print_report() {
  ab::log::section "Performance Report"
  printf '%-40s %8s %8s\n' "Function" "Calls" "Total(ms)"
  printf '%-40s %8s %8s\n' "--------" "-----" "---------"

  ab::compat::assoc_keys _AB_PERF_CALLS | sort | \
  while IFS= read -r fn; do
    local calls total
    ab::compat::assoc_get _AB_PERF_CALLS "${fn}" calls
    ab::compat::assoc_get _AB_PERF_TIMES "${fn}_total" total
    printf '%-40s %8d %8d\n' "${fn}" "${calls}" "${total}"
  done
}

on_activate() {
  ab::events::on "function.before" _ab_perf_before
  ab::events::on "function.after"  _ab_perf_after
  ab::events::on "script.exit"     print_report
  ab::log::info "Performance monitoring active (threshold: ${PERF_THRESHOLD_MS}ms)"
}
```

---

## Example 5: Config Validator Plugin

Validates required environment variables at startup:

```bash
# plugins/env-validator/plugin.sh
[[ -n "${_AB_PLUGIN_ENVVALIDATOR_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_ENVVALIDATOR_LOADED=1

# Plugin reads required vars from REQUIRED_ENV (space-separated)
REQUIRED_ENV="${AB_REQUIRED_ENV:-}"

on_activate() {
  [[ -z "${REQUIRED_ENV}" ]] && return 0

  local missing=()
  for var in ${REQUIRED_ENV}; do
    if [[ -z "${!var:-}" ]]; then
      missing+=("${var}")
    fi
  done

  if [[ "${#missing[@]}" -gt 0 ]]; then
    ab::log::error "Missing required environment variables:"
    for var in "${missing[@]}"; do
      ab::log::error "  - ${var}"
    done
    ab::log::fatal "Exiting: required variables not set"
  fi

  ab::log::debug "All required environment variables present"
}
```

**Usage:**
```bash
export AB_REQUIRED_ENV="DATABASE_URL API_KEY SECRET_KEY"
export DATABASE_URL="postgres://..."
export API_KEY="abc123"
# SECRET_KEY not set → plugin will fatal at boot

source astrabash.sh
# → [FATAL] Missing required environment variables:
# →   - SECRET_KEY
# → Exiting: required variables not set
```

---

## See Also

- [Creating Plugins Guide](../docs/plugin-system/creating-plugins.md) — full guide
- [Plugin System Architecture](Internals-Architecture.md#plugin-activation) — how it works
- [Events Reference](Runtime-API-Reference.md#events) — available events to subscribe
