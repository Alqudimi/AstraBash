#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Function-Level Autoload Engine
# =============================================================================
# Implements lazy loading at the function granularity level.
#
# How it works:
#   1. At boot, for every registered module, stub functions are generated
#      for each exported function declared in the module manifest.
#   2. A stub is a thin shell function that, on first invocation:
#      a. Resolves the module's dependency graph
#      b. Loads all dependencies in topological order
#      c. Sources the module implementation file
#      d. Unregisters itself as a stub (real function now exists)
#      e. Tail-calls the real function with the original arguments
#   3. Subsequent calls invoke the real function directly — zero overhead.
#   4. The generated/autoload.map file pre-populates the func→module map,
#      so stub generation at boot is O(1) per function (table lookup only).
#
# Stub generation uses eval carefully — only module IDs and function names
# (both validated as [a-z_:] patterns) are interpolated.
# =============================================================================

[[ -n "${_AB_AUTOLOAD_LOADED:-}" ]] && return 0
readonly _AB_AUTOLOAD_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"
source "${AB_RUNTIME_DIR}/resolver.sh"
source "${AB_RUNTIME_DIR}/error.sh"

# ---------------------------------------------------------------------------
# Generate and install autoload stubs for all exports of a module
# Usage: ab::autoload::install_stubs MODULE_ID
# ---------------------------------------------------------------------------
ab::autoload::install_stubs() {
  local id="$1"
  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" "Module not registered: ${id}"
    return 1
  fi

  # Already loaded — no stubs needed
  if ab::registry::is_loaded "${id}"; then
    return 0
  fi

  local exports
  exports="$(ab::registry::get_exports "${id}")"
  local fn
  for fn in ${exports}; do
    ab::autoload::_install_stub "${fn}" "${id}"
  done
}

# ---------------------------------------------------------------------------
# Install a single autoload stub for one function
# ---------------------------------------------------------------------------
ab::autoload::_install_stub() {
  local func_name="$1" module_id="$2"

  # Validate names to prevent eval injection
  if [[ ! "${func_name}" =~ ^[a-zA-Z_:][a-zA-Z0-9_:]*$ ]]; then
    printf '[autoload] WARN: unsafe function name skipped: %s\n' "${func_name}" >&2
    return 1
  fi
  if [[ ! "${module_id}" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
    printf '[autoload] WARN: unsafe module id skipped: %s\n' "${module_id}" >&2
    return 1
  fi

  # If real function already exists, don't overwrite it with a stub
  if ab::compat::function_exists "${func_name}" &&
    ! ab::registry::is_stub "${func_name}"; then
    return 0
  fi

  # Generate the stub — carefully escaping everything that should not expand now
  eval "${func_name}() {
    ab::autoload::_load_and_dispatch '${module_id}' '${func_name}' \"\$@\"
  }"

  ab::registry::mark_stub "${func_name}"
}

# ---------------------------------------------------------------------------
# Core dispatch: load module then re-invoke the real function
# Called exclusively from generated stubs.
# ---------------------------------------------------------------------------
ab::autoload::_load_and_dispatch() {
  local module_id="$1" func_name="$2"
  shift 2

  # Load the module (handles dep graph + marks loaded)
  ab::autoload::load_module "${module_id}" || return $?

  # After loading, the real function should replace the stub.
  # Verify it exists as a real function now (not a stub)
  if ! ab::compat::function_exists "${func_name}"; then
    ab::error::throw "${AB_ERR_FUNC_NOT_FOUND}" \
      "Function '${func_name}' not defined after loading module '${module_id}'"
    return 127
  fi

  # Remove stub marker
  ab::registry::unmark_stub "${func_name}"

  # Tail-call the now-real function
  "${func_name}" "$@"
}

# ---------------------------------------------------------------------------
# Load a module: resolve deps → source implementation → register → emit event
# Usage: ab::autoload::load_module MODULE_ID
# ---------------------------------------------------------------------------
ab::autoload::load_module() {
  local id="$1"

  # Already loaded — idempotent
  if ab::registry::is_loaded "${id}"; then
    return 0
  fi

  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" "Module not registered: ${id}"
    return 1
  fi

  # Resolve and load dependencies first (topological order)
  local load_order
  load_order="$(ab::resolver::resolve "${id}")" || return $?

  local dep
  while IFS= read -r dep; do
    [[ -z "${dep}" || "${dep}" == "${id}" ]] && continue
    if ! ab::registry::is_loaded "${dep}"; then
      ab::autoload::_source_module "${dep}" || {
        local opt_deps
        opt_deps="$(ab::registry::get_meta "${id}" "optional_deps")"
        local is_optional=0
        local od
        for od in ${opt_deps}; do
          [[ "${od}" == "${dep}" ]] && is_optional=1 && break
        done
        if [[ "${is_optional}" == "0" ]]; then
          ab::error::throw "${AB_ERR_MODULE_LOAD_FAILED}" \
            "Failed to load dependency '${dep}' for module '${id}'"
          return 1
        fi
      }
    fi
  done <<<"${load_order}"

  # Source the module itself
  ab::autoload::_source_module "${id}" || return $?
}

# ---------------------------------------------------------------------------
# Source the implementation file of a module
# ---------------------------------------------------------------------------
ab::autoload::_source_module() {
  local id="$1"
  ab::registry::is_loaded "${id}" && return 0

  local module_dir
  module_dir="$(ab::registry::module_path "${id}")"

  # Locate the implementation file (convention: <id>.sh inside module dir)
  local impl_file="${module_dir}/${id}.sh"
  if [[ ! -f "${impl_file}" ]]; then
    # Fallback: any .sh that is not manifest.sh
    impl_file="$(find "${module_dir}" -maxdepth 1 -name "*.sh" \
      ! -name "manifest.sh" -print -quit 2>/dev/null)"
  fi

  if [[ ! -f "${impl_file}" ]]; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "Implementation file not found for module '${id}' in '${module_dir}'"
    return 1
  fi

  # Profile: record load start time
  local _load_start_ms=0
  if [[ "${AB_PROFILER_ENABLED:-0}" == "1" ]]; then
    _load_start_ms="$(ab::compat::hrtime_ms)"
  fi

  # Source the implementation
  # shellcheck source=/dev/null
  source "${impl_file}" || {
    ab::error::throw "${AB_ERR_MODULE_LOAD_FAILED}" \
      "Failed to source module implementation: ${impl_file}"
    return 1
  }

  # Mark loaded in registry
  ab::registry::mark_loaded "${id}"

  # Remove stubs that are now replaced by real functions
  local exports
  exports="$(ab::registry::get_exports "${id}")"
  local fn
  for fn in ${exports}; do
    ab::registry::unmark_stub "${fn}"
  done

  # Profile: record duration
  if [[ "${AB_PROFILER_ENABLED:-0}" == "1" ]] &&
    ab::compat::function_exists "ab::profiler::record_module_load"; then
    local _load_end_ms
    _load_end_ms="$(ab::compat::hrtime_ms)"
    ab::profiler::record_module_load "${id}" \
      "$((_load_end_ms - _load_start_ms))ms"
  fi

  # Emit event
  ab::events::emit "MODULE_LOADED" "${id}" 2>/dev/null || true

  # Run on_load hook if defined in module
  local hook_fn="ab::${id}::on_load"
  if ab::compat::function_exists "${hook_fn}"; then
    "${hook_fn}" || true
  fi

  return 0
}

# ---------------------------------------------------------------------------
# Preload a module explicitly (bypasses lazy loading)
# ---------------------------------------------------------------------------
ab::autoload::preload() {
  local id="$1"
  ab::autoload::load_module "${id}"
}

# ---------------------------------------------------------------------------
# Preload a list of modules in topological order
# ---------------------------------------------------------------------------
ab::autoload::preload_list() {
  local load_order
  load_order="$(ab::resolver::resolve_list "$*")" || return $?
  local id
  while IFS= read -r id; do
    [[ -z "${id}" ]] && continue
    ab::autoload::load_module "${id}" || return $?
  done <<<"${load_order}"
}

# ---------------------------------------------------------------------------
# Install stubs for all registered modules (called at boot)
# ---------------------------------------------------------------------------
ab::autoload::install_all_stubs() {
  local id
  for id in $(ab::registry::list_modules | tr ' ' '\n'); do
    ab::autoload::install_stubs "${id}" || true
  done
}

# ---------------------------------------------------------------------------
# Regenerate the autoload map file (called by build system)
# Format: one line per exported function: FUNC_NAME|MODULE_ID
# ---------------------------------------------------------------------------
ab::autoload::generate_map() {
  local output_file="${1:-${AB_ROOT_DIR}/generated/autoload.map}"
  local dir
  dir="$(dirname "${output_file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}"

  {
    printf '# AstraBash Autoload Map — generated at %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    printf '# Format: FUNCTION_NAME|MODULE_ID\n'
    printf '#\n'

    local id
    for id in $(ab::registry::list_modules | tr ' ' '\n' | sort); do
      local exports
      exports="$(ab::registry::get_exports "${id}")"
      local fn
      for fn in ${exports}; do
        printf '%s|%s\n' "${fn}" "${id}"
      done
    done
  } >"${output_file}"

  printf '[autoload] Generated map: %s (%d functions)\n' \
    "${output_file}" "$(grep -c '|' "${output_file}" 2>/dev/null || echo 0)" >&2
}

# ---------------------------------------------------------------------------
# Load a pre-generated autoload map (fast boot path)
# Populates func→module registry from the flat file instead of scanning.
# ---------------------------------------------------------------------------
ab::autoload::load_map() {
  local map_file="${1:-${AB_ROOT_DIR}/generated/autoload.map}"
  [[ -f "${map_file}" ]] || return 1

  local line fn mod
  while IFS= read -r line; do
    [[ "${line}" =~ ^# ]] && continue
    [[ -z "${line}" ]] && continue
    fn="${line%%|*}"
    mod="${line#*|}"
    ab::compat::assoc_set _AB_REG_FUNC_MAP "${fn}" "${mod}"
  done <"${map_file}"
}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------
ab::autoload::status() {
  local total_stubs=0 total_real=0 total_registered=0

  local id
  for id in $(ab::registry::list_modules | tr ' ' '\n'); do
    local exports
    exports="$(ab::registry::get_exports "${id}")"
    local fn
    for fn in ${exports}; do
      total_registered=$((total_registered + 1))
      if ab::registry::is_stub "${fn}"; then
        total_stubs=$((total_stubs + 1))
      elif ab::compat::function_exists "${fn}"; then
        total_real=$((total_real + 1))
      fi
    done
  done

  local loaded_count
  loaded_count="$(ab::registry::list_loaded | wc -l | tr -d ' ')"
  local total_modules
  total_modules="$(ab::registry::list_modules | wc -w | tr -d ' ')"

  printf '\n\033[1;36m── Autoload Status ──\033[0m\n'
  printf '  Modules registered:  %d\n' "${total_modules}"
  printf '  Modules loaded:      %d\n' "${loaded_count}"
  printf '  Functions (total):   %d\n' "${total_registered}"
  printf '  Functions (real):    \033[0;32m%d\033[0m\n' "${total_real}"
  printf '  Functions (stub):    \033[0;33m%d\033[0m\n' "${total_stubs}"
  printf '\n'
}
