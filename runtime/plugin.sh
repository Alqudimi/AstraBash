#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Plugin Ecosystem
# =============================================================================
# Plugins extend AstraBash without modifying core. They follow the same
# manifest convention as modules, plus an activation lifecycle:
#
#   plugin.manifest  — metadata (same schema as module manifest + plugin fields)
#   plugin.sh        — implementation (sources automatically on activation)
#
# Plugin lifecycle:
#   discover → validate → register → activate → on_activate_hook
#
# Plugins can:
#   - Register new modules
#   - Subscribe to runtime events
#   - Declare new capabilities
#   - Override or extend existing functions
#   - Provide CLI subcommands
# =============================================================================

[[ -n "${_AB_PLUGIN_LOADED:-}" ]] && return 0
readonly _AB_PLUGIN_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"
source "${AB_RUNTIME_DIR}/error.sh"
source "${AB_RUNTIME_DIR}/manifest.sh"

_AB_PLUGIN_SEARCH_PATHS=()
_AB_PLUGIN_SEARCH_PATHS+=("${AB_ROOT_DIR}/plugins")
[[ -d "${HOME}/.astrabash/plugins" ]] &&
  _AB_PLUGIN_SEARCH_PATHS+=("${HOME}/.astrabash/plugins")

# ---------------------------------------------------------------------------
# Discover plugins from search paths
# Usage: ab::plugin::discover_all
# ---------------------------------------------------------------------------
ab::plugin::discover_all() {
  local search_path plugin_dir
  for search_path in "${_AB_PLUGIN_SEARCH_PATHS[@]}"; do
    [[ -d "${search_path}" ]] || continue
    for plugin_dir in "${search_path}"/*/; do
      [[ -d "${plugin_dir}" ]] || continue
      local manifest="${plugin_dir}/plugin.manifest"
      [[ -f "${manifest}" ]] || continue
      ab::plugin::register "${plugin_dir}" || true
    done
  done
}

# ---------------------------------------------------------------------------
# Register a plugin from its directory
# ---------------------------------------------------------------------------
ab::plugin::register() {
  local plugin_dir="$1"
  local manifest_path="${plugin_dir}/plugin.manifest"

  [[ -f "${manifest_path}" ]] || {
    printf '[plugin] WARN: no plugin.manifest in %s\n' "${plugin_dir}" >&2
    return 1
  }

  # Parse plugin manifest
  local id version description deps min_runtime
  local parsed
  parsed="$(
    AB_PLUGIN_LAZY=1
    AB_PLUGIN_DEPS=()
    AB_PLUGIN_EXPORTS=()

    # shellcheck source=/dev/null
    source "${manifest_path}" 2>/dev/null || exit 1

    printf 'ID=%s\n' "${AB_PLUGIN_ID:-}"
    printf 'VERSION=%s\n' "${AB_PLUGIN_VERSION:-}"
    printf 'DESCRIPTION=%s\n' "${AB_PLUGIN_DESCRIPTION:-}"
    printf 'DEPS=%s\n' "${AB_PLUGIN_DEPS[*]:-}"
    printf 'MIN_RUNTIME=%s\n' "${AB_PLUGIN_MIN_RUNTIME:-1.0.0}"
    printf 'AUTHOR=%s\n' "${AB_PLUGIN_AUTHOR:-}"
    printf 'HOOKS=%s\n' "${AB_PLUGIN_HOOKS[*]:-}"
    printf 'EXPORTS=%s\n' "${AB_PLUGIN_EXPORTS[*]:-}"
  )" || {
    printf '[plugin] ERROR: failed to source manifest: %s\n' "${manifest_path}" >&2
    return 1
  }

  local key val
  while IFS= read -r line; do
    key="${line%%=*}"
    val="${line#*=}"
    case "${key}" in
      ID) id="${val}" ;;
      VERSION) version="${val}" ;;
      DESCRIPTION) description="${val}" ;;
      DEPS) deps="${val}" ;;
      MIN_RUNTIME) min_runtime="${val}" ;;
      AUTHOR) author="${val}" ;;
      HOOKS) hooks="${val}" ;;
      EXPORTS) exports_list="${val}" ;;
    esac
  done <<<"${parsed}"

  [[ -z "${id}" ]] && {
    printf '[plugin] ERROR: AB_PLUGIN_ID not set in %s\n' "${manifest_path}" >&2
    return 1
  }

  ab::registry::register_plugin "${id}" "${plugin_dir}"
  ab::registry::set_meta "plugin:${id}" "version" "${version}"
  ab::registry::set_meta "plugin:${id}" "description" "${description}"
  ab::registry::set_meta "plugin:${id}" "deps" "${deps}"
  ab::registry::set_meta "plugin:${id}" "author" "${author:-}"
  ab::registry::set_meta "plugin:${id}" "hooks" "${hooks:-}"
  ab::registry::set_meta "plugin:${id}" "exports" "${exports_list:-}"
  ab::registry::set_meta "plugin:${id}" "activated" "0"

  printf '[plugin] Registered: %s v%s\n' "${id}" "${version}" >&2
  return 0
}

# ---------------------------------------------------------------------------
# Activate a plugin (source plugin.sh + run hooks)
# ---------------------------------------------------------------------------
ab::plugin::activate() {
  local id="$1"
  local plugin_dir
  plugin_dir="$(ab::registry::plugin_path "${id}")"

  if [[ -z "${plugin_dir}" ]]; then
    ab::error::throw "${AB_ERR_PLUGIN_INVALID}" "Plugin not registered: ${id}"
    return 1
  fi

  local already_activated
  already_activated="$(ab::registry::get_meta "plugin:${id}" "activated")"
  if [[ "${already_activated}" == "1" ]]; then
    return 0
  fi

  local plugin_file="${plugin_dir}/plugin.sh"
  if [[ ! -f "${plugin_file}" ]]; then
    ab::error::throw "${AB_ERR_PLUGIN_INVALID}" \
      "Plugin implementation missing: ${plugin_file}"
    return 1
  fi

  # Load plugin dep modules first
  local deps
  deps="$(ab::registry::get_meta "plugin:${id}" "deps")"
  if [[ -n "${deps}" ]] && ab::compat::function_exists "ab::autoload::preload_list"; then
    ab::autoload::preload_list "${deps}" || true
  fi

  # Source the plugin
  # shellcheck source=/dev/null
  source "${plugin_file}" || {
    ab::error::throw "${AB_ERR_PLUGIN_INVALID}" \
      "Failed to source plugin: ${plugin_file}"
    return 1
  }

  ab::registry::set_meta "plugin:${id}" "activated" "1"

  # Run on_activate hook if defined in plugin
  local hook_fn="ab::plugin::${id}::on_activate"
  if ab::compat::function_exists "${hook_fn}"; then
    "${hook_fn}" || true
  fi

  # Emit event
  ab::events::emit "PLUGIN_LOADED" "${id}" 2>/dev/null || true

  printf '[plugin] Activated: %s\n' "${id}" >&2
  return 0
}

# ---------------------------------------------------------------------------
# Deactivate / unload a plugin
# ---------------------------------------------------------------------------
ab::plugin::deactivate() {
  local id="$1"
  local hook_fn="ab::plugin::${id}::on_deactivate"
  if ab::compat::function_exists "${hook_fn}"; then
    "${hook_fn}" || true
  fi
  ab::registry::set_meta "plugin:${id}" "activated" "0"
}

# ---------------------------------------------------------------------------
# Activate all registered plugins
# ---------------------------------------------------------------------------
ab::plugin::activate_all() {
  local id
  for id in $(ab::registry::list_plugins | tr ' ' '\n'); do
    ab::plugin::activate "${id}" ||
      printf '[plugin] WARN: failed to activate plugin: %s\n' "${id}" >&2
  done
}

# ---------------------------------------------------------------------------
# Add a custom plugin search path
# ---------------------------------------------------------------------------
ab::plugin::add_search_path() {
  local path="$1"
  [[ -d "${path}" ]] || return 1
  _AB_PLUGIN_SEARCH_PATHS+=("${path}")
}

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------
ab::plugin::list() {
  printf '\n\033[1;36m── Installed Plugins ──\033[0m\n'
  local id
  for id in $(ab::registry::list_plugins | tr ' ' '\n' | sort); do
    local ver desc activated
    ver="$(ab::registry::get_meta "plugin:${id}" "version")"
    desc="$(ab::registry::get_meta "plugin:${id}" "description")"
    activated="$(ab::registry::get_meta "plugin:${id}" "activated")"
    local status_color="\033[0;33m" status_label="registered"
    [[ "${activated}" == "1" ]] && status_color="\033[0;32m" && status_label="active"
    printf "  ${status_color}%-20s\033[0m  v%-10s  %s\n" "${id}" "${ver}" "${desc}"
  done
  printf '\n'
}

ab::plugin::info() {
  local id="$1"
  [[ -z "$(ab::registry::plugin_path "${id}")" ]] && {
    printf '[plugin] Not found: %s\n' "${id}" >&2
    return 1
  }
  printf '\n\033[1;36m── Plugin: %s ──\033[0m\n' "${id}"
  printf '  Version:     %s\n' "$(ab::registry::get_meta "plugin:${id}" "version")"
  printf '  Description: %s\n' "$(ab::registry::get_meta "plugin:${id}" "description")"
  printf '  Author:      %s\n' "$(ab::registry::get_meta "plugin:${id}" "author")"
  printf '  Path:        %s\n' "$(ab::registry::plugin_path "${id}")"
  printf '  Activated:   %s\n' "$(ab::registry::get_meta "plugin:${id}" "activated")"
  printf '  Deps:        %s\n' "$(ab::registry::get_meta "plugin:${id}" "deps")"
  printf '\n'
}
