#!/usr/bin/env bash
# =============================================================================
# AstraBash dependency resolver
# Resolves registered module manifests without loading module implementations.
# =============================================================================

[[ -n "${_AB_RESOLVER_LOADED:-}" ]] && return 0
readonly _AB_RESOLVER_LOADED=1

_AB_RESOLVER_RESULT=""
_AB_RESOLVER_SEEN=""
_AB_RESOLVER_ACTIVE=""
_AB_RESOLVER_CYCLE=0

_ab_resolver_contains() {
  local needle="$1" haystack=" $2 "
  [[ "${haystack}" == *" ${needle} "* ]]
}

_ab_resolver_visit() {
  local id="$1" dep
  [[ -z "${id}" ]] && return 0

  if _ab_resolver_contains "${id}" "${_AB_RESOLVER_ACTIVE}"; then
    printf '[resolver] ERROR: dependency cycle detected at %s\n' "${id}" >&2
    _AB_RESOLVER_CYCLE=1
    return 1
  fi
  _ab_resolver_contains "${id}" "${_AB_RESOLVER_SEEN}" && return 0

  if ! ab::registry::is_registered "${id}"; then
    printf '[resolver] ERROR: unknown module: %s\n' "${id}" >&2
    return 1
  fi

  _AB_RESOLVER_SEEN="${_AB_RESOLVER_SEEN} ${id}"
  _AB_RESOLVER_ACTIVE="${_AB_RESOLVER_ACTIVE} ${id}"
  for dep in $(ab::registry::get_deps "${id}"); do
    _ab_resolver_visit "${dep}" || return 1
  done
  _AB_RESOLVER_ACTIVE="${_AB_RESOLVER_ACTIVE% ${id}}"
  _AB_RESOLVER_RESULT+="${id}\n"
}

# Resolve one module and all dependencies in load order.
ab::resolver::resolve() {
  local id="${1:-}"
  [[ -n "${id}" ]] || {
    printf '[resolver] ERROR: module id required\n' >&2
    return 1
  }
  _AB_RESOLVER_RESULT=""
  _AB_RESOLVER_SEEN=""
  _AB_RESOLVER_ACTIVE=""
  _AB_RESOLVER_CYCLE=0
  _ab_resolver_visit "${id}" || return 1
  printf '%b' "${_AB_RESOLVER_RESULT}"
}

# Resolve a whitespace-separated list, de-duplicating shared dependencies.
ab::resolver::resolve_list() {
  [[ $# -gt 0 ]] || return 0
  _AB_RESOLVER_RESULT=""
  _AB_RESOLVER_SEEN=""
  _AB_RESOLVER_ACTIVE=""
  _AB_RESOLVER_CYCLE=0
  local id
  for id in $*; do
    _ab_resolver_visit "${id}" || return 1
  done
  printf '%b' "${_AB_RESOLVER_RESULT}"
}

ab::resolver::invalidate_cache() {
  _AB_RESOLVER_RESULT=""
  _AB_RESOLVER_SEEN=""
  _AB_RESOLVER_ACTIVE=""
  _AB_RESOLVER_CYCLE=0
}

ab::resolver::check_cycles() {
  local id
  for id in $(ab::registry::list_modules | tr ' ' '\n'); do
    _AB_RESOLVER_RESULT=""
    _AB_RESOLVER_SEEN=""
    _AB_RESOLVER_ACTIVE=""
    _AB_RESOLVER_CYCLE=0
    _ab_resolver_visit "${id}" >/dev/null || return 1
  done
  return 0
}

ab::resolver::reverse_deps() {
  local target="${1:-}" id
  [[ -n "${target}" ]] || return 1
  for id in $(ab::registry::list_modules | tr ' ' '\n'); do
    [[ "${id}" == "${target}" ]] && continue
    for dep in $(ab::registry::get_deps "${id}"); do
      [[ "${dep}" == "${target}" ]] && printf '%s\n' "${id}"
    done
  done
}

ab::resolver::print_tree() {
  local root="${1:-}" prefix="" dep
  [[ -n "${root}" ]] || return 1
  ab::registry::is_registered "${root}" || return 1
  printf '%s\n' "${root}"
  for dep in $(ab::registry::get_deps "${root}"); do
    printf '%s└── %s\n' "${prefix}" "${dep}"
  done
}
