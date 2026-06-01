# Creating Plugins

A plugin extends the AstraBash runtime with cross-cutting behavior. Plugins are activated automatically at boot and can subscribe to lifecycle events.

---

## Plugin vs. Module

| | Module | Plugin |
|---|---|---|
| **Purpose** | Feature library | Runtime extension / integration |
| **Load trigger** | `ab::import <name>` | Auto-load at boot |
| **Directory** | `modules/<name>/` | `plugins/<name>/` |
| **Files** | `<name>.sh` + `manifest.sh` | `plugin.sh` + `plugin.manifest` |
| **Enable/disable** | `AB_BOOT_MODE` | `AB_PLUGINS_ENABLED` |
| **Test isolation** | Part of normal test boot | Disable with `AB_PLUGINS_ENABLED=0` |

Use a plugin when you need to:
- Subscribe to `BOOT_COMPLETE`, `ERROR_THROWN`, or other runtime events
- Register global handlers that activate without explicit user action
- Integrate with external systems at startup

---

## Step 1 — Create the Directory

```bash
mkdir -p plugins/myplugin
```

---

## Step 2 — Write the Manifest

```bash
cat > plugins/myplugin/plugin.manifest << 'EOF'
#!/usr/bin/env bash
# Plugin manifest: myplugin

AB_PLUGIN_ID="myplugin"
AB_PLUGIN_VERSION="1.0.0"
AB_PLUGIN_DESCRIPTION="Brief description of what this plugin does"
AB_PLUGIN_AUTHOR="Your Name"
AB_PLUGIN_MIN_RUNTIME="2.0.0"           # minimum AstraBash version required
AB_PLUGIN_DEPS=("log" "str")            # modules auto-imported before activation
AB_PLUGIN_HOOKS=("BOOT_COMPLETE" "ERROR_THROWN")
AB_PLUGIN_EXPORTS=(
  "ab::plugin::myplugin::on_activate"
  "ab::plugin::myplugin::on_deactivate"
  "ab::plugin::myplugin::greet"
)
EOF
```

### Manifest Fields

| Field | Required | Description |
|---|---|---|
| `AB_PLUGIN_ID` | ✅ | Unique identifier — matches directory name |
| `AB_PLUGIN_VERSION` | ✅ | SemVer |
| `AB_PLUGIN_DESCRIPTION` | ✅ | One-line description |
| `AB_PLUGIN_AUTHOR` | ✅ | Author name |
| `AB_PLUGIN_MIN_RUNTIME` | ✅ | Minimum `AB_VERSION` required |
| `AB_PLUGIN_DEPS` | ✅ | Modules auto-imported before activation |
| `AB_PLUGIN_HOOKS` | ✅ | Events this plugin handles |
| `AB_PLUGIN_EXPORTS` | ✅ | All public functions including `on_activate`/`on_deactivate` |

---

## Step 3 — Write the Implementation

```bash
cat > plugins/myplugin/plugin.sh << 'EOF'
#!/usr/bin/env bash
# =============================================================================
# AstraBash Plugin: myplugin — Brief description
# =============================================================================

# ── Load guard ────────────────────────────────────────────────────────────────
[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_MYPLUGIN_LOADED=1

# ── Internal state ────────────────────────────────────────────────────────────
_AB_PLUGIN_MYPLUGIN_ACTIVE=0
_AB_PLUGIN_MYPLUGIN_START_TIME=0

# ── Lifecycle Hooks ───────────────────────────────────────────────────────────

# Called automatically when plugin is activated at boot.
# Import modules and subscribe to events here (not at module top level).
ab::plugin::myplugin::on_activate() {
  # Subscribe to runtime events
  ab::events::on "BOOT_COMPLETE"  "ab::plugin::myplugin::_on_boot"
  ab::events::on "ERROR_THROWN"   "ab::plugin::myplugin::_on_error"

  # Set internal state
  _AB_PLUGIN_MYPLUGIN_ACTIVE=1
  _AB_PLUGIN_MYPLUGIN_START_TIME="$(ab::compat::hrtime_ms)"

  ab::log::debug "[plugin:myplugin] Activated (runtime v${AB_VERSION})"
}

# Called when plugin is deactivated (at shutdown or explicit deactivation).
# Unsubscribe from all events here to prevent handler leaks.
ab::plugin::myplugin::on_deactivate() {
  ab::events::off "BOOT_COMPLETE"  "ab::plugin::myplugin::_on_boot"
  ab::events::off "ERROR_THROWN"   "ab::plugin::myplugin::_on_error"

  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  ab::log::debug "[plugin:myplugin] Deactivated"
}

# ── Event Handlers ────────────────────────────────────────────────────────────

ab::plugin::myplugin::_on_boot() {
  local elapsed=$(( $(ab::compat::hrtime_ms) - _AB_PLUGIN_MYPLUGIN_START_TIME ))
  ab::log::debug "[plugin:myplugin] Boot complete (plugin ready in ${elapsed}ms)"
}

ab::plugin::myplugin::_on_error() {
  local err_msg="$1"
  ab::log::warn "[plugin:myplugin] Caught error: ${err_msg}"
}

# ── Public API ────────────────────────────────────────────────────────────────

# Check if the plugin is currently active.
# Usage: ab::plugin::myplugin::is_active
# Exit: 0 if active, 1 if not
ab::plugin::myplugin::is_active() {
  [[ "${_AB_PLUGIN_MYPLUGIN_ACTIVE}" -eq 1 ]]
}

# Example public function.
# Usage: ab::plugin::myplugin::greet [NAME]
ab::plugin::myplugin::greet() {
  local name="${1:-world}"
  ab::log::info "[plugin:myplugin] Hello, ${name}!"
}
EOF
```

---

## Step 4 — Test the Plugin

### Test with Plugin Enabled

```bash
bash -c '
  AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=1
  export AB_ROOT_DIR="${PWD}"
  source astrabash.sh
  ab::plugin::myplugin::greet "Alice"
'
```

### Test with Plugin Disabled (for isolation)

```bash
AB_PLUGINS_ENABLED=0 source astrabash.sh
# myplugin is not loaded — its functions don't exist
```

### Write a Test File

```bash
cat > tests/modules/test_myplugin.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Test with plugin enabled
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=1
AB_PLUGIN_MYPLUGIN_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n' "$1"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Plugin Activation"
_t_true "plugin is active"  ab::plugin::myplugin::is_active
_t_true "greet works"       ab::plugin::myplugin::greet "Alice"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
EOF
```

---

## Plugin Pitfalls

### ❌ Importing Modules at the Top Level

```bash
# WRONG — modules may not be loaded yet when plugin.sh is sourced
ab::import log

[[ -n "${_AB_PLUGIN_MYPLUGIN_LOADED:-}" ]] && return 0
```

```bash
# CORRECT — import inside on_activate
ab::plugin::myplugin::on_activate() {
  ab::import log   # safe here — runtime is fully booted
  ...
}
```

### ❌ Forgetting to Unsubscribe in `on_deactivate`

```bash
# WRONG — handler leaks to next boot
ab::plugin::myplugin::on_deactivate() {
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  # forgot: ab::events::off "BOOT_COMPLETE" "ab::plugin::myplugin::_on_boot"
}
```

Leaked handlers accumulate across reloads and fire multiple times.

### ❌ Using `set -e` in Event Handlers

Event handlers are called via the event bus. An unexpected exit from a handler kills the event dispatch loop. Wrap risky operations:

```bash
ab::plugin::myplugin::_on_error() {
  local msg="$1"
  # Use || true for operations that might fail
  ab::log::warn "[plugin:myplugin] ${msg}" || true
}
```

---

## Plugin Registration API

```bash
# Registration happens automatically at boot.
# For manual control:
ab::plugin::register "myplugin"      # register without activating
ab::plugin::activate "myplugin"      # activate (calls on_activate)
ab::plugin::deactivate "myplugin"    # deactivate (calls on_deactivate)
ab::plugin::list                     # list all registered plugins
ab::plugin::is_active "myplugin"     # → 0 if active, 1 if not
```

---

## Runtime Events Reference

| Event | Args | Description |
|---|---|---|
| `BOOT_START` | — | Beginning of `kernel.sh` execution |
| `BOOT_COMPLETE` | — | All subsystems loaded, capabilities detected |
| `MODULE_LOADED` | `module_name` | After each successful `ab::import` |
| `ERROR_THROWN` | `error_message` | On `ab::error::throw` |
| `PLUGIN_ACTIVATED` | `plugin_id` | After each plugin's `on_activate` completes |

Custom events:
```bash
# Fire a custom event
ab::events::emit "MY_CUSTOM_EVENT" "payload"

# Subscribe to it from anywhere
ab::events::on "MY_CUSTOM_EVENT" my_handler
```
