#!/usr/bin/env bash
# =============================================================================
# AstraBash — Dependency Resolver
# =============================================================================
# Topological dependency resolution for the module system.
#
# Public API:
#   ab::resolver::resolve MODULE_ID       Print load order (deps first, one per line)
#   ab::resolver::resolve_list "A B ..."  Combined load order for several roots
#   ab::resolver::check_cycles            Exit 0 if the dependency graph is acyclic
#   ab::resolver::reverse_deps MODULE_ID  Print modules that depend on MODULE_ID
#   ab::resolver::print_tree MODULE_ID    Print an indented dependency tree
#   ab::resolver::invalidate_cache        Drop memoized resolution results
#
# Design notes:
#   * Deterministic order: dependencies are visited in the order declared in
#     each module manifest, so repeated resolution is stable.
#   * Optional dependencies (registry meta "optional_deps") are included only
#     when they are actually registered; missing optional deps are skipped
#     instead of failing resolution.
#   * Required dependencies that are not registered are kept in the output so
#     that ab::autoload::load_module surfaces the correct MODULE_NOT_FOUND /
#     MODULE_LOAD_FAILED error to the caller.
#   * Results are memoized in _AB_RESOLVER_CACHE keyed by root module id.
#     ab::resolver::invalidate_cache resets the memo.
#   * The traversal uses an iterative-safe recursive DFS with a per-run
#     visiting mark, so circular dependencies are detected, never looped.
# =============================================================================

[[ -n "${_AB_RESOLVER_LOADED:-}" ]] && return 0
readonly _AB_RESOLVER_LOADED=1

ab::compat::declare_assoc _AB_RESOLVER_CACHE

# Traversal state (reset by each public entry point)
_AB_RESOLVER_OUTPUT=()
_AB_RESOLVER_CYCLE=0
_AB_RESOLVER_RUN=0
ab::compat::declare_assoc _AB_RESOLVER_VISITING

# ---------------------------------------------------------------------------
# Internal: is MODULE_ID already in the current output list?
# ---------------------------------------------------------------------------
_ab_resolver_in_output() {
  local needle="$1" entry
  for entry in ${_AB_RESOLVER_OUTPUT[@]+"${_AB_RESOLVER_OUTPUT[@]}"}; do
    [[ "${entry}" == "${needle}" ]] && return 0
  done
  return 1
}

# ---------------------------------------------------------------------------
# Internal: DFS visitor — appends modules to _AB_RESOLVER_OUTPUT in
# topological order (dependencies always appended before dependants).
# Always returns 0. Sets _AB_RESOLVER_CYCLE=1 if a cycle is detected.
# ---------------------------------------------------------------------------
_ab_resolver_visit() {
  local id="$1"

  # Already emitted earlier in this traversal → deduplicate
  if _ab_resolver_in_output "${id}"; then
    return 0
  fi

  # On the current path? → circular dependency
  local mark
  mark="$(ab::compat::assoc_get _AB_RESOLVER_VISITING "${id}")"
  if [[ "${mark}" == "v${_AB_RESOLVER_RUN}" ]]; then
    _AB_RESOLVER_CYCLE=1
    return 0
  fi
  ab::compat::assoc_set _AB_RESOLVER_VISITING "${id}" "v${_AB_RESOLVER_RUN}"

  # Collect required + optional dependencies in declared order
  local deps opt all dep od is_opt
  deps="$(ab::registry::get_deps "${id}")"
  opt="$(ab::registry::get_meta "${id}" "optional_deps")"
  all="${deps}${opt:+ ${opt}}"

  for dep in ${all}; do
    [[ -z "${dep}" ]] && continue
    # Optional deps that are not registered are skipped silently
    is_opt=0
    for od in ${opt}; do
      [[ "${od}" == "${dep}" ]] && { is_opt=1; break; }
    done
    if [[ "${is_opt}" == "1" ]] && ! ab::registry::is_registered "${dep}"; then
      continue
    fi
    _ab_resolver_visit "${dep}"
  done

  # Append after all dependencies are appended
  _AB_RESOLVER_OUTPUT+=("${id}")
  return 0
}

# ---------------------------------------------------------------------------
# Internal: print the output list one module per line and memoize it.
# ---------------------------------------------------------------------------
_ab_resolver_emit() {
  local key="$1" entry order=""
  for entry in ${_AB_RESOLVER_OUTPUT[@]+"${_AB_RESOLVER_OUTPUT[@]}"}; do
    order+="${order:+$'\n'}${entry}"
  done
  if [[ -n "${order}" ]]; then
    printf '%s\n' "${order}"
    ab::compat::assoc_set _AB_RESOLVER_CACHE "${key}" "${order}"
  fi
}

# ---------------------------------------------------------------------------
# ab::resolver::resolve MODULE_ID
#   Print the topological load order for MODULE_ID (one id per line).
#   Exit codes: 0 ok · 1 module not registered / cycle detected
# ---------------------------------------------------------------------------
ab::resolver::resolve() {
  local id="${1:-}"
  if [[ -z "${id}" ]]; then
    printf '[resolver] ERROR: resolve: module id required\n' >&2
    return 2
  fi

  # Memoized result
  local cached
  cached="$(ab::compat::assoc_get _AB_RESOLVER_CACHE "${id}")"
  if [[ -n "${cached}" ]]; then
    printf '%s\n' "${cached}"
    return 0
  fi

  if ! ab::registry::is_registered "${id}"; then
    ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
      "resolver: module not registered: ${id}"
    return 1
  fi

  _AB_RESOLVER_OUTPUT=()
  _AB_RESOLVER_CYCLE=0
  _AB_RESOLVER_RUN=$((_AB_RESOLVER_RUN + 1))
  _ab_resolver_visit "${id}"

  if [[ "${_AB_RESOLVER_CYCLE}" == "1" ]]; then
    ab::error::throw "${AB_ERR_CIRCULAR_DEP}" \
      "resolver: circular dependency detected while resolving '${id}'"
    return 1
  fi

  _ab_resolver_emit "${id}"
  return 0
}

# ---------------------------------------------------------------------------
# ab::resolver::resolve_list "ID ..."  (also accepts ids as separate args)
#   Combined topological load order for several root modules.
# ---------------------------------------------------------------------------
ab::resolver::resolve_list() {
  local roots="$*"
  if [[ -z "${roots}" ]]; then
    printf '[resolver] ERROR: resolve_list: at least one module id required\n' >&2
    return 2
  fi

  local id
  for id in ${roots}; do
    if ! ab::registry::is_registered "${id}"; then
      ab::error::throw "${AB_ERR_MODULE_NOT_FOUND}" \
        "resolver: module not registered: ${id}"
      return 1
    fi
  done

  _AB_RESOLVER_OUTPUT=()
  _AB_RESOLVER_CYCLE=0
  _AB_RESOLVER_RUN=$((_AB_RESOLVER_RUN + 1))
  for id in ${roots}; do
    _ab_resolver_visit "${id}"
  done

  if [[ "${_AB_RESOLVER_CYCLE}" == "1" ]]; then
    ab::error::throw "${AB_ERR_CIRCULAR_DEP}" \
      "resolver: circular dependency detected while resolving { ${roots} }"
    return 1
  fi

  _ab_resolver_emit "list:${roots// /,}"
  return 0
}

# ---------------------------------------------------------------------------
# ab::resolver::check_cycles
#   Walk every registered module; exit 0 iff no circular dependency exists.
# ---------------------------------------------------------------------------
ab::resolver::check_cycles() {
  local id
  for id in $(ab::registry::list_modules); do
    _AB_RESOLVER_OUTPUT=()
    _AB_RESOLVER_CYCLE=0
    _AB_RESOLVER_RUN=$((_AB_RESOLVER_RUN + 1))
    _ab_resolver_visit "${id}"
    if [[ "${_AB_RESOLVER_CYCLE}" == "1" ]]; then
      printf '[resolver] Circular dependency detected at module: %s\n' "${id}" >&2
      return 1
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::resolver::reverse_deps MODULE_ID
#   Print every module whose declared dependencies include MODULE_ID.
# ---------------------------------------------------------------------------
ab::resolver::reverse_deps() {
  local target="${1:-}"
  if [[ -z "${target}" ]]; then
    printf '[resolver] ERROR: reverse_deps: module id required\n' >&2
    return 2
  fi

  local id deps dep
  for id in $(ab::registry::list_modules); do
    deps="$(ab::registry::get_deps "${id}") $(ab::registry::get_meta "${id}" "optional_deps")"
    for dep in ${deps}; do
      [[ "${dep}" == "${target}" ]] && printf '%s\n' "${id}"
    done
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::resolver::print_tree MODULE_ID
#   Print an indented dependency tree for MODULE_ID.
# ---------------------------------------------------------------------------
ab::resolver::print_tree() {
  local id="${1:-}"
  if [[ -z "${id}" ]]; then
    printf '[resolver] ERROR: print_tree: module id required\n' >&2
    return 2
  fi
  if ! ab::registry::is_registered "${id}"; then
    printf '[resolver] ERROR: module not registered: %s\n' "${id}" >&2
    return 1
  fi
  printf '%s\n' "${id}"
  _ab_resolver_tree "${id}" 1
}

_ab_resolver_tree() {
  local id="$1" depth="$2" indent="" i
  # Depth guard: never recurse forever, even on a (buggy) cyclic graph
  [[ "${depth}" -gt 16 ]] && return 0
  for ((i = 0; i < depth; i++)); do
    indent="    ${indent}"
  done

  local deps opt all dep
  deps="$(ab::registry::get_deps "${id}")"
  opt="$(ab::registry::get_meta "${id}" "optional_deps")"
  all="${deps}${opt:+ ${opt}}"

  if [[ -z "${all}" ]]; then
    printf '%s└─ (no dependencies)\n' "${indent}"
    return 0
  fi

  for dep in ${all}; do
    if ab::registry::is_registered "${dep}"; then
      printf '%s├─ %s\n' "${indent}" "${dep}"
      _ab_resolver_tree "${dep}" "$((depth + 1))"
    else
      printf '%s├─ %s (optional, not installed)\n' "${indent}" "${dep}"
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::resolver::invalidate_cache
#   Reset the memoized resolution results.
# ---------------------------------------------------------------------------
ab::resolver::invalidate_cache() {
  unset _AB_RESOLVER_CACHE 2>/dev/null || true
  ab::compat::declare_assoc _AB_RESOLVER_CACHE
  return 0
}

# ---------------------------------------------------------------------------
# Documented alias API (docs/dependency-resolution/index.md)
# ---------------------------------------------------------------------------

# ab::resolver::resolve_dep_order "ID ..." — alias of resolve_list
ab::resolver::resolve_dep_order() {
  ab::resolver::resolve_list "$@"
}

# ab::resolver::has_cycle [ID ...]
#   Exit 0 if a circular dependency exists (all registered modules when no
#   argument is given, otherwise only the sub-graph reachable from the given
#   roots). Complementary to check_cycles, which exits 0 when CLEAN.
ab::resolver::has_cycle() {
  local roots="$*"
  local id
  if [[ -z "${roots}" ]]; then
    ab::resolver::check_cycles && return 1 || return 0
  fi
  _AB_RESOLVER_OUTPUT=()
  _AB_RESOLVER_CYCLE=0
  _AB_RESOLVER_RUN=$((_AB_RESOLVER_RUN + 1))
  for id in ${roots}; do
    _ab_resolver_visit "${id}"
  done
  [[ "${_AB_RESOLVER_CYCLE}" == "1" ]]
}

# ab::resolver::get_deps ID — print the declared dependencies (required +
# optional) of a module, one per line.
ab::resolver::get_deps() {
  local id="${1:-}"
  if [[ -z "${id}" ]]; then
    printf '[resolver] ERROR: get_deps: module id required\n' >&2
    return 2
  fi
  if ! ab::registry::is_registered "${id}"; then
    printf '[resolver] ERROR: module not registered: %s\n' "${id}" >&2
    return 1
  fi
  local deps opt dep
  deps="$(ab::registry::get_deps "${id}")"
  opt="$(ab::registry::get_meta "${id}" "optional_deps")"
  for dep in ${deps} ${opt}; do
    printf '%s\n' "${dep}"
  done
  return 0
}
