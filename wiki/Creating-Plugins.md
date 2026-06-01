# Creating Plugins

> Step-by-step guide to building a production-quality AstraBash plugin from scratch.
> For the plugin system reference, see [Plugin System](Plugin-System).

---

## Table of Contents

- [Plugin vs Module — When to Write a Plugin](#plugin-vs-module--when-to-write-a-plugin)
- [Step 1 — Plan Your Plugin](#step-1--plan-your-plugin)
- [Step 2 — Create the Directory](#step-2--create-the-directory)
- [Step 3 — Write the Manifest](#step-3--write-the-manifest)
- [Step 4 — Write the Implementation](#step-4--write-the-implementation)
- [Step 5 — Write Tests](#step-5--write-tests)
- [Step 6 — Validate](#step-6--validate)
- [Complete Example — `errnotify` Plugin](#complete-example--errnotify-plugin)
- [Critical Rules](#critical-rules)
- [Common Pitfalls](#common-pitfalls)

---

## Plugin vs Module — When to Write a Plugin

Write a **plugin** when you need to:
- React to runtime events without being explicitly imported
- Add cross-cutting behavior that activates automatically at boot
- Integrate with external systems at startup (Sentry, Slack, Datadog, etc.)
- Implement audit logging, telemetry, or feature flags transparently

Write a **module** when you need to:
- Provide a library of utility functions (`ab::mylib::do_thing`)
- Offer functionality that users choose to import on demand
- Store reusable logic without automatic side effects

| Aspect | Plugin | Module |
|---|---|---|
| Activation | Automatic at every boot | Only when `ab::import` is called |
| Boot overhead | Always runs `on_activate` | Zero — only loaded on first function call |
| Event access | Primary purpose | Optional |
| Directory | `plugins/<name>/` | `modules/<name>/` |
| Files | `plugin.sh` + `plugin.manifest` | `<name>.sh` + `manifest.sh` |

---

## Step 1 — Plan Your Plugin

Answer these questions before writing any code:

1. **What events does it react to?** List in `AB_PLUGIN_HOOKS`.
2. **What modules does it require?** List in `AB_PLUGIN_DEPS` (auto-imported before `on_activate`).
3. **What state does it maintain?** Use `_AB_PLUGIN_<NAME>_*` variables.
4. **What public functions does it expose?** List in `AB_PLUGIN_EXPORTS`.
5. **What is the minimum AstraBash version?** Set in `AB_PLUGIN_MIN_RUNTIME`.

---

## Step 2 — Create the Directory

```bash
# Option A: scaffold with CLI (recommended)
bash bin/ab new plugin myplugin

# Option B: manual
mkdir -p plugins/myplugin
```

---

## Step 3 — Write the Manifest

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin Manifest: myplugin
# =============================================================================

# ── Identity ──────────────────────────────────────────────────────────────────
AB_PLUGIN_ID="myplugin"           # MUST match directory name
AB_PLUGIN_VERSION="1.0.0"
AB_PLUGIN_DESCRIPTION="One-line description of what this plugin does"
AB_PLUGIN_AUTHOR="Your Name"

# ── Runtime compat ────────────────────────────────────────────────────────────
# Plugin is skipped with a warning if AB_VERSION < AB_PLUGIN_MIN_RUNTIME
AB_PLUGIN_MIN_RUNTIME="2.3.0"

# ── Dependencies ──────────────────────────────────────────────────────────────
# These modules are auto-imported BEFORE on_activate() is called
AB_PLUGIN_DEPS=("log")

# ── Events ────────────────────────────────────────────────────────────────────
# Informational — shows which events this plugin handles
AB_PLUGIN_HOOKS=(
  "BOOT_COMPLETE"
  "ERROR_THROWN"
)

# ── Public API ────────────────────────────────────────────────────────────────
# Must include BOTH lifecycle hooks and any user-callable functions
AB_PLUGIN_EXPORTS=(
  "ab::plugin::myplugin::on_activate"
  "ab::plugin::myplugin::on_deactivate"
  "ab::plugin::myplugin::is_active"
  "ab::plugin::myplugin::stats"
)
```

---

## Step 4 — Write the Implementation

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin: myplugin — Description of what this plugin does
# Author: Your Name   Version: 1.0.0
# =============================================================================

# ── Load guard ────────────────────────────────────────────────────────────────
# MUST be first two executable lines. :- is critical for set -u safety.
[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_MYPLUGIN_LOADED=1

# ── Internal state ────────────────────────────────────────────────────────────
# ALL state variables use _AB_PLUGIN_MYPLUGIN_ prefix
_AB_PLUGIN_MYPLUGIN_ACTIVE=0
_AB_PLUGIN_MYPLUGIN_BOOT_TIME=0
_AB_PLUGIN_MYPLUGIN_ERROR_COUNT=0
_AB_PLUGIN_MYPLUGIN_BOOT_COUNT=0

# ── Lifecycle ─────────────────────────────────────────────────────────────────

# Called once at boot. Sets up state and subscribes to events.
# Rules:
#   - Import modules HERE (not at file top — they may not be loaded yet)
#   - Subscribe to events HERE
#   - Set state HERE
#   - Do NOT call exit — this would kill the boot sequence
ab::plugin::myplugin::on_activate() {
  # Import modules inside on_activate
  ab::import log

  # Initialize state
  _AB_PLUGIN_MYPLUGIN_ACTIVE=1
  _AB_PLUGIN_MYPLUGIN_BOOT_TIME="$(ab::compat::hrtime_ms)"

  # Subscribe to events
  ab::events::on "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::on "ERROR_THROWN"  ab::plugin::myplugin::_on_error

  ab::log::debug "[myplugin] Activated (v${AB_VERSION})"
}

# Called at process exit. Releases resources.
# Rules:
#   - ALWAYS unsubscribe from EVERY event subscribed to in on_activate
#   - Use || true on cleanup operations (process may be exiting)
#   - Set active flag to 0
ab::plugin::myplugin::on_deactivate() {
  # CRITICAL: unsubscribe from ALL events
  ab::events::off "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::off "ERROR_THROWN"  ab::plugin::myplugin::_on_error

  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  ab::log::debug "[myplugin] Deactivated" || true
}

# ── Event handlers ────────────────────────────────────────────────────────────
# IMPORTANT: event handlers must use || true to prevent killing the dispatch loop

ab::plugin::myplugin::_on_boot() {
  local elapsed=$(( $(ab::compat::hrtime_ms) - _AB_PLUGIN_MYPLUGIN_BOOT_TIME ))
  _AB_PLUGIN_MYPLUGIN_BOOT_COUNT=$(( _AB_PLUGIN_MYPLUGIN_BOOT_COUNT + 1 ))
  ab::log::debug "[myplugin] Boot complete in ${elapsed}ms" || true
}

ab::plugin::myplugin::_on_error() {
  local message="$1"
  local code="${2:-1}"
  _AB_PLUGIN_MYPLUGIN_ERROR_COUNT=$(( _AB_PLUGIN_MYPLUGIN_ERROR_COUNT + 1 ))
  ab::log::warn "[myplugin] Caught error [${code}]: ${message}" || true
}

# ── Public API ────────────────────────────────────────────────────────────────

# Check if this plugin is active.
# Returns: exit 0 if active, exit 1 if not
ab::plugin::myplugin::is_active() {
  [[ "${_AB_PLUGIN_MYPLUGIN_ACTIVE}" -eq 1 ]]
}

# Print plugin statistics.
ab::plugin::myplugin::stats() {
  printf 'myplugin stats:\n'
  printf '  active:      %s\n' "$(ab::plugin::myplugin::is_active && echo yes || echo no)"
  printf '  errors_seen: %d\n' "${_AB_PLUGIN_MYPLUGIN_ERROR_COUNT}"
  printf '  boots:       %d\n' "${_AB_PLUGIN_MYPLUGIN_BOOT_COUNT}"
}
```

---

## Step 5 — Write Tests

Every plugin must have two test files:

### Integration test (plugin enabled)

```bash
#!/usr/bin/env bash
# tests/plugins/test_myplugin.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Test WITH plugin ENABLED
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=1
AB_PLUGIN_MYPLUGIN_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0
_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n' "$1"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Plugin activation"
_t_true "plugin is active after boot"  ab::plugin::myplugin::is_active
_t_true "plugin is_active function works" ab::plugin::myplugin::is_active

_t_hdr "Plugin stats"
stats_output="$(ab::plugin::myplugin::stats)"
_t_true "stats shows active=yes"  [[ "${stats_output}" == *"active:      yes"* ]]

_t_hdr "Error counting"
INITIAL_ERRORS="${_AB_PLUGIN_MYPLUGIN_ERROR_COUNT}"
ab::error::suppress ab::error::throw "test error" 1
sleep 0.1   # allow handler to run
NEW_ERRORS="${_AB_PLUGIN_MYPLUGIN_ERROR_COUNT}"
_t_eq "error count incremented" "$(( INITIAL_ERRORS + 1 ))" "${NEW_ERRORS}"

_t_hdr "Deactivate"
ab::plugin::deactivate "myplugin"
_t_true "inactive after deactivate" ! ab::plugin::myplugin::is_active

printf '\n── Results ──\nPassed: %d\nFailed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

### Isolation test (plugin disabled, verifying other tests are not affected)

```bash
#!/usr/bin/env bash
# tests/plugins/test_myplugin_isolation.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Test that regular tests work with myplugin DISABLED
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0   # disable all plugins
source "${AB_ROOT_DIR}/astrabash.sh"

ab::import log str

TESTS_PASSED=0
TESTS_FAILED=0
_t_ok()  { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail(){ TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n' "$1"; }
_t_true(){ local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }

_t_true "str module works without plugin"  ab::registry::is_loaded "str"
_t_true "log module works without plugin"  ab::registry::is_loaded "log"

printf '\n── Results ──\nPassed: %d\nFailed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

---

## Step 6 — Validate

```bash
# Check plugin manifest is valid
bash bin/ab validate

# Run integration tests
bash tests/plugins/test_myplugin.sh
bash tests/plugins/test_myplugin_isolation.sh

# Full QA
make qa
```

---

## Complete Example — `errnotify` Plugin

A real plugin that sends error notifications to a webhook:

### `plugins/errnotify/plugin.manifest`

```bash
#!/usr/bin/env bash
AB_PLUGIN_ID="errnotify"
AB_PLUGIN_VERSION="1.0.0"
AB_PLUGIN_DESCRIPTION="Send error notifications to a webhook (Slack, Discord, custom)"
AB_PLUGIN_AUTHOR="Your Name"
AB_PLUGIN_MIN_RUNTIME="2.3.0"
AB_PLUGIN_DEPS=("log")
AB_PLUGIN_HOOKS=("BOOT_COMPLETE" "ERROR_THROWN")
AB_PLUGIN_EXPORTS=(
  "ab::plugin::errnotify::on_activate"
  "ab::plugin::errnotify::on_deactivate"
  "ab::plugin::errnotify::is_active"
  "ab::plugin::errnotify::set_webhook"
)
```

### `plugins/errnotify/plugin.sh`

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin: errnotify — Send errors to a webhook
# =============================================================================

[[ -n "${_AB_PLUGIN_ERRNOTIFY_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_ERRNOTIFY_LOADED=1

# ── State ─────────────────────────────────────────────────────────────────────
_AB_PLUGIN_ERRNOTIFY_ACTIVE=0
_AB_PLUGIN_ERRNOTIFY_WEBHOOK="${AB_ERROR_WEBHOOK:-}"
_AB_PLUGIN_ERRNOTIFY_HOSTNAME="$(hostname 2>/dev/null || echo 'unknown')"
_AB_PLUGIN_ERRNOTIFY_SCRIPT="${0:-unknown}"

# ── Lifecycle ─────────────────────────────────────────────────────────────────
ab::plugin::errnotify::on_activate() {
  ab::import log

  if [[ -z "${_AB_PLUGIN_ERRNOTIFY_WEBHOOK}" ]]; then
    ab::log::debug "[errnotify] AB_ERROR_WEBHOOK not set — notifications disabled"
  else
    ab::log::debug "[errnotify] Webhook configured"
  fi

  _AB_PLUGIN_ERRNOTIFY_ACTIVE=1
  ab::events::on "ERROR_THROWN"  ab::plugin::errnotify::_on_error
  ab::events::on "BOOT_COMPLETE" ab::plugin::errnotify::_on_boot
}

ab::plugin::errnotify::on_deactivate() {
  ab::events::off "ERROR_THROWN"  ab::plugin::errnotify::_on_error
  ab::events::off "BOOT_COMPLETE" ab::plugin::errnotify::_on_boot
  _AB_PLUGIN_ERRNOTIFY_ACTIVE=0
}

# ── Event handlers ────────────────────────────────────────────────────────────
ab::plugin::errnotify::_on_boot() {
  ab::log::debug "[errnotify] Ready (host=${_AB_PLUGIN_ERRNOTIFY_HOSTNAME})" || true
}

ab::plugin::errnotify::_on_error() {
  local message="$1"
  local code="${2:-1}"

  [[ -z "${_AB_PLUGIN_ERRNOTIFY_WEBHOOK}" ]] && return 0

  # Send asynchronously — don't block error handling
  # Use ab::error::suppress to avoid recursive error events
  ab::error::suppress bash -c "
    curl -sf -X POST '${_AB_PLUGIN_ERRNOTIFY_WEBHOOK}' \\
      -H 'Content-Type: application/json' \\
      -d '{
        \"text\": \"*Error* (code ${code}) on \`${_AB_PLUGIN_ERRNOTIFY_HOSTNAME}\`\",
        \"attachments\": [{
          \"color\": \"danger\",
          \"text\": \"${message}\",
          \"footer\": \"${_AB_PLUGIN_ERRNOTIFY_SCRIPT}\"
        }]
      }' &>/dev/null
  " &
  disown 2>/dev/null || true
}

# ── Public API ────────────────────────────────────────────────────────────────
ab::plugin::errnotify::is_active() {
  [[ "${_AB_PLUGIN_ERRNOTIFY_ACTIVE}" -eq 1 ]]
}

# Set the webhook URL at runtime
ab::plugin::errnotify::set_webhook() {
  local url="${1:?set_webhook: URL is required}"
  _AB_PLUGIN_ERRNOTIFY_WEBHOOK="${url}"
  ab::log::debug "[errnotify] Webhook updated"
}
```

---

## Critical Rules

### 1. Load Guard with `:-`

```bash
# ✅ CORRECT — safe with set -u
[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0

# ❌ WRONG — "unbound variable" on first source
[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED}" ]] && return 0
```

### 2. Import Modules in `on_activate`, NOT at File Top

```bash
# ❌ WRONG — executed when plugin.sh is sourced (too early)
ab::import log   # at file level

# ✅ CORRECT — executed when on_activate() is called (runtime is ready)
ab::plugin::myplugin::on_activate() {
  ab::import log   # safe here
}
```

### 3. Always Unsubscribe in `on_deactivate`

Missing `off` calls cause handlers to accumulate — each restart adds another:

```bash
# ❌ WRONG — after 3 restarts, on_error fires 3 times per error
ab::plugin::myplugin::on_deactivate() {
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  # MISSING: ab::events::off ...
}

# ✅ CORRECT
ab::plugin::myplugin::on_deactivate() {
  ab::events::off "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::off "ERROR_THROWN"  ab::plugin::myplugin::_on_error
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
}
```

### 4. Use `|| true` in Handlers

```bash
# ❌ WRONG — kills the entire event dispatch loop if log fails
ab::plugin::myplugin::_on_error() {
  ab::log::error "error: ${1:-}"   # if log fails, event loop dies
}

# ✅ CORRECT
ab::plugin::myplugin::_on_error() {
  ab::log::error "error: ${1:-}" || true   # failure won't kill the loop
}
```

### 5. Disable Plugins in ALL Non-Plugin Tests

```bash
# At the top of EVERY test file that isn't specifically testing a plugin:
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
```

---

## Common Pitfalls

| Pitfall | Symptom | Fix |
|---|---|---|
| Import at file top | "function not found" during source | Move `ab::import` inside `on_activate` |
| Missing `off` in `on_deactivate` | Handler fires N times after N restarts | Add `ab::events::off` for each subscribed event |
| No `|| true` in handlers | Event dispatch loop killed on error | Add `|| true` to all handler operations |
| `exit 1` in handler | Kills the boot sequence | Use `return 1` instead |
| Missing `:-` in load guard | "unbound variable" on first source | Use `${_AB_PLUGIN_X_LOADED:-}` |
| Plugin enabled in other tests | Test output includes plugin's log lines | Set `AB_PLUGINS_ENABLED=0` in test files |
