# Plugin System

> Complete reference for AstraBash's plugin system — architecture, lifecycle, event hooks,
> and full API. For building a plugin from scratch, see [Creating Plugins](Creating-Plugins).

---

## Table of Contents

- [Plugin vs Module](#plugin-vs-module)
- [Plugin Architecture](#plugin-anatomy)
- [Lifecycle Sequence](#lifecycle-sequence)
- [Plugin Manifest Reference](#plugin-manifest-reference)
- [Lifecycle Hook API](#lifecycle-hook-api)
- [Event System Integration](#event-system-integration)
- [Built-in Runtime Events](#built-in-runtime-events)
- [Plugin Control](#plugin-control)
- [Plugin API Reference](#plugin-api-reference)
- [Common Use Cases](#common-use-cases)
- [Complete Plugin Template](#complete-plugin-template)
- [Common Pitfalls](#common-pitfalls)

---

## Plugin vs Module

| Aspect | Module | Plugin |
|---|---|---|
| **Activation** | Explicit `ab::import <name>` | Automatic at boot |
| **Purpose** | Feature library (str, log, task, etc.) | Cross-cutting runtime behavior |
| **Overhead** | Pay-on-use — loaded only when imported | Every boot — always loaded |
| **Event access** | Can subscribe to events | Primary use case |
| **Persistence** | None — pure functions | Lifecycle: activated at boot, deactivated at exit |
| **Directory** | `modules/<name>/` | `plugins/<name>/` |
| **Files** | `<name>.sh` + `manifest.sh` | `plugin.sh` + `plugin.manifest` |
| **Enable/disable** | Not imported = not loaded | `AB_PLUGINS_ENABLED=0` or `AB_PLUGIN_<NAME>_ENABLED=0` |
| **Load guard** | `_AB_MOD_<NAME>_LOADED` | `_AB_PLUGIN_<NAME>_LOADED` |

**Use a plugin when you need to:**
- React to runtime events (`BOOT_COMPLETE`, `ERROR_THROWN`, `MODULE_LOADED`)
- Add behavior that activates automatically without explicit user imports
- Integrate with external systems at startup (logging backends, telemetry, error trackers)
- Implement cross-cutting concerns (audit trails, rate limiting, feature flags)

**Use a module when you need to:**
- Provide a library of utility functions
- Offer functionality that users choose to import

---

## Plugin Architecture

```
plugins/<name>/
├── plugin.sh          ← implementation + lifecycle hooks
└── plugin.manifest    ← metadata (id, version, min_runtime, deps, hooks, exports)
```

```
AstraBash boot sequence → Step 7: Plugin Activation
    │
    └── for each plugins/<name>/ (alphabetical order):
        ├── read plugin.manifest
        ├── check AB_PLUGIN_<NAME>_ENABLED != 0
        ├── semver check: AB_VERSION >= AB_PLUGIN_MIN_RUNTIME
        ├── ab::import each dep in AB_PLUGIN_DEPS
        ├── source plugin.sh
        ├── call ab::plugin::<name>::on_activate
        └── emit PLUGIN_ACTIVATED <name>

At process EXIT:
    └── for each active plugin (reverse activation order):
        ├── call ab::plugin::<name>::on_deactivate
        └── emit PLUGIN_DEACTIVATED <name>
```

---

## Lifecycle Sequence

```
                    ┌─────────────────────────────────────────────┐
                    │         AstraBash Boot (kernel.sh)           │
                    └────────────────────┬────────────────────────┘
                                         │
              ┌──────────────────────────▼───────────────────────────┐
              │             Plugin Activation (plugin.sh)             │
              │                                                        │
              │  1. scan plugins/*/plugin.manifest                     │
              │  2. for each (alphabetical):                           │
              │     a. read + validate manifest                        │
              │     b. version compat check                            │
              │     c. ab::import deps                                 │
              │     d. source plugin.sh                                │
              │     e. call on_activate()                              │
              │     f. emit PLUGIN_ACTIVATED                           │
              └──────────────────────────┬───────────────────────────┘
                                         │
              ┌──────────────────────────▼───────────────────────────┐
              │                  BOOT_COMPLETE event                   │
              │   Handlers registered in on_activate() are called     │
              └──────────────────────────┬───────────────────────────┘
                                         │
                           ← script runs →
                                         │
              ┌──────────────────────────▼───────────────────────────┐
              │           Process exits (EXIT signal / SIGTERM)        │
              │                                                        │
              │  for each active plugin (reverse activation order):   │
              │     a. call on_deactivate()                            │
              │     b. emit PLUGIN_DEACTIVATED                         │
              └────────────────────────────────────────────────────── ┘
```

---

## Plugin Manifest Reference

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin Manifest
# =============================================================================

# ── Identity ──────────────────────────────────────────────────────────────────
AB_PLUGIN_ID="myplugin"           # MUST match directory name
AB_PLUGIN_VERSION="1.0.0"        # SemVer
AB_PLUGIN_DESCRIPTION="Brief description of what this plugin does"
AB_PLUGIN_AUTHOR="Your Name"

# ── Compatibility ─────────────────────────────────────────────────────────────
AB_PLUGIN_MIN_RUNTIME="2.0.0"    # minimum AstraBash version required
# Plugin is SKIPPED (with warning) if AB_VERSION < AB_PLUGIN_MIN_RUNTIME

# ── Dependencies ──────────────────────────────────────────────────────────────
AB_PLUGIN_DEPS=("log" "str")     # modules auto-imported before on_activate

# ── Events ────────────────────────────────────────────────────────────────────
AB_PLUGIN_HOOKS=(                # informational: which events this plugin uses
  "BOOT_COMPLETE"
  "ERROR_THROWN"
  "MODULE_LOADED"
)

# ── Exports ───────────────────────────────────────────────────────────────────
AB_PLUGIN_EXPORTS=(              # ALL public functions including lifecycle hooks
  "ab::plugin::myplugin::on_activate"
  "ab::plugin::myplugin::on_deactivate"
  "ab::plugin::myplugin::is_active"
  "ab::plugin::myplugin::get_stats"
)
```

### Manifest Field Reference

| Field | Required | Description |
|---|---|---|
| `AB_PLUGIN_ID` | ✅ | Unique identifier — must match directory name exactly |
| `AB_PLUGIN_VERSION` | ✅ | SemVer (e.g., `1.2.3`) |
| `AB_PLUGIN_DESCRIPTION` | ✅ | One-line description |
| `AB_PLUGIN_AUTHOR` | ✅ | Author name |
| `AB_PLUGIN_MIN_RUNTIME` | ✅ | Minimum AstraBash version. Plugin skipped if not met. |
| `AB_PLUGIN_DEPS` | ✅ | Modules auto-imported before `on_activate` |
| `AB_PLUGIN_HOOKS` | ✅ | Events this plugin subscribes to (informational) |
| `AB_PLUGIN_EXPORTS` | ✅ | ALL public functions including lifecycle hooks |

---

## Lifecycle Hook API

Every plugin must implement exactly these two functions:

### `on_activate`

Called once at boot during plugin activation. All initialization goes here.

```bash
ab::plugin::myplugin::on_activate() {
  # 1. Import modules (NOT at file top — modules may not be loaded yet)
  ab::import log str

  # 2. Initialize internal state
  _AB_PLUGIN_MYPLUGIN_ACTIVE=1
  _AB_PLUGIN_MYPLUGIN_START_TIME="$(ab::compat::hrtime_ms)"
  _AB_PLUGIN_MYPLUGIN_EVENT_COUNT=0

  # 3. Subscribe to events
  ab::events::on "BOOT_COMPLETE"  ab::plugin::myplugin::_on_boot
  ab::events::on "ERROR_THROWN"   ab::plugin::myplugin::_on_error
  ab::events::on "MODULE_LOADED"  ab::plugin::myplugin::_on_module

  # 4. Log activation
  ab::log::debug "[myplugin] Activated (runtime v${AB_VERSION})"
}
```

**Rules for `on_activate`:**
- Import modules here (not at the top of `plugin.sh`)
- Subscribe to events here (handlers persist until `on_deactivate`)
- Set internal state here
- Do NOT call `exit` — this would kill the boot sequence

### `on_deactivate`

Called once at process exit (or explicit deactivation). Cleanup goes here.

```bash
ab::plugin::myplugin::on_deactivate() {
  # 1. Unsubscribe from ALL events (CRITICAL — prevents handler leaks)
  ab::events::off "BOOT_COMPLETE"  ab::plugin::myplugin::_on_boot
  ab::events::off "ERROR_THROWN"   ab::plugin::myplugin::_on_error
  ab::events::off "MODULE_LOADED"  ab::plugin::myplugin::_on_module

  # 2. Clean up resources
  _ab_myplugin_flush_buffer
  rm -f "${_AB_PLUGIN_MYPLUGIN_TEMP_FILE:-}" 2>/dev/null || true

  # 3. Update state
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0

  ab::log::debug "[myplugin] Deactivated"
}
```

**Rules for `on_deactivate`:**
- Unsubscribe from every event you subscribed to in `on_activate`
- Use `|| true` for cleanup operations that might fail (process may be exiting)
- Do NOT rely on other modules being available — they may already be deactivated

---

## Event System Integration

### Subscribing to Events

```bash
ab::plugin::myplugin::on_activate() {
  ab::events::on "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
}

ab::plugin::myplugin::_on_boot() {
  # Called when BOOT_COMPLETE fires
  # No arguments for BOOT_COMPLETE
  ab::log::info "[myplugin] System ready"
}
```

### Event Handler Signature

Event handlers receive the event's arguments as positional parameters:

```bash
# MODULE_LOADED fires with: module_id
ab::plugin::myplugin::_on_module_loaded() {
  local module_id="$1"
  ab::log::debug "[myplugin] Loaded: ${module_id}"
}

# ERROR_THROWN fires with: message exit_code
ab::plugin::myplugin::_on_error() {
  local message="$1"
  local code="${2:-1}"
  ab::log::error "[myplugin] Error (${code}): ${message}"
}

# PLUGIN_ACTIVATED fires with: plugin_id
ab::plugin::myplugin::_on_plugin_activated() {
  local plugin_id="$1"
  ab::log::debug "[myplugin] Another plugin activated: ${plugin_id}"
}
```

### Custom Events

Plugins can emit and receive custom events:

```bash
# Emit a custom event from your plugin
ab::events::emit "MYPLUGIN_DATA_READY" "payload_value"

# Subscribe to another plugin's custom event
ab::events::on "OTHERPLUGIN_RESULT" ab::plugin::myplugin::_on_other_result

# One-time subscription (auto-unsubscribed after first fire)
ab::events::once "BOOT_COMPLETE" ab::plugin::myplugin::_boot_once_handler
```

---

## Built-in Runtime Events

| Event | Arguments | When Fired |
|---|---|---|
| `BOOT_START` | — | First line of `kernel.sh` execution |
| `BOOT_COMPLETE` | — | After all subsystems loaded + plugins activated |
| `MODULE_LOADED` | `module_id` | After each successful `ab::import` |
| `ERROR_THROWN` | `message exit_code` | On `ab::error::throw` |
| `PLUGIN_ACTIVATED` | `plugin_id` | After each plugin's `on_activate()` completes |
| `PLUGIN_DEACTIVATED` | `plugin_id` | After each plugin's `on_deactivate()` completes |

---

## Plugin Control

### Global Control

```bash
# Disable ALL plugins
export AB_PLUGINS_ENABLED=0
source astrabash.sh

# Enable plugins (default)
export AB_PLUGINS_ENABLED=1
source astrabash.sh
```

### Individual Plugin Control

```bash
# Disable a specific plugin (uppercase, hyphens → underscores)
export AB_PLUGIN_MYPLUGIN_ENABLED=0          # disables "myplugin"
export AB_PLUGIN_MY_AUDIT_PLUGIN_ENABLED=0   # disables "my-audit-plugin"

# Enable explicitly (redundant with default, but explicit)
export AB_PLUGIN_MYPLUGIN_ENABLED=1
```

### Runtime Control

```bash
# After boot, runtime deactivation
ab::plugin::deactivate "myplugin"

# Re-activate (calls on_activate again)
ab::plugin::activate "myplugin"

# Check status
ab::plugin::is_active "myplugin"   # exit 0 if active
ab::plugin::list                   # all registered plugins
ab::plugin::list_active            # only active plugins
```

---

## Plugin API Reference

```bash
# ── Registration & Lifecycle ──────────────────────────────────────────────────
ab::plugin::register    PLUGIN_ID          # register without activating
ab::plugin::activate    PLUGIN_ID          # call on_activate
ab::plugin::deactivate  PLUGIN_ID          # call on_deactivate
ab::plugin::reload      PLUGIN_ID          # deactivate + activate

# ── Status ────────────────────────────────────────────────────────────────────
ab::plugin::is_active   PLUGIN_ID          # exit 0 if active
ab::plugin::is_registered PLUGIN_ID        # exit 0 if registered (active or not)
ab::plugin::list                           # print all registered plugin IDs
ab::plugin::list_active                    # print only active plugin IDs

# ── Metadata ──────────────────────────────────────────────────────────────────
ab::plugin::info        PLUGIN_ID          # print all manifest fields
ab::plugin::version     PLUGIN_ID          # print version
ab::plugin::description PLUGIN_ID          # print description
```

---

## Common Use Cases

### Audit Logging Plugin

```bash
ab::plugin::audit::on_activate() {
  ab::import log
  ab::events::on "MODULE_LOADED"  ab::plugin::audit::_track
  ab::events::on "ERROR_THROWN"   ab::plugin::audit::_track_error
  ab::log::debug "[audit] Activated"
}

ab::plugin::audit::_track() {
  local module="$1"
  printf '[AUDIT] %s: module_loaded=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${module}" \
    >> "${AB_AUDIT_LOG:-/var/log/astrabash-audit.log}"
}

ab::plugin::audit::_track_error() {
  local msg="$1" code="$2"
  printf '[AUDIT] %s: error code=%s msg=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${code}" "${msg}" \
    >> "${AB_AUDIT_LOG:-/var/log/astrabash-audit.log}"
}
```

### Telemetry / Metrics Plugin

```bash
ab::plugin::metrics::on_activate() {
  ab::import log time
  _AB_PLUGIN_METRICS_IMPORT_COUNT=0
  _AB_PLUGIN_METRICS_ERROR_COUNT=0
  ab::events::on "MODULE_LOADED" ab::plugin::metrics::_on_module
  ab::events::on "ERROR_THROWN"  ab::plugin::metrics::_on_error
  ab::events::on "BOOT_COMPLETE" ab::plugin::metrics::_on_boot
}

ab::plugin::metrics::_on_module() {
  _AB_PLUGIN_METRICS_IMPORT_COUNT=$(( _AB_PLUGIN_METRICS_IMPORT_COUNT + 1 ))
}

ab::plugin::metrics::_on_error() {
  _AB_PLUGIN_METRICS_ERROR_COUNT=$(( _AB_PLUGIN_METRICS_ERROR_COUNT + 1 ))
}

ab::plugin::metrics::_on_boot() {
  ab::log::info "[metrics] Boot: ${_AB_PLUGIN_METRICS_IMPORT_COUNT} modules loaded"
}
```

### Error Reporter Plugin

```bash
ab::plugin::errreport::on_activate() {
  ab::import log http
  ab::events::on "ERROR_THROWN" ab::plugin::errreport::_send
}

ab::plugin::errreport::_send() {
  local msg="$1" code="$2"
  local webhook_url="${AB_ERROR_WEBHOOK:-}"
  [[ -z "${webhook_url}" ]] && return 0

  # Non-blocking: send error to webhook in background
  ab::task::run_async bash -c "
    ab::http::post '${webhook_url}' \
      --json '{\"error\":\"${msg}\",\"code\":${code},\"host\":\"$(hostname)\"}' \
    2>/dev/null || true
  " 2>/dev/null || true
}
```

---

## Complete Plugin Template

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin: myplugin — Description of what this plugin does
# Author: Your Name   Version: 1.0.0
# =============================================================================

# ── Load guard ────────────────────────────────────────────────────────────────
[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_MYPLUGIN_LOADED=1

# ── Internal state (_AB_PLUGIN_MYPLUGIN_ prefix) ──────────────────────────────
_AB_PLUGIN_MYPLUGIN_ACTIVE=0
_AB_PLUGIN_MYPLUGIN_START_TIME=0
_AB_PLUGIN_MYPLUGIN_EVENT_COUNT=0

# ── Lifecycle ─────────────────────────────────────────────────────────────────

ab::plugin::myplugin::on_activate() {
  # Import modules INSIDE on_activate — NOT at file top
  ab::import log

  # Initialize state
  _AB_PLUGIN_MYPLUGIN_ACTIVE=1
  _AB_PLUGIN_MYPLUGIN_START_TIME="$(ab::compat::hrtime_ms)"

  # Subscribe to events
  ab::events::on "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::on "ERROR_THROWN"  ab::plugin::myplugin::_on_error

  ab::log::debug "[myplugin] Activated (v${AB_VERSION})"
}

ab::plugin::myplugin::on_deactivate() {
  # ALWAYS unsubscribe — prevents handler accumulation
  ab::events::off "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::off "ERROR_THROWN"  ab::plugin::myplugin::_on_error

  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  ab::log::debug "[myplugin] Deactivated" || true
}

# ── Event handlers ────────────────────────────────────────────────────────────

ab::plugin::myplugin::_on_boot() {
  local elapsed=$(( $(ab::compat::hrtime_ms) - _AB_PLUGIN_MYPLUGIN_START_TIME ))
  ab::log::debug "[myplugin] Boot complete in ${elapsed}ms"
}

ab::plugin::myplugin::_on_error() {
  local msg="$1"
  # Use || true — don't kill the error dispatch loop
  ab::log::warn "[myplugin] Caught error: ${msg}" || true
  _AB_PLUGIN_MYPLUGIN_EVENT_COUNT=$(( _AB_PLUGIN_MYPLUGIN_EVENT_COUNT + 1 ))
}

# ── Public API ────────────────────────────────────────────────────────────────

# Check if this plugin is currently active.
# Exit: 0 if active, 1 if not
ab::plugin::myplugin::is_active() {
  [[ "${_AB_PLUGIN_MYPLUGIN_ACTIVE}" -eq 1 ]]
}

# Get the number of events seen.
ab::plugin::myplugin::event_count() {
  printf '%d\n' "${_AB_PLUGIN_MYPLUGIN_EVENT_COUNT}"
}
```

---

## Common Pitfalls

### ❌ Importing Modules at the Top of `plugin.sh`

```bash
# WRONG — modules may not be loaded yet when plugin.sh is sourced
ab::import log   # at file top level — too early

[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0
```

```bash
# CORRECT — import inside on_activate
ab::plugin::myplugin::on_activate() {
  ab::import log   # safe — runtime is fully booted when on_activate is called
  ...
}
```

### ❌ Forgetting to Unsubscribe in `on_deactivate`

```bash
# WRONG — handler leaks, fires multiple times on reload
ab::plugin::myplugin::on_deactivate() {
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  # MISSING: ab::events::off ...
}
```

Each activation adds another handler. With N activations, each event fires N times.

### ❌ Using `exit 1` in Event Handlers

```bash
# WRONG — kills the event dispatch loop
ab::plugin::myplugin::_on_error() {
  local msg="$1"
  [[ -z "${msg}" ]] && exit 1   # KILLS THE EVENT BUS
}

# CORRECT — use return or || true
ab::plugin::myplugin::_on_error() {
  local msg="$1"
  [[ -z "${msg}" ]] && return 1   # safe return from handler
  ab::log::warn "[myplugin] ${msg}" || true
}
```

### ❌ Plugins Enabled in Tests

```bash
# WRONG — plugins affect test behavior, produce extra log output
source "${AB_ROOT_DIR}/astrabash.sh"

# CORRECT — always disable in tests
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
```
