#!/usr/bin/env bash
# =============================================================================
# Test Suite: build artifacts (generated/ integrity + portability)
# Ensures `ab build` output is tracked, well-formed, and clone-portable
# (no absolute build-machine paths baked into generated files).
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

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
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "true" "false"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ---------------------------------------------------------------------------
_t_hdr "Generated assets exist and are non-empty"

for asset in autoload.map index.sh manifests.cache; do
  _gen="${AB_ROOT_DIR}/generated/${asset}"
  if [[ -s "${_gen}" ]]; then
    _t_ok "generated/${asset} exists and is non-empty"
  else
    _t_fail "generated/${asset} exists and is non-empty" "non-empty file" "missing or empty"
  fi
done

# ---------------------------------------------------------------------------
_t_hdr "Portability: no absolute build-machine paths in index.sh"

# Regression: index.sh used to embed the build machine's absolute paths
# (e.g. /home/<user>/AstraBash/modules/git), which are meaningless on any
# other clone. Module inventory lines must use repo-relative paths.
_abs_count=0
while IFS= read -r line; do
  # only inventory lines, not the shebang or comments like "# AstraBash ..."
  [[ "${line}" == "# - "* ]] || continue
  if [[ "${line}" == *"  /"* ]]; then
    _abs_count=$((_abs_count + 1))
  fi
done <"${AB_ROOT_DIR}/generated/index.sh"
_t_eq "index.sh: inventory lines with absolute paths" "0" "${_abs_count}"

_rel_lines="$(rg -c '^# - ' "${AB_ROOT_DIR}/generated/index.sh" 2>/dev/null || printf '0')"
[[ "${_rel_lines}" -ge 40 ]] && _t_ok "index.sh: inventories the module set (${_rel_lines} modules)" ||
  _t_fail "index.sh: inventories the module set" ">=40 modules" "${_rel_lines}"

_rel_path_sample="$(rg -m1 '^# - .*modules/' "${AB_ROOT_DIR}/generated/index.sh" 2>/dev/null || printf '')"
[[ "${_rel_path_sample}" == *"modules/"* ]] && _t_ok "index.sh: module dirs are repo-relative (modules/…)" ||
  _t_fail "index.sh: module dirs are repo-relative" "contains modules/…" "${_rel_path_sample:-(none)}"

# ---------------------------------------------------------------------------
_t_hdr "autoload.map well-formedness"

_map_entries="$(grep -c '|' "${AB_ROOT_DIR}/generated/autoload.map" 2>/dev/null || printf '0')"
[[ "${_map_entries}" -ge 300 ]] && _t_ok "autoload.map: function entries present (${_map_entries})" ||
  _t_fail "autoload.map: function entries present" ">=300" "${_map_entries}"

_bad_map="$(awk 'NR>4 && NF>0 && $0 !~ /^#/ && $0 !~ /\|/ {c++} END{print c+0}' "${AB_ROOT_DIR}/generated/autoload.map")"
_t_eq "autoload.map: every entry has FUNCTION|MODULE format" "0" "${_bad_map}"

# Spot-check: core functions map to their modules
for fn_mod in "ab::str::join|str" "ab::log::info|log"; do
  fn="${fn_mod%%|*}"
  mod="${fn_mod##*|}"
  if grep -q "^${fn}|${mod}$" "${AB_ROOT_DIR}/generated/autoload.map"; then
    _t_ok "autoload.map: ${fn} → ${mod}"
  else
    _t_fail "autoload.map: ${fn} → ${mod}" "entry present" "missing"
  fi
done

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
