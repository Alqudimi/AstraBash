# =============================================================================
# AstraBash Runtime — Dependency Graph Resolver
# =============================================================================
# Resolves module dependencies in deterministic load order and exposes graph
# diagnostics used by the kernel, autoload engine, and developer tooling.
# =============================================================================

[[ -n "${_AB_RESOLVER_LOADED:-}" ]] && return 0
readonly _AB_RESOLVER_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"
source "${AB_RUNTIME_DIR}/error.sh"

ab::compat::declare_assoc _AB_RES_CACHE
ab::compat::declare_assoc _AB_RES_STATE
_AB_RES_ORDER=""
_AB_RES_TREE_SEEN=""

# ---------------------------------------------------------------------------
# Internal state helpers
# ---------------------------------------------------------------------------
ab::resolver::_clear_state() {
  local key
  for key in $(ab::compat::assoc_keys _AB_RES_STATE); do
    ab::compat::assoc_unset _AB_RES_STATE "${key}"
  done
  _AB_RES_ORDER=""
}

ab::resolver::_clear_cache() {
  local key
  for key in $(ab::compat::assoc_keys _AB_RES_CACHE); do
    ab::compat::assoc_unset _AB_RES_CACHE "${key}"
  done
}

ab::resolver::_visit() {
  local id="$1"
  local state

  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "Dependency module not registered: ${id}"
    return 1
  fi

  state="$(ab::compat::assoc_get _AB_RES_STATE "${id}")"
  if [[ "${state}" == "2" ]]; then
    return 0
  fi
  if [[ "${state}" == "1" ]]; then
    ab::error::throw "${AB_ERR_CIRCULAR_DEP}" \
      "Circular dependency detected at module '${id}'"
    return 1
  fi

  ab::compat::assoc_set _AB_RES_STATE "${id}" "1"
  local dep
  for dep in $(ab::registry::get_deps "${id}"); do
    ab::resolver::_visit "${dep}" || return $?
  done
  ab::compat::assoc_set _AB_RES_STATE "${id}" "2"
  _AB_RES_ORDER+="${id}"$'\n'
}

ab::resolver::_resolve_uncached() {
  local id="$1"
  ab::resolver::_clear_state
  ab::resolver::_visit "${id}" || return $?
  printf '%s' "${_AB_RES_ORDER}"
}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
# Print dependencies followed by MODULE_ID, one module per line.
ab::resolver::resolve() {
  local id="$1"
  local cached

  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "Module not registered: ${id}"
    return 1
  fi

  cached="$(ab::compat::assoc_get _AB_RES_CACHE "${id}")"
  if [[ -n "${cached}" ]]; then
    printf '%s' "${cached}"
    return 0
  fi

  local result
  result="$(ab::resolver::_resolve_uncached "${id}")" || return $?
  # Preserve the newline-separated result exactly for idempotent output.
  ab::compat::assoc_set _AB_RES_CACHE "${id}" "${result}"
  printf '%s' "${result}"
}

# Resolve a space-separated list of roots into one deterministic order.
ab::resolver::resolve_list() {
  local modules="$1"
  ab::resolver::_clear_state
  local id
  for id in ${modules}; do
    ab::resolver::_visit "${id}" || return $?
  done
  printf '%s' "${_AB_RES_ORDER}"
}

# Compatibility name documented by the architecture guide.
ab::resolver::dep_order() {
  ab::resolver::resolve_list "$1"
}

# Return all transitive dependencies, excluding MODULE_ID itself.
ab::resolver::transitive() {
  local id="$1"
  local order
  order="$(ab::resolver::resolve "${id}")" || return $?
  while IFS= read -r module; do
    [[ -n "${module}" && "${module}" != "${id}" ]] && printf '%s\n' "${module}"
  done <<<"${order}"
}

# Return modules that directly depend on MODULE_ID.
ab::resolver::reverse_deps() {
  local id="$1"
  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "Module not registered: ${id}"
    return 1
  fi

  local candidate dep
  for candidate in $(ab::registry::list_modules); do
    for dep in $(ab::registry::get_deps "${candidate}"); do
      [[ "${dep}" == "${id}" ]] && printf '%s\n' "${candidate}" && break
    done
  done
}

# Check one module or the complete registry for circular dependencies.
ab::resolver::check_circular() {
  local roots="${1:-$(ab::registry::list_modules)}"
  ab::resolver::_clear_state
  local id
  for id in ${roots}; do
    ab::resolver::_visit "${id}" || return $?
  done
  return 0
}

# Compatibility name used by existing runtime tests and doctor tooling.
ab::resolver::check_cycles() {
  ab::resolver::check_circular "${1:-}"
}

# Print an indented dependency tree for human diagnostics.
ab::resolver::_print_tree_node() {
  local id="$1" prefix="$2"
  printf '%s%s\n' "${prefix}" "${id}"
  local dep
  for dep in $(ab::registry::get_deps "${id}"); do
    if [[ "${_AB_RES_TREE_SEEN}" == *"|${dep}|"* ]]; then
      printf '%s%s (cycle)\n' "${prefix}  " "${dep}"
    else
      _AB_RES_TREE_SEEN+="|${dep}|"
      ab::resolver::_print_tree_node "${dep}" "${prefix}  "
    fi
  done
}

ab::resolver::print_tree() {
  local id="$1"
  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "Module not registered: ${id}"
    return 1
  fi
  _AB_RES_TREE_SEEN="|${id}|"
  ab::resolver::_print_tree_node "${id}" ""
}

# Compatibility name documented by the architecture guide.
ab::resolver::dep_tree() {
  ab::resolver::print_tree "$1"
}

ab::resolver::invalidate_cache() {
  ab::resolver::_clear_cache
}
