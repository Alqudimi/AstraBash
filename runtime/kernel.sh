#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Kernel
# =============================================================================
# The kernel is the central boot orchestrator. It is the ONLY file that
# should be sourced by the public entry point (astrabash.sh). It:
#
#   1. Establishes AB_ROOT_DIR and AB_RUNTIME_DIR
#   2. Loads all runtime subsystems in dependency order
#   3. Scans modules/ and plugins/ directories
#   4. Generates autoload stubs for all registered modules
#   5. Optionally runs capability detection
#   6. Emits BOOT_COMPLETE
#
# Boot modes:
#   AB_BOOT_MODE=ultra   — fastest: reads manifests.cache (zero subshells, zero find)
#   AB_BOOT_MODE=fast    — load map from generated/autoload.map (default)
#   AB_BOOT_MODE=scan    — rescan all manifests (slower but always fresh)
#   AB_BOOT_MODE=minimal — only load kernel, no modules or plugins
#   AB_BOOT_MODE=preload — fast boot + eager-load all non-lazy modules
#
# Environment knobs (set before sourcing):
#   AB_BOOT_MODE          default: fast
#   AB_PROFILER_ENABLED   default: 0
#   AB_RUNTIME_DEBUG      default: 0
#   AB_RUNTIME_STRICT     default: 0
#   AB_PLUGINS_ENABLED    default: 1
#   AB_CAPS_ENABLED       default: 1
#   AB_CACHE_DIR          default: <root>/cache
# =============================================================================

[[ -n "${_AB_KERNEL_LOADED:-}" ]] && return 0
readonly _AB_KERNEL_LOADED=1

# ---------------------------------------------------------------------------
# 0. Resolve directory layout
# ---------------------------------------------------------------------------
if [[ -n "${ZSH_VERSION:-}" ]]; then
  # shellcheck disable=SC2296
  AB_KERNEL_FILE="${(%):-%x}"
else
  AB_KERNEL_FILE="${BASH_SOURCE[0]}"
fi

export AB_RUNTIME_DIR
AB_RUNTIME_DIR="$(cd "$(dirname "${AB_KERNEL_FILE}")" && pwd)"
export AB_ROOT_DIR
AB_ROOT_DIR="$(cd "${AB_RUNTIME_DIR}/.." && pwd)"

export AB_MODULES_DIR="${AB_MODULES_DIR:-${AB_ROOT_DIR}/modules}"
export AB_PLUGINS_DIR="${AB_PLUGINS_DIR:-${AB_ROOT_DIR}/plugins}"
export AB_CACHE_DIR="${AB_CACHE_DIR:-${AB_ROOT_DIR}/cache}"
export AB_GENERATED_DIR="${AB_GENERATED_DIR:-${AB_ROOT_DIR}/generated}"

export AB_VERSION="2.3.18"
export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"
export AB_PROFILER_ENABLED="${AB_PROFILER_ENABLED:-0}"
export AB_RUNTIME_DEBUG="${AB_RUNTIME_DEBUG:-0}"
export AB_RUNTIME_STRICT="${AB_RUNTIME_STRICT:-0}"
export AB_PLUGINS_ENABLED="${AB_PLUGINS_ENABLED:-1}"
export AB_CAPS_ENABLED="${AB_CAPS_ENABLED:-1}"

# ---------------------------------------------------------------------------
# 1. Load runtime subsystems (order matters — each depends on earlier ones)
# ---------------------------------------------------------------------------
_ab_kernel_source() {
  local f="${AB_RUNTIME_DIR}/$1"
  if [[ ! -f "${f}" ]]; then
    printf '[kernel] FATAL: runtime subsystem missing: %s\n' "${f}" >&2
    return 1
  fi
  # shellcheck source=/dev/null
  source "${f}"
}

_ab_kernel_source "compat.sh"     || return 1
_ab_kernel_source "registry.sh"   || return 1
_ab_kernel_source "error.sh"      || return 1
_ab_kernel_source "cache.sh"      || return 1
_ab_kernel_source "profiler.sh"   || return 1
_ab_kernel_source "events.sh"     || return 1
_ab_kernel_source "signal.sh"     || return 1
_ab_kernel_source "lock.sh"       || return 1
_ab_kernel_source "context.sh"    || true
_ab_kernel_source "capability.sh" || return 1
_ab_kernel_source "manifest.sh"   || return 1
_ab_kernel_source "resolver.sh"   || return 1
_ab_kernel_source "autoload.sh"   || return 1
_ab_kernel_source "plugin.sh"     || return 1

# ---------------------------------------------------------------------------
# 2. Install ERR trap if strict mode
# ---------------------------------------------------------------------------
if [[ "${AB_RUNTIME_STRICT}" == "1" ]]; then
  ab::error::install_trap
fi

# ---------------------------------------------------------------------------
# 3. Boot begins — record start time
# ---------------------------------------------------------------------------
ab::profiler::record_boot
ab::events::emit "BOOT_START"

if [[ "${AB_RUNTIME_DEBUG}" == "1" ]]; then
  printf '\033[0;90m[kernel] AstraBash v%s booting (mode=%s, shell=%s %s)\033[0m\n' \
    "${AB_VERSION}" "${AB_BOOT_MODE}" "${AB_SHELL}" "${AB_SHELL_VERSION}" >&2
fi

# ---------------------------------------------------------------------------
# 4. Discover and register modules
# ---------------------------------------------------------------------------

# _ab_kernel_load_manifests_cache CACHE_FILE
# Ultra-fast path: read all manifest data from a flat cache file.
# Zero subshells, zero find calls — O(n) file read only.
# Format v2: ID|VERSION|LAZY|DEPS|REQUIRES|TAGS|EXPORTS|DIR  (8 fields)
# Format v1: ID|VERSION|LAZY|DEPS|REQUIRES|TAGS|DIR          (7 fields, legacy)
_ab_kernel_load_manifests_cache() {
  local cache_file="$1"
  local id version lazy deps requires tags f7 f8
  while IFS='|' read -r id version lazy deps requires tags f7 f8; do
    # Skip comment lines and blank lines
    [[ "${id}" == \#* || -z "${id}" ]] && continue
    # Detect format version by presence of 8th field
    if [[ -n "${f8}" ]]; then
      # v2: f7=exports, f8=dir
      ab::manifest::register_from_cache \
        "${id}" "${version}" "${lazy}" "${deps}" "${requires}" "${tags}" "${f7}" "${f8}" \
        2>/dev/null || true
    else
      # v1 legacy: f7=dir (no exports)
      ab::manifest::register_from_cache \
        "${id}" "${version}" "${lazy}" "${deps}" "${requires}" "${tags}" "${f7}" \
        2>/dev/null || true
    fi
  done < "${cache_file}"
}

_ab_kernel_discover_modules() {
  local map_file="${AB_GENERATED_DIR}/autoload.map"
  local cache_file="${AB_GENERATED_DIR}/manifests.cache"

  if [[ "${AB_BOOT_MODE}" == "ultra" && -f "${cache_file}" && -f "${map_file}" ]]; then
    # Ultra path: pre-parsed cache — zero subshells, zero find calls
    if [[ "${AB_RUNTIME_DEBUG}" == "1" ]]; then
      printf '\033[0;90m[kernel] ultra boot: loading manifests.cache\033[0m\n' >&2
    fi
    _ab_kernel_load_manifests_cache "${cache_file}"
    ab::autoload::load_map "${map_file}" 2>/dev/null || true

  elif [[ "${AB_BOOT_MODE}" == "fast" && -f "${map_file}" ]]; then
    # Fast path: load pre-generated function→module map
    # Still need manifests for dep graph — scan them (manifests are tiny)
    if [[ -d "${AB_MODULES_DIR}" ]]; then
      local manifest_file
      while IFS= read -r -d '' manifest_file; do
        local dir
        dir="$(dirname "${manifest_file}")"
        ab::manifest::load "${dir}" 2>/dev/null || true
      done < <(find "${AB_MODULES_DIR}" -maxdepth 2 -name "manifest.sh" -print0 2>/dev/null)
    fi
    # Fast-populate func→module map from generated file
    ab::autoload::load_map "${map_file}" 2>/dev/null || true

  else
    # Scan mode: discover all manifests fresh
    if [[ -d "${AB_MODULES_DIR}" ]]; then
      local manifest_file
      while IFS= read -r -d '' manifest_file; do
        local dir
        dir="$(dirname "${manifest_file}")"
        ab::manifest::load "${dir}" 2>/dev/null || true
      done < <(find "${AB_MODULES_DIR}" -maxdepth 2 -name "manifest.sh" -print0 2>/dev/null)
    fi
  fi
}

if [[ "${AB_BOOT_MODE}" != "minimal" ]]; then
  ab::profiler::start "kernel.discover_modules"
  _ab_kernel_discover_modules
  ab::profiler::stop  "kernel.discover_modules"
fi

# ---------------------------------------------------------------------------
# 5. Install autoload stubs for all registered modules
# ---------------------------------------------------------------------------
# Stubs allow calling module functions without an explicit ab::import first.
# They are optional: set AB_AUTOLOAD_STUBS=1 to enable them at boot.
# In most cases ab::import is used explicitly, making stubs unnecessary and
# their mass-eval at boot consumes significant memory/time for large module
# sets. Default is off; preload mode forces stubs on.
export AB_AUTOLOAD_STUBS="${AB_AUTOLOAD_STUBS:-0}"
if [[ "${AB_BOOT_MODE}" == "preload" ]]; then
  AB_AUTOLOAD_STUBS=1
fi

if [[ "${AB_BOOT_MODE}" != "minimal" && "${AB_AUTOLOAD_STUBS}" == "1" ]]; then
  ab::profiler::start "kernel.install_stubs"
  ab::autoload::install_all_stubs
  ab::profiler::stop  "kernel.install_stubs"
fi

# ---------------------------------------------------------------------------
# 6. Capability detection
# ---------------------------------------------------------------------------
if [[ "${AB_CAPS_ENABLED}" == "1" && "${AB_BOOT_MODE}" != "minimal" ]]; then
  ab::profiler::start "kernel.capabilities"
  ab::capability::detect_all
  ab::profiler::stop  "kernel.capabilities"
fi

# ---------------------------------------------------------------------------
# 7. Plugin discovery and activation
# ---------------------------------------------------------------------------
if [[ "${AB_PLUGINS_ENABLED}" == "1" && "${AB_BOOT_MODE}" != "minimal" ]]; then
  ab::profiler::start "kernel.plugins"
  ab::plugin::discover_all
  ab::plugin::activate_all
  ab::profiler::stop  "kernel.plugins"
fi

# ---------------------------------------------------------------------------
# 8. Preload mode — eagerly source all non-lazy modules
# ---------------------------------------------------------------------------
_ab_kernel_preload_modules() {
  ab::profiler::start "kernel.preload"
  local _preload_id _lazy
  for _preload_id in $(ab::registry::list_modules | tr ' ' '\n'); do
    _lazy="$(ab::registry::get_meta "${_preload_id}" "lazy")"
    if [[ "${_lazy}" != "1" ]]; then
      ab::autoload::load_module "${_preload_id}" 2>/dev/null || true
    fi
  done
  ab::profiler::stop "kernel.preload"
}

if [[ "${AB_BOOT_MODE}" == "preload" ]]; then
  _ab_kernel_preload_modules
fi

# ---------------------------------------------------------------------------
# 9. Boot complete
# ---------------------------------------------------------------------------
ab::events::emit "BOOT_COMPLETE"

if [[ "${AB_RUNTIME_DEBUG}" == "1" ]]; then
  _AB_KERNEL_BOOT_END_MS="$(ab::compat::hrtime_ms)"
  _AB_KERNEL_STATS="$(ab::registry::stats)"
  printf '\033[0;90m[kernel] Boot complete — %s\033[0m\n' "${_AB_KERNEL_STATS}" >&2
fi

# ---------------------------------------------------------------------------
# Public runtime API aliases
# ---------------------------------------------------------------------------

# ab::import MODULE_ID... — explicitly load one or more modules by id
ab::import() {
  local id
  for id in "$@"; do
    ab::autoload::load_module "${id}" || return $?
  done
}

# ab::require MODULE_ID... — load or throw if not available
ab::require() {
  local id
  for id in "$@"; do
    ab::autoload::load_module "${id}" || {
      ab::error::fatal "${AB_ERR_MODULE_NOT_FOUND}" "Required module not available: ${id}"
    }
  done
}

# ab::loaded MODULE_ID — check if a module is loaded
ab::loaded() {
  ab::registry::is_loaded "$1"
}

# ab::available FUNC_NAME — check if a function is registered
ab::available() {
  ab::registry::func_registered "$1"
}

# ab::version — print runtime version
ab::version() {
  printf 'AstraBash Runtime v%s (%s %s)\n' \
    "${AB_VERSION}" "${AB_SHELL}" "${AB_SHELL_VERSION}"
}

# ab::info — print runtime summary
ab::info() {
  printf '\n\033[1;36m╔══════════════════════════════════════╗\033[0m\n'
  printf '\033[1;36m║     AstraBash Runtime v%-14s║\033[0m\n' "${AB_VERSION} "
  printf '\033[1;36m╚══════════════════════════════════════╝\033[0m\n'
  printf '  Shell:       %s %s\n' "${AB_SHELL}" "${AB_SHELL_VERSION}"
  printf '  Boot mode:   %s\n'   "${AB_BOOT_MODE}"
  printf '  Root:        %s\n'   "${AB_ROOT_DIR}"
  printf '  %s\n' "$(ab::registry::stats)"
  printf '  Cache:       %s\n'   "$(ab::cache::stats)"
  printf '\n'
}

# ab::doctor — run runtime diagnostics
ab::doctor() {
  printf '\n\033[1;36m══ AstraBash Doctor ══\033[0m\n\n'

  # 1. Shell version
  printf '  \033[1;33mShell\033[0m\n'
  printf '    %s %s' "${AB_SHELL}" "${AB_SHELL_VERSION}"
  if [[ "${AB_SHELL}" == "bash" && "${BASH_VERSINFO[0]}" -ge 5 ]]; then
    printf ' \033[0;32m✔ (Bash 5+ — full feature support)\033[0m\n'
  elif [[ "${AB_SHELL}" == "bash" && "${BASH_VERSINFO[0]}" -ge 4 ]]; then
    printf ' \033[0;33m✔ (Bash 4 — some features unavailable)\033[0m\n'
  else
    printf ' \033[0;32m✔\033[0m\n'
  fi

  # 2. Module registry health
  printf '\n  \033[1;33mModule Registry\033[0m\n'
  local total_mod loaded_mod
  total_mod="$(ab::registry::list_modules | wc -w | tr -d ' ')"
  loaded_mod="$(ab::registry::list_loaded | wc -l | tr -d ' ')"
  printf '    Registered: %s  Loaded: %s\n' "${total_mod}" "${loaded_mod}"

  # 3. Circular dependency check
  printf '\n  \033[1;33mDependency Graph\033[0m\n'
  if ab::resolver::check_cycles 2>/dev/null; then
    printf '    \033[0;32m✔ No circular dependencies\033[0m\n'
  else
    printf '    \033[0;31m✖ Circular dependencies detected (run: ab doctor --verbose)\033[0m\n'
  fi

  # 4. Capabilities
  printf '\n  \033[1;33mCapabilities\033[0m\n'
  local cap
  for cap in json http hash_sha256 base64 ssl; do
    local backend
    backend="$(ab::registry::get_capability "${cap}" 2>/dev/null)"
    if [[ -z "${backend}" || "${backend}" == "none" ]]; then
      printf '    \033[0;31m✖ %-15s  unavailable\033[0m\n' "${cap}"
    else
      printf '    \033[0;32m✔ %-15s  %s\033[0m\n' "${cap}" "${backend}"
    fi
  done

  # 5. Generated assets
  printf '\n  \033[1;33mGenerated Assets\033[0m\n'
  local asset
  for asset in autoload.map manifests.cache index.sh; do
    local apath="${AB_GENERATED_DIR}/${asset}"
    if [[ -f "${apath}" ]]; then
      local ts
      ts="$(date -r "${apath}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null \
            || stat -c '%y' "${apath}" 2>/dev/null | cut -c1-19 \
            || printf 'unknown')"
      printf '    \033[0;32m✔ %s\033[0m  (%s)\n' "${asset}" "${ts}"
    else
      printf '    \033[0;33m◌ %s  (not generated — run: ab generate)\033[0m\n' "${asset}"
    fi
  done

  # 6. Plugin status
  printf '\n  \033[1;33mPlugins\033[0m\n'
  local plugin_count
  plugin_count="$(ab::registry::list_plugins | wc -w | tr -d ' ')"
  printf '    Installed: %s\n' "${plugin_count}"

  printf '\n\033[1;36m══ Doctor Complete ══\033[0m\n\n'
}
