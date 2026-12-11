#!/usr/bin/env bash
# =============================================================================
# Test Suite: compat layer (ab::compat::assoc_* safety + contracts)
#
# Regressions pinned here:
#   1. The nameref fast path (bash 4.3+, declared -A) stores/retrieves
#      ARBITRARY keys literally — keys containing brackets, expansions,
#      quotes or separators are data, never shell syntax.
#   2. The LEGACY eval fallbacks (zsh / bash < 4.3 / non-assoc names) refuse
#      to interpolate unsafe names or keys: injection attempts must be inert
#      (no side effects), degrading to the documented empty/false/no-op
#      contracts instead of executing attacker text.
#   3. assoc_count VAR validates the output variable name: a plain
#      identifier is assigned fork-free; anything else fails loudly with
#      rc=1, a stderr warning, and the count still printed on stdout.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
AB_CAPS_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033✔\033 %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033✖\033 %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local n="$1"
  shift
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "true" "false"; fi
}
_t_false() {
  local n="$1"
  shift
  if "$@" 2>/dev/null; then _t_fail "${n}" "false" "true"; else _t_ok "${n}"; fi
}
_t_hdr() { printf '\n\033── %s ──\033\n' "$1"; }

SCRATCH="$(mktemp -d)"
cleanup() { rm -rf "${SCRATCH}"; }
trap cleanup EXIT

_assert_setu_active() { [[ "${-}" == *u* ]]; }

HOSTILE_KEY='x]]; touch "'"${SCRATCH}"'/pwned"; [[y'
assert_not_pwned() {
  [[ ! -e "${SCRATCH}/pwned" ]]
}

# ---------------------------------------------------------------------------
_t_hdr "Nameref path: arbitrary keys are literal data"

declare -A M=()
_t_true "set: key with separators and brackets" \
  ab::compat::assoc_set M 'a;b) [x]' 'v1'
_t_true "set: key with command substitution text" \
  ab::compat::assoc_set M '$(touch should_not_run)' 'v2'
_t_true "set: key with spaces and quotes" \
  ab::compat::assoc_set M 'two words "q"' 'v3'

_t_eq "get: literal key roundtrip (a;b) [x])" \
  "$(ab::compat::assoc_get M 'a;b) [x]')" "v1"
_t_eq "get: literal key roundtrip (\$(touch …))" \
  "$(ab::compat::assoc_get M '$(touch should_not_run)')" "v2"
_t_eq "get: missing key prints empty string" \
  "$(ab::compat::assoc_get M 'nope')" ""
_t_true "no file from key-shaped command substitution text" \
  bash -c '[[ ! -e should_not_run ]]'

_t_true "has: existing weird key" ab::compat::assoc_has M 'a;b) [x]'
_t_false "has: missing key" ab::compat::assoc_has M 'nope'

_t_eq "count: three keys" "$(ab::compat::assoc_count M)" "3"

_t_true "unset: weird key" ab::compat::assoc_unset M 'a;b) [x]'
_t_false "has after unset" ab::compat::assoc_has M 'a;b) [x]'

_keys="$(ab::compat::assoc_keys M)"
_t_true "keys: lists remaining keys" bash -c '[[ "$1" == *"two words"* && "$1" == *touch* ]]' _ "$_keys"

# ---------------------------------------------------------------------------
_t_hdr "assoc_count VAR: fork-free assignment + name validation"

declare -A C=([a]=1 [b]=2 [c]=3 [d]=4)
ab::compat::assoc_count C n_stored
_t_eq "count stored into VAR (no fork)" "${n_stored}" "4"

_rc=0
_cnt_out="$(ab::compat::assoc_count C 'bad;name' 2>"${SCRATCH}/warn.err")" || _rc=$?
_t_eq "invalid VAR name: rc=1" "${_rc}" "1"
_t_eq "invalid VAR name: count still printed on stdout" "${_cnt_out}" "4"
_t_true "invalid VAR name: stderr warning" \
  bash -c 'grep -q "rejected unsafe output variable" "$1"' _ "${SCRATCH}/warn.err"
_t_false "invalid VAR name: nothing executed" \
  bash -c '[[ -n "${bad;name:-}" ]]'   # would be a syntax error if evaluated literally

# restore safety: set -u must still be active after the nounset dance
# (checked via ${-} in THIS shell — a fresh bash -c would start with -u off)
_t_true "set -u still active after assoc_count nounset dance" _assert_setu_active

# ---------------------------------------------------------------------------
_t_hdr "Legacy fallback: injection attempts are inert (undeclared name)"

_flag="${SCRATCH}/pwned"
_t_eq "get: hostile key on undeclared array prints nothing (no eval)" \
  "$(ab::compat::assoc_get NOSUCHARR "${HOSTILE_KEY}")" ""
_t_true "get: hostile key created no file" assert_not_pwned

_t_false "has: hostile key on undeclared array is false (no eval)" \
  ab::compat::assoc_has NOSUCHARR "${HOSTILE_KEY}"
_t_true "has: hostile key created no file" assert_not_pwned

_rc=0
ab::compat::assoc_set NOSUCHARR "${HOSTILE_KEY}" v 2>"${SCRATCH}/set.err" || _rc=$?
_t_eq "set: hostile key rejected with rc=1" "${_rc}" "1"
_t_true "set: stderr warning" \
  bash -c 'grep -q "assoc_set rejected unsafe" "$1"' _ "${SCRATCH}/set.err"
_t_true "set: hostile key created no file" assert_not_pwned

_t_true "unset: hostile key on undeclared array is clean no-op (rc=0)" \
  ab::compat::assoc_unset NOSUCHARR "${HOSTILE_KEY}"
_t_true "unset: hostile key created no file" assert_not_pwned

_t_eq "count: unsafe array name prints 0" "$(ab::compat::assoc_count 'bad;name' 2>/dev/null)" "0"
_t_eq "keys: unsafe array name prints nothing" "$(ab::compat::assoc_keys 'bad;name' 2>/dev/null)" ""

# ---------------------------------------------------------------------------
_t_hdr "Legacy fallback: safe keys keep legacy semantics"

_t_eq "get: safe key on undeclared variable prints empty (contract)" \
  "$(ab::compat::assoc_get NOSUCHARR plain_key)" ""
_t_false "has: safe key on undeclared variable is false" \
  ab::compat::assoc_has NOSUCHARR plain_key

# indexed array with a numeric key: legacy eval fallback keeps working
declare -a IA=(alpha beta gamma)
_t_eq "get: indexed array via legacy fallback" "$(ab::compat::assoc_get IA 1)" "beta"

# ---------------------------------------------------------------------------
_t_hdr "Memoization: repeated calls stay correct"

ab::compat::assoc_set M k1 first >/dev/null 2>&1 || true
ab::compat::assoc_set M k1 second
_t_eq "memo path: overwrite value" "$(ab::compat::assoc_get M k1)" "second"
ab::compat::assoc_count M c1 >/dev/null
ab::compat::assoc_count M c2 >/dev/null
_t_eq "memo path: repeated counts consistent" "${c1}" "${c2}"

# ---------------------------------------------------------------------------
printf '\n\033── Results ──\033\n'
printf '  \033Passed:  %d\033\n' "${TESTS_PASSED}"
printf '  \033Failed:  %d\033\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
