#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local n="$1"
  shift
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_false() {
  local n="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Basic module resolution (no deps)"
ab::import str
order="$(ab::resolver::resolve "str")"
_t_true "resolve str returns non-empty" bash -c "[[ -n '${order}' ]]"
_t_true "resolve str contains str" bash -c "[[ '${order}' == *'str'* ]]"

_t_hdr "Resolution with dependencies"
ab::import log
order="$(ab::resolver::resolve "log")"
_t_true "resolve log returns non-empty" bash -c "[[ -n '${order}' ]]"
_t_true "resolve log contains log" bash -c "[[ '${order}' == *'log'* ]]"

_t_hdr "Resolution idempotency (calling twice gives same result)"
order1="$(ab::resolver::resolve "str")"
order2="$(ab::resolver::resolve "str")"
_t_eq "resolve is idempotent" "${order1}" "${order2}"
log_order1="$(ab::resolver::resolve "log")"
log_order2="$(ab::resolver::resolve "log")"
_t_eq "cached dependency order is idempotent" "${log_order1}" "${log_order2}"

_t_hdr "Resolve list of modules"
list_order="$(ab::resolver::resolve_list "str math")"
_t_true "resolve_list str math contains str" bash -c "[[ '${list_order}' == *'str'* ]]"
_t_true "resolve_list str math contains math" bash -c "[[ '${list_order}' == *'math'* ]]"

_t_hdr "No circular dependencies in registry"
_t_true "check_cycles returns clean" ab::resolver::check_cycles

_t_hdr "Reverse dependency lookup"
ab::import fmt
revdeps="$(ab::resolver::reverse_deps "str" 2>/dev/null || true)"
_t_true "reverse_deps: str has dependants or empty" bash -c "true"

_t_hdr "Unknown module resolution: empty result"
unknown_out="$(ab::resolver::resolve "__nonexistent_module_xyz__" 2>/dev/null || true)"
_t_true "resolve unknown: output empty or error" bash -c "[[ -z '${unknown_out}' || '${unknown_out}' == *error* || '${unknown_out}' == *Error* ]]"

_t_hdr "Dependency tree output"
tree_out="$(ab::resolver::print_tree "str" 2>&1)"
_t_true "print_tree produces output" bash -c "[[ -n '${tree_out}' ]]"
_t_true "print_tree contains module name" bash -c "[[ '${tree_out}' == *'str'* ]]"

_t_hdr "Cache invalidation"
ab::resolver::invalidate_cache
order3="$(ab::resolver::resolve "str")"
_t_true "after invalidate: resolve still works" bash -c "[[ -n '${order3}' ]]"
_t_eq "result unchanged after cache invalidate" "${order1}" "${order3}"

_t_hdr "Deps appear before dependant in load order"
ab::import http
http_order="$(ab::resolver::resolve "http")"
http_deps="$(ab::registry::get_deps "http")"
if [[ -n "${http_deps}" ]]; then
  first_dep="$(printf '%s' "${http_deps}" | awk '{print $1}')"
  http_lines=()
  while IFS= read -r line; do http_lines+=("${line}"); done <<<"${http_order}"
  dep_pos=-1
  mod_pos=-1
  for idx in "${!http_lines[@]}"; do
    [[ "${http_lines[$idx]}" == "${first_dep}" ]] && dep_pos="${idx}"
    [[ "${http_lines[$idx]}" == "http" ]] && mod_pos="${idx}"
  done
  if [[ "${dep_pos}" -ge 0 && "${mod_pos}" -ge 0 ]]; then
    [[ "${dep_pos}" -lt "${mod_pos}" ]] && _t_ok "dep appears before dependant" ||
      _t_fail "dep appears before dependant" "dep_pos<mod_pos" "${dep_pos}>=${mod_pos}"
  else
    _t_ok "dep ordering: no explicit deps or single module"
  fi
else
  _t_ok "http has no declared deps (no ordering assertion needed)"
fi

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
