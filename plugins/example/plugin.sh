#!/usr/bin/env bash
# =============================================================================
# AstraBash Example Plugin
# =============================================================================
# This plugin demonstrates all aspects of the AstraBash plugin ecosystem:
#   - Lifecycle hooks (on_activate, on_deactivate)
#   - Event subscriptions (BOOT_COMPLETE, MODULE_LOADED, ERROR_THROWN)
#   - Adding new public API functions
#   - Interacting with core modules
# =============================================================================

[[ -n "${_AB_PLUGIN_EXAMPLE_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_EXAMPLE_LOADED=1

_AB_EXAMPLE_GREET_COUNT=0

# ---------------------------------------------------------------------------
# Lifecycle: called when plugin is activated by the runtime
# ---------------------------------------------------------------------------
ab::plugin::example::on_activate() {
  # Subscribe to runtime events
  ab::events::on "BOOT_COMPLETE" "ab::plugin::example::on_boot_complete"
  ab::events::on "MODULE_LOADED" "ab::plugin::example::on_module_loaded"
  ab::events::on "ERROR_THROWN" "ab::plugin::example::on_error"

  printf '[plugin:example] Activated and subscribed to runtime events\n' >&2
}

# ---------------------------------------------------------------------------
# Lifecycle: called when plugin is deactivated
# ---------------------------------------------------------------------------
ab::plugin::example::on_deactivate() {
  ab::events::off "BOOT_COMPLETE" "ab::plugin::example::on_boot_complete"
  ab::events::off "MODULE_LOADED" "ab::plugin::example::on_module_loaded"
  ab::events::off "ERROR_THROWN" "ab::plugin::example::on_error"
  printf '[plugin:example] Deactivated\n' >&2
}

# ---------------------------------------------------------------------------
# Event handlers
# ---------------------------------------------------------------------------

ab::plugin::example::on_boot_complete() {
  printf '[plugin:example] Runtime boot complete — AstraBash v%s is ready\n' \
    "${AB_VERSION:-?}" >&2
}

ab::plugin::example::on_module_loaded() {
  local event="$1" module_id="$2"
  printf '[plugin:example] Module loaded: %s\n' "${module_id}" >&2
}

ab::plugin::example::on_error() {
  local event="$1" code="$2" msg="$3"
  printf '[plugin:example] Error caught: [%s] %s\n' "${code}" "${msg}" >&2
}

# ---------------------------------------------------------------------------
# Public API function added by this plugin
# ---------------------------------------------------------------------------

# ab::plugin::example::greet NAME
# Demonstrates using core modules (str) from within a plugin
ab::plugin::example::greet() {
  local name="${1:-World}"

  # Lazy-load the str module if not already loaded
  if ! ab::registry::is_loaded "str"; then
    ab::autoload::load_module "str" 2>/dev/null || true
  fi

  # Use str module if available
  if ab::compat::function_exists "ab::str::upper"; then
    name="$(ab::str::upper "${name}")"
  fi

  ((_AB_EXAMPLE_GREET_COUNT++))
  printf 'Hello, %s! (greeted %d time(s) by example plugin)\n' \
    "${name}" "${_AB_EXAMPLE_GREET_COUNT}"
}
