#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Module & Function Registry
# =============================================================================
# The registry is the central in-memory kernel database for all runtime state.
# It tracks modules, loaded state, dependency declarations, exported functions,
# the function→module dispatch map, events, capabilities, and plugins.
#
# All registry state lives in global associative arrays prefixed _AB_REG_.
# Never access these arrays directly outside this file — use the registry API.
# =============================================================================

[[ -n "${_AB_REGISTRY_LOADED:-}" ]] && return 0
readonly _AB_REGISTRY_LOADED=1

# Dependency: compat must be loaded first
# shellcheck source=runtime/compat.sh
source "${AB_RUNTIME_DIR}/compat.sh"

# ---------------------------------------------------------------------------
# Registry tables (associative arrays)
# ---------------------------------------------------------------------------

# _AB_REG_MODULES[module_id]   = absolute path to module directory
# _AB_REG_LOADED[module_id]    = unix epoch ms when module was loaded (0 = not loaded)
# _AB_REG_DEPS[module_id]      = space-separated list of dependency module_ids
# _AB_REG_EXPORTS[module_id]   = space-separated list of exported function names
# _AB_REG_FUNC_MAP[func_name]  = module_id that owns this function
# _AB_REG_CACHE[key]           = arbitrary runtime cache values
# _AB_REG_EVENTS[event_name]   = newline-separated list of handler function names
# _AB_REG_CAPS[cap_name]       = selected backend binary/function for capability
# _AB_REG_PLUGINS[plugin_id]   = absolute path to plugin directory
# _AB_REG_META[module_id:key]  = arbitrary module metadata (version, tags, etc.)
# _AB_REG_STUBS[func_name]     = "1" if function is currently an autoload stub

ab::compat::declare_assoc _AB_REG_MODULES
ab::compat::declare_assoc _AB_REG_LOADED
ab::compat::declare_assoc _AB_REG_DEPS
ab::compat::declare_assoc _AB_REG_EXPORTS
ab::compat::declare_assoc _AB_REG_FUNC_MAP
ab::compat::declare_assoc _AB_REG_CACHE
ab::compat::declare_assoc _AB_REG_EVENTS
ab::compat::declare_assoc _AB_REG_CAPS
ab::compat::declare_assoc _AB_REG_PLUGINS
ab::compat::declare_assoc _AB_REG_META
ab::compat::declare_assoc _AB_REG_STUBS

# Fast counter for loaded modules — incremented in mark_loaded, avoids list scan
_AB_REG_LOADED_COUNT=0

# ---------------------------------------------------------------------------
# Module registration
# ---------------------------------------------------------------------------

# Register a module in the registry (does NOT load it).
# Usage: ab::registry::register_module MODULE_ID MODULE_DIR
ab::registry::register_module() {
  local id="$1" dir="$2"
  [[ -z "${id}" ]] && {
    printf '[registry] ERROR: register_module: id required\n' >&2
    return 1
  }
  [[ -z "${dir}" ]] && {
    printf '[registry] ERROR: register_module: dir required\n' >&2
    return 1
  }
  ab::compat::assoc_set _AB_REG_MODULES "${id}" "${dir}"
  ab::compat::assoc_set _AB_REG_LOADED "${id}" "0"
}

# Mark module as loaded, recording timestamp
ab::registry::mark_loaded() {
  local id="$1"
  local ts
  ts="$(ab::compat::hrtime_ms)"
  # Only increment counter if not already loaded
  local prev
  prev="$(ab::compat::assoc_get _AB_REG_LOADED "${id}")"
  if [[ -z "${prev}" || "${prev}" == "0" ]]; then
    _AB_REG_LOADED_COUNT=$((_AB_REG_LOADED_COUNT + 1))
  fi
  ab::compat::assoc_set _AB_REG_LOADED "${id}" "${ts}"
}

# Record dependencies for a module (space-separated dep ids)
ab::registry::set_deps() {
  local id="$1"
  shift
  ab::compat::assoc_set _AB_REG_DEPS "${id}" "$*"
}

# Record exported functions for a module (space-separated function names)
ab::registry::set_exports() {
  local id="$1"
  shift
  ab::compat::assoc_set _AB_REG_EXPORTS "${id}" "$*"
  local fn
  for fn in "$@"; do
    ab::compat::assoc_set _AB_REG_FUNC_MAP "${fn}" "${id}"
  done
}

# ---------------------------------------------------------------------------
# Query: modules
# ---------------------------------------------------------------------------

ab::registry::module_path() {
  ab::compat::assoc_get _AB_REG_MODULES "$1"
}

ab::registry::is_registered() {
  ab::compat::assoc_has _AB_REG_MODULES "$1"
}

ab::registry::is_loaded() {
  local ts
  ts="$(ab::compat::assoc_get _AB_REG_LOADED "$1")"
  [[ -n "${ts}" && "${ts}" != "0" ]]
}

ab::registry::get_deps() {
  ab::compat::assoc_get _AB_REG_DEPS "$1"
}

ab::registry::get_exports() {
  ab::compat::assoc_get _AB_REG_EXPORTS "$1"
}

# Return list of all registered module ids
ab::registry::list_modules() {
  ab::compat::assoc_keys _AB_REG_MODULES
}

# Return list of all loaded module ids
ab::registry::list_loaded() {
  local id
  for id in $(ab::compat::assoc_keys _AB_REG_LOADED); do
    local ts
    ts="$(ab::compat::assoc_get _AB_REG_LOADED "${id}")"
    [[ "${ts}" != "0" ]] && printf '%s\n' "${id}"
  done
  # Explicit rc=0: a module registered with ts=0 made the loop return 1 —
  # killing bare callers under set -e (scan_trailing_and 2026-12-15).
  return 0
}

# ---------------------------------------------------------------------------
# Query: functions
# ---------------------------------------------------------------------------

# Which module owns a function?
ab::registry::func_owner() {
  ab::compat::assoc_get _AB_REG_FUNC_MAP "$1"
}

ab::registry::func_registered() {
  ab::compat::assoc_has _AB_REG_FUNC_MAP "$1"
}

# ---------------------------------------------------------------------------
# Stub tracking
# ---------------------------------------------------------------------------

ab::registry::mark_stub() {
  ab::compat::assoc_set _AB_REG_STUBS "$1" "1"
}

ab::registry::unmark_stub() {
  ab::compat::assoc_unset _AB_REG_STUBS "$1"
}

ab::registry::is_stub() {
  ab::compat::assoc_has _AB_REG_STUBS "$1"
}

# ---------------------------------------------------------------------------
# Module metadata
# ---------------------------------------------------------------------------

ab::registry::set_meta() {
  local id="$1" key="$2" val="$3"
  ab::compat::assoc_set _AB_REG_META "${id}:${key}" "${val}"
}

ab::registry::get_meta() {
  local id="$1" key="$2"
  ab::compat::assoc_get _AB_REG_META "${id}:${key}"
}

# ---------------------------------------------------------------------------
# Plugin registry
# ---------------------------------------------------------------------------

ab::registry::register_plugin() {
  local id="$1" dir="$2"
  ab::compat::assoc_set _AB_REG_PLUGINS "${id}" "${dir}"
}

ab::registry::plugin_path() {
  ab::compat::assoc_get _AB_REG_PLUGINS "$1"
}

ab::registry::list_plugins() {
  ab::compat::assoc_keys _AB_REG_PLUGINS
}

# ---------------------------------------------------------------------------
# Capability registry
# ---------------------------------------------------------------------------

ab::registry::set_capability() {
  local cap="$1" backend="$2"
  ab::compat::assoc_set _AB_REG_CAPS "${cap}" "${backend}"
}

ab::registry::get_capability() {
  ab::compat::assoc_get _AB_REG_CAPS "$1"
}

ab::registry::has_capability() {
  ab::compat::assoc_has _AB_REG_CAPS "$1"
}

# ---------------------------------------------------------------------------
# Runtime cache
# ---------------------------------------------------------------------------

ab::registry::cache_set() {
  local key="$1" val="$2"
  ab::compat::assoc_set _AB_REG_CACHE "${key}" "${val}"
}

ab::registry::cache_get() {
  ab::compat::assoc_get _AB_REG_CACHE "$1"
}

ab::registry::cache_has() {
  ab::compat::assoc_has _AB_REG_CACHE "$1"
}

ab::registry::cache_delete() {
  ab::compat::assoc_unset _AB_REG_CACHE "$1"
}

ab::registry::cache_clear() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_REG_CACHE=()
  else
    _AB_REG_CACHE=()
  fi
}

# ---------------------------------------------------------------------------
# Event registry
# ---------------------------------------------------------------------------

# Subscribe handler to an event
ab::registry::event_subscribe() {
  local event="$1" handler="$2"
  local existing
  existing="$(ab::compat::assoc_get _AB_REG_EVENTS "${event}")"
  if [[ -z "${existing}" ]]; then
    ab::compat::assoc_set _AB_REG_EVENTS "${event}" "${handler}"
  else
    ab::compat::assoc_set _AB_REG_EVENTS "${event}" "${existing}"$'\n'"${handler}"
  fi
}

# Get handlers for event (newline-separated)
ab::registry::event_handlers() {
  ab::compat::assoc_get _AB_REG_EVENTS "$1"
}

# ---------------------------------------------------------------------------
# Registry diagnostics / dump
# ---------------------------------------------------------------------------

ab::registry::dump() {
  local section="${1:-all}"
  printf '\n\033[1;36m══ AstraBash Registry Dump ══\033[0m\n'

  if [[ "${section}" == "all" || "${section}" == "modules" ]]; then
    printf '\n\033[1;33m── Modules ──\033[0m\n'
    local id
    for id in $(ab::compat::assoc_keys _AB_REG_MODULES | tr ' ' '\n' | sort); do
      local loaded_ts
      loaded_ts="$(ab::compat::assoc_get _AB_REG_LOADED "${id}")"
      local status="unloaded"
      [[ "${loaded_ts}" != "0" ]] && status="loaded@${loaded_ts}ms"
      local path
      path="$(ab::compat::assoc_get _AB_REG_MODULES "${id}")"
      printf '  \033[0;32m%-20s\033[0m  %-18s  %s\n' "${id}" "${status}" "${path}"
    done
  fi

  if [[ "${section}" == "all" || "${section}" == "functions" ]]; then
    printf '\n\033[1;33m── Function Map ──\033[0m\n'
    local fn
    for fn in $(ab::compat::assoc_keys _AB_REG_FUNC_MAP | tr ' ' '\n' | sort); do
      local owner
      owner="$(ab::compat::assoc_get _AB_REG_FUNC_MAP "${fn}")"
      local stub_flag=""
      ab::compat::assoc_has _AB_REG_STUBS "${fn}" && stub_flag=" \033[0;33m[stub]\033[0m"
      printf "  \033[0;37m%-40s\033[0m → \033[0;36m%s\033[0m%b\n" "${fn}" "${owner}" "${stub_flag}"
    done
  fi

  if [[ "${section}" == "all" || "${section}" == "caps" ]]; then
    printf '\n\033[1;33m── Capabilities ──\033[0m\n'
    local cap
    for cap in $(ab::compat::assoc_keys _AB_REG_CAPS | tr ' ' '\n' | sort); do
      local backend
      backend="$(ab::compat::assoc_get _AB_REG_CAPS "${cap}")"
      printf '  \033[0;35m%-20s\033[0m  %s\n' "${cap}" "${backend}"
    done
  fi

  if [[ "${section}" == "all" || "${section}" == "plugins" ]]; then
    printf '\n\033[1;33m── Plugins ──\033[0m\n'
    local pid
    for pid in $(ab::compat::assoc_keys _AB_REG_PLUGINS | tr ' ' '\n' | sort); do
      local ppath
      ppath="$(ab::compat::assoc_get _AB_REG_PLUGINS "${pid}")"
      printf '  \033[0;95m%-20s\033[0m  %s\n' "${pid}" "${ppath}"
    done
  fi

  printf '\n\033[1;36m══ End Registry Dump ══\033[0m\n\n'
}

ab::registry::stats() {
  local n_modules n_funcs n_plugins n_caps n_cache
  # Use fork-free assoc_count with variable output (avoids all subshells)
  ab::compat::assoc_count _AB_REG_MODULES n_modules
  ab::compat::assoc_count _AB_REG_FUNC_MAP n_funcs
  ab::compat::assoc_count _AB_REG_PLUGINS n_plugins
  ab::compat::assoc_count _AB_REG_CAPS n_caps
  ab::compat::assoc_count _AB_REG_CACHE n_cache
  printf 'modules=%s loaded=%s functions=%s plugins=%s capabilities=%s cache_entries=%s\n' \
    "${n_modules}" "${_AB_REG_LOADED_COUNT}" "${n_funcs}" \
    "${n_plugins}" "${n_caps}" "${n_cache}"
}
