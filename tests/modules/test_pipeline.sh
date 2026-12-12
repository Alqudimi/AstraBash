#!/usr/bin/env bash
# =============================================================================
# Test Suite: pipeline module
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}" "false" "true"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import pipeline

_double() { printf '%d' "$(($1 * 2))"; }
_is_even() { (($1 % 2 == 0)); }
_sum() { printf '%d' "$(($1 + $2))"; }

printf '\n\033[1;33m── map ──\033[0m\n'
ab::pipeline::new pl_map 1 2 3 4 5
ab::pipeline::map pl_map _double
declare -a OUT=()
ab::pipeline::to_array pl_map OUT
_t_eq "map double: size=5" "5" "${#OUT[@]}"
_t_eq "map double: [0]=2" "2" "${OUT[0]}"
_t_eq "map double: [4]=10" "10" "${OUT[4]}"
ab::pipeline::destroy pl_map

printf '\n\033[1;33m── filter ──\033[0m\n'
ab::pipeline::new pl_filt 1 2 3 4 5 6
ab::pipeline::filter pl_filt _is_even
declare -a F_OUT=()
ab::pipeline::to_array pl_filt F_OUT
_t_eq "filter evens: size=3" "3" "${#F_OUT[@]}"
_t_eq "filter evens: [0]=2" "2" "${F_OUT[0]}"
_t_eq "filter evens: [2]=6" "6" "${F_OUT[2]}"
ab::pipeline::destroy pl_filt

printf '\n\033[1;33m── reduce ──\033[0m\n'
ab::pipeline::new pl_red 1 2 3 4 5
result="$(ab::pipeline::reduce pl_red _sum 0)"
_t_eq "reduce sum=15" "15" "${result}"
ab::pipeline::destroy pl_red

printf '\n\033[1;33m── take / skip ──\033[0m\n'
ab::pipeline::new pl_take a b c d e
ab::pipeline::take pl_take 3
declare -a T_OUT=()
ab::pipeline::to_array pl_take T_OUT
_t_eq "take 3: size=3" "3" "${#T_OUT[@]}"
_t_eq "take 3: [2]=c" "c" "${T_OUT[2]}"
ab::pipeline::destroy pl_take

ab::pipeline::new pl_skip a b c d e
ab::pipeline::skip pl_skip 2
declare -a SK_OUT=()
ab::pipeline::to_array pl_skip SK_OUT
_t_eq "skip 2: size=3" "3" "${#SK_OUT[@]}"
_t_eq "skip 2: [0]=c" "c" "${SK_OUT[0]}"
ab::pipeline::destroy pl_skip

printf '\n\033[1;33m── sort / unique ──\033[0m\n'
ab::pipeline::new pl_su c a b a c
ab::pipeline::sort pl_su
ab::pipeline::unique pl_su
declare -a SU_OUT=()
ab::pipeline::to_array pl_su SU_OUT
_t_eq "sort+unique: size=3" "3" "${#SU_OUT[@]}"
_t_eq "sort+unique: [0]=a" "a" "${SU_OUT[0]}"
ab::pipeline::destroy pl_su

printf '\n\033[1;33m── run (stdout) ──\033[0m\n'
ab::pipeline::new pl_run foo bar baz
lines="$(ab::pipeline::run pl_run | wc -l | tr -d ' ')"
_t_eq "run: 3 lines" "3" "${lines}"
ab::pipeline::destroy pl_run

printf '\n\033[1;33m── Security: to_array rejects non-identifier names (v2.3.6) ──\033[0m\n'
# Regression: ARRAY_NAME was interpolated into eval "${arr_name}=()" and
# handed to `read -ra` — a hostile name that parsed as shell code EXECUTED
# arbitrary commands (injection confirmed during the 2026-12-13 audit).
# Fix: plain-identifier gate, warn + rc=1 on rejection.
ab::pipeline::new pl_sec a b c
PLP_CANARY="/tmp/ab_pipeline_sec_canary.$$"
rm -f "${PLP_CANARY}"
ab::pipeline::to_array pl_sec PL_SEC_ARR
_t_false "to_array: hostile name rejected" \
  ab::pipeline::to_array pl_sec "y]; touch ${PLP_CANARY}; true"
_t_false "to_array: injection did not execute" "[[ -f ${PLP_CANARY} ]]"
_t_false "to_array: name with space rejected" ab::pipeline::to_array pl_sec "bad name"
_t_eq "to_array: valid name still works (len)" "3" "${#PL_SEC_ARR[@]}"
_t_eq "to_array: valid name still works ([0])" "a" "${PL_SEC_ARR[0]}"
ab::pipeline::destroy pl_sec
rm -f "${PLP_CANARY}"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
