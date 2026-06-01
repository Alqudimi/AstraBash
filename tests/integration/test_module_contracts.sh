#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/integration/test_module_contracts.sh
# =============================================================================
# Validates the PUBLIC CONTRACT of every module:
#   - All functions in autoload.map exist after import
#   - Core modules handle empty/invalid input safely
#   - Return codes correct for success/failure
#   - No cross-module state contamination
#   - Idempotent import (import twice = safe)
# =============================================================================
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

# ---------------------------------------------------------------------------
# 1. Every module in autoload.map can be imported without error
# ---------------------------------------------------------------------------
_t_hdr "All modules importable"
declare -a _all_modules=()
while IFS='|' read -r _fn _mod; do
  [[ "${_fn}" == \#* || -z "${_fn}" || -z "${_mod}" ]] && continue
  _all_modules+=("${_mod}")
done <"${AB_ROOT_DIR}/generated/autoload.map"

declare -A _seen_mods=()
for _mod in "${_all_modules[@]}"; do
  [[ -n "${_seen_mods[${_mod}]:-}" ]] && continue
  _seen_mods["${_mod}"]=1
  RC=0
  ab::import "${_mod}" 2>/dev/null || RC=$?
  if [[ "${RC}" -eq 0 ]]; then
    _t_ok "import ${_mod}: ok"
  else
    _t_fail "import ${_mod}: ok" "0" "${RC}"
  fi
done

# ---------------------------------------------------------------------------
# 2. Idempotent import — importing a module twice is safe
# ---------------------------------------------------------------------------
_t_hdr "Idempotent import (double-import safe)"
for _mod in str arr math log fmt store task; do
  RC=0
  (
    set -e
    ab::import "${_mod}"
    ab::import "${_mod}"
  ) || RC=$?
  _t_eq "double-import ${_mod} safe" "0" "${RC}"
done

# ---------------------------------------------------------------------------
# 3. All functions in autoload.map exist after importing their module
# ---------------------------------------------------------------------------
_t_hdr "Autoload map: sampled function exists after import"
declare -A _mod_fn_sample=()
while IFS='|' read -r _fn _mod; do
  [[ "${_fn}" == \#* || -z "${_fn}" || -z "${_mod}" ]] && continue
  [[ -n "${_mod_fn_sample[${_mod}]:-}" ]] && continue
  _mod_fn_sample["${_mod}"]="${_fn}"
done <"${AB_ROOT_DIR}/generated/autoload.map"

for _mod in "${!_mod_fn_sample[@]}"; do
  _fn="${_mod_fn_sample[${_mod}]}"
  ab::import "${_mod}" 2>/dev/null || true
  if ab::compat::function_exists "${_fn}"; then
    _t_ok "fn exists after import: ${_fn}"
  else
    _t_fail "fn exists after import: ${_fn}" "defined" "missing"
  fi
done

# ---------------------------------------------------------------------------
# 4. str module — edge cases (ab::str::len is the correct function name)
# ---------------------------------------------------------------------------
_t_hdr "str module edge cases"
ab::import str

_t_eq "str::trim empty" "" "$(ab::str::trim '')"
_t_eq "str::trim spaces-only" "" "$(ab::str::trim '   ')"
_t_eq "str::trim leading" "abc" "$(ab::str::trim '   abc')"
_t_eq "str::trim trailing" "abc" "$(ab::str::trim 'abc   ')"
_t_eq "str::trim both" "abc" "$(ab::str::trim '  abc  ')"
_t_eq "str::upper empty" "" "$(ab::str::upper '')"
_t_eq "str::lower empty" "" "$(ab::str::lower '')"
_t_eq "str::len empty" "0" "$(ab::str::len '')"
_t_eq "str::len abc" "3" "$(ab::str::len 'abc')"
_t_eq "str::contains hit" "0" "$(
  ab::str::contains 'hello world' 'world'
  echo $?
)"
_t_eq "str::contains miss" "1" "$(
  ab::str::contains 'hello world' 'xyz' 2>/dev/null
  echo $?
)"
_t_eq "str::starts_with hit" "0" "$(
  ab::str::starts_with 'hello' 'he'
  echo $?
)"
_t_eq "str::ends_with hit" "0" "$(
  ab::str::ends_with 'hello' 'lo'
  echo $?
)"
_t_eq "str::replace basic" "hXllo" "$(ab::str::replace 'hello' 'e' 'X')"
_t_eq "str::pad_left width<len" "abc" "$(ab::str::pad_left 'abc' 1)"
_t_eq "str::pad_right width<len" "abc" "$(ab::str::pad_right 'abc' 1)"
_t_eq "str::reverse empty" "" "$(ab::str::reverse '')"
_t_eq "str::reverse abc" "cba" "$(ab::str::reverse 'abc')"
_t_eq "str::repeat 0" "" "$(ab::str::repeat 'x' 0)"
_t_eq "str::repeat 3" "xxx" "$(ab::str::repeat 'x' 3)"

# ---------------------------------------------------------------------------
# 5. arr module — edge cases (ab::arr::count is the correct length function)
# ---------------------------------------------------------------------------
_t_hdr "arr module edge cases"
ab::import arr

declare -a _empty_arr=()
declare -a _a3=("alpha" "beta" "gamma")
_t_eq "arr::count empty" "0" "$(ab::arr::count _empty_arr)"
_t_eq "arr::count 3" "3" "$(ab::arr::count _a3)"
_t_eq "arr::first" "alpha" "$(ab::arr::first _a3)"
_t_eq "arr::last" "gamma" "$(ab::arr::last _a3)"
_t_eq "arr::index_of first" "0" "$(ab::arr::index_of _a3 alpha)"
_t_eq "arr::index_of last" "2" "$(ab::arr::index_of _a3 gamma)"
_t_eq "arr::contains yes" "0" "$(
  ab::arr::contains _a3 beta
  echo $?
)"
_t_eq "arr::contains no" "1" "$(
  ab::arr::contains _a3 delta 2>/dev/null
  echo $?
)"
_t_eq "arr::join comma" "alpha,beta,gamma" "$(ab::arr::join _a3 ,)"
_t_eq "arr::join space" "alpha beta gamma" "$(ab::arr::join _a3 ' ')"
_t_eq "arr::slice [0]" "alpha" "$(ab::arr::slice _a3 0 1)"
# slice outputs one element per line; capture into array via mapfile
mapfile -t _sliced < <(ab::arr::slice _a3 1)
_t_eq "arr::slice [1] first" "beta" "${_sliced[0]}"
_t_eq "arr::slice [1] second" "gamma" "${_sliced[1]}"

# arr::reverse modifies array in-place
declare -a _rev=("x" "y" "z")
ab::arr::reverse _rev
_t_eq "arr::reverse first element" "z" "$(ab::arr::first _rev)"
_t_eq "arr::reverse last element" "x" "$(ab::arr::last _rev)"

# arr::sort
declare -a _unsorted=("banana" "apple" "cherry")
ab::arr::sort _unsorted
_t_eq "arr::sort first" "apple" "$(ab::arr::first _unsorted)"

# ---------------------------------------------------------------------------
# 6. math module — edge cases
# ---------------------------------------------------------------------------
_t_hdr "math module edge cases"
ab::import math

_t_eq "math::add 0 0" "0" "$(ab::math::add 0 0)"
_t_eq "math::add neg" "-3" "$(ab::math::add -5 2)"
_t_eq "math::sub" "5" "$(ab::math::sub 10 5)"
_t_eq "math::mul 0" "0" "$(ab::math::mul 5 0)"
_t_eq "math::mul neg" "-6" "$(ab::math::mul -2 3)"
_t_eq "math::abs neg" "7" "$(ab::math::abs -7)"
_t_eq "math::abs pos" "7" "$(ab::math::abs 7)"
_t_eq "math::abs zero" "0" "$(ab::math::abs 0)"
_t_eq "math::min" "3" "$(ab::math::min 3 7)"
_t_eq "math::max" "7" "$(ab::math::max 3 7)"
_t_eq "math::clamp low" "5" "$(ab::math::clamp 1 5 10)"
_t_eq "math::clamp high" "10" "$(ab::math::clamp 20 5 10)"
_t_eq "math::clamp mid" "7" "$(ab::math::clamp 7 5 10)"

# ---------------------------------------------------------------------------
# 7. log module — exit codes (functions exit 0 regardless of level)
# ---------------------------------------------------------------------------
_t_hdr "log module exit codes"
ab::import log

RC=0
ab::log::info "test" >/dev/null 2>&1 || RC=$?
_t_eq "log::info exits 0" "0" "${RC}"
RC=0
ab::log::warn "test" >/dev/null 2>&1 || RC=$?
_t_eq "log::warn exits 0" "0" "${RC}"
RC=0
ab::log::error "test" >/dev/null 2>&1 || RC=$?
_t_eq "log::error exits 0" "0" "${RC}"

# ---------------------------------------------------------------------------
# 8. store module — set, get, has, delete, TTL
# ---------------------------------------------------------------------------
_t_hdr "store module contract"
ab::import store
ab::store::clear

ab::store::set "c_k1" "hello"
_t_eq "store::get set key" "hello" "$(ab::store::get 'c_k1')"
_t_eq "store::has true" "0" "$(
  ab::store::has 'c_k1'
  echo $?
)"
_t_eq "store::has false" "1" "$(
  ab::store::has '__no_such__' 2>/dev/null
  echo $?
)"
_t_eq "store::get missing" "" "$(ab::store::get '__no_such__' 2>/dev/null)"
_t_eq "store::ttl_get no-TTL" "-1" "$(ab::store::ttl_get 'c_k1')"

ab::store::set "c_ttl" "temp" 30
ttl_val="$(ab::store::ttl_get 'c_ttl')"
_t_true "store::ttl_get with TTL > 0" bash -c "(( ${ttl_val} > 0 ))"

ab::store::delete "c_k1"
_t_eq "store::get deleted key" "" "$(ab::store::get 'c_k1' 2>/dev/null)"
_t_eq "store::has deleted" "1" "$(
  ab::store::has 'c_k1' 2>/dev/null
  echo $?
)"
ab::store::clear

# ---------------------------------------------------------------------------
# 9. semver module — comparison (returns -1 / 0 / positive via printf)
# ---------------------------------------------------------------------------
_t_hdr "semver module contract"
ab::import semver

_t_eq "semver::compare eq" "0" "$(ab::semver::compare '1.2.3' '1.2.3')"
_t_eq "semver::compare lt" "-1" "$(ab::semver::compare '1.2.2' '1.2.3')"
_t_eq "semver::compare gt" "1" "$(ab::semver::compare '1.2.4' '1.2.3')"
ab::semver::valid '1.2.3' && _t_ok "semver::valid 1.2.3" || _t_fail "semver::valid 1.2.3"
! ab::semver::valid 'not.a.version' 2>/dev/null && _t_ok "semver::valid bad" || _t_fail "semver::valid bad"
_t_eq "semver::major" "2" "$(ab::semver::major '2.5.1')"
_t_eq "semver::minor" "5" "$(ab::semver::minor '2.5.1')"
_t_eq "semver::patch" "1" "$(ab::semver::patch '2.5.1')"
ab::semver::eq '1.0.0' '1.0.0' && _t_ok "semver::eq 1.0.0 1.0.0" || _t_fail "semver::eq 1.0.0 1.0.0"
! ab::semver::eq '1.0.0' '2.0.0' 2>/dev/null && _t_ok "semver::eq 1.0.0 2.0.0 false" || _t_fail "semver::eq 1.0.0 2.0.0 false"

# ---------------------------------------------------------------------------
# 10. json module — parse and query (missing key returns "null")
# ---------------------------------------------------------------------------
_t_hdr "json module contract"
ab::import json

doc='{"name":"Alice","age":30,"active":true}'
_t_eq "json::get str" "Alice" "$(ab::json::get "${doc}" name)"
_t_eq "json::get num" "30" "$(ab::json::get "${doc}" age)"
_t_eq "json::get bool" "true" "$(ab::json::get "${doc}" active)"
_t_eq "json::get missing returns null" "null" "$(ab::json::get "${doc}" missing 2>/dev/null)"
ab::json::has "${doc}" name && _t_ok "json::has existing" || _t_fail "json::has existing"
! ab::json::has "${doc}" missing 2>/dev/null && _t_ok "json::has missing" || _t_fail "json::has missing"

# ---------------------------------------------------------------------------
# 11. format module — edge cases
# ---------------------------------------------------------------------------
_t_hdr "format module contract"
ab::import format

_t_eq "format::bytes 0" "0B" "$(ab::format::bytes 0)"
_t_eq "format::bytes 1023" "1023B" "$(ab::format::bytes 1023)"
_t_eq "format::bytes 1024" "1.0KB" "$(ab::format::bytes 1024)"
_t_eq "format::truncate 0" "" "$(ab::format::truncate 'hello' 0)"
_t_eq "format::truncate exact" "hello" "$(ab::format::truncate 'hello' 5)"
_t_eq "format::duration_s 0" "0s" "$(ab::format::duration_s 0)"
_t_eq "format::duration_ms 0" "0ms" "$(ab::format::duration_ms 0)"
_t_eq "format::duration_ms 999" "999ms" "$(ab::format::duration_ms 999)"
_t_eq "format::duration_ms 1000" "1.000s" "$(ab::format::duration_ms 1000)"

# ---------------------------------------------------------------------------
# 12. template module — filters
# ---------------------------------------------------------------------------
_t_hdr "template module filters"
ab::import template

ab::template::set_var "v" "  Hello World!  "
_t_eq "filter::upper" "  HELLO WORLD!  " "$(ab::template::render '{{v|upper}}')"
_t_eq "filter::lower" "  hello world!  " "$(ab::template::render '{{v|lower}}')"
_t_eq "filter::trim" "Hello World!" "$(ab::template::render '{{v|trim}}')"
ab::template::set_var "slug_v" "Hello World!"
_t_eq "filter::slug" "hello-world" "$(ab::template::render '{{slug_v|slug}}')"
_t_eq "filter::length" "16" "$(ab::template::render '{{v|length}}')"
ab::template::clear_vars

_t_eq "escape_html <" "&lt;" "$(ab::template::escape_html '<')"
_t_eq "escape_html >" "&gt;" "$(ab::template::escape_html '>')"
_t_eq "escape_html &" "&amp;" "$(ab::template::escape_html '&')"

# ---------------------------------------------------------------------------
# 13. Module state isolation
# ---------------------------------------------------------------------------
_t_hdr "Module state isolation"
ab::store::set "__isolation_test__" "before"
ab::import fmt
ab::import template
_t_eq "store survives fmt import" "before" "$(ab::store::get '__isolation_test__')"
_t_eq "store survives template import" "before" "$(ab::store::get '__isolation_test__')"
ab::store::delete "__isolation_test__"

# ---------------------------------------------------------------------------
# 14. Load guard prevents double-source side effects
# ---------------------------------------------------------------------------
_t_hdr "Module load guard (double-source safe)"
ab::import str
ft_before="$(type -t ab::str::trim 2>/dev/null || echo '')"
ab::import str
ft_after="$(type -t ab::str::trim 2>/dev/null || echo '')"
_t_eq "guard: function type preserved after 2nd import" "${ft_before}" "${ft_after}"

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Contract Test Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
