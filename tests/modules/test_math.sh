#!/usr/bin/env bash
# =============================================================================
# Test Suite: math module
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
_t_true() {
  local name="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import math

printf '\n\033[1;33m── Integer Arithmetic ──\033[0m\n'
_t_eq "add 2+2" "4" "$(ab::math::add 2 2)"
_t_eq "sub 10-3" "7" "$(ab::math::sub 10 3)"
_t_eq "mul 3*4" "12" "$(ab::math::mul 3 4)"
_t_eq "div 10/2" "5" "$(ab::math::div 10 2)"
_t_eq "mod 10%3" "1" "$(ab::math::mod 10 3)"
_t_eq "pow 2^8" "256" "$(ab::math::pow 2 8)"
_t_eq "abs -5" "5" "$(ab::math::abs -5)"
_t_eq "abs 5" "5" "$(ab::math::abs 5)"
_t_eq "min 3 7" "3" "$(ab::math::min 3 7)"
_t_eq "max 3 7" "7" "$(ab::math::max 3 7)"
_t_eq "clamp in" "5" "$(ab::math::clamp 5 1 10)"
_t_eq "clamp low" "1" "$(ab::math::clamp -5 1 10)"
_t_eq "clamp high" "10" "$(ab::math::clamp 15 1 10)"

printf '\n\033[1;33m── Rounding ──\033[0m\n'
_t_eq "floor 3.7" "3" "$(ab::math::floor 3.7)"
_t_eq "ceil 3.2" "4" "$(ab::math::ceil 3.2)"
_t_eq "ceil 3.0" "3" "$(ab::math::ceil 3.0)"

printf '\n\033[1;33m── Validation ──\033[0m\n'
_t_true "is_int: 42" ab::math::is_int "42"
_t_true "is_int: -7" ab::math::is_int "-7"
_t_true "is_float: 3.14" ab::math::is_float "3.14"

printf '\n\033[1;33m── Statistics ──\033[0m\n'
_t_eq "sum 1 2 3 4" "10" "$(ab::math::sum 1 2 3 4)"
_t_eq "gcd 12 8" "4" "$(ab::math::gcd 12 8)"
_t_eq "lcm 4 6" "12" "$(ab::math::lcm 4 6)"

printf '\n\033[1;33m── Base Conversion ──\033[0m\n'
_t_eq "to_hex 255" "ff" "$(ab::math::to_hex 255)"
_t_eq "from_hex ff" "255" "$(ab::math::from_hex ff)"
_t_eq "to_binary 8" "1000" "$(ab::math::to_binary 8)"
_t_eq "from_binary 1000" "8" "$(ab::math::from_binary 1000)"

printf '\n\033[1;33m── Human Bytes ──\033[0m\n'
_t_eq "to_human 1024" "1.0KB" "$(ab::math::to_human_bytes 1024)"
_t_eq "from_human 1KB" "1024" "$(ab::math::from_human_bytes 1KB)"

printf '\n\033── Median (regression: read -ra consumed only the first line) ──\033\n'
# v2.3.7: median used IFS=newline read -ra which reads ONE line only — every
# multi-value median was wrong. mapfile now collects all values.
_t_eq "median of 5 (odd count)" "1048576" "$(ab::math::median 999 1536 1048576 2500000 52428800)"
_t_eq "median of 2 (even count)" "15" "$(ab::math::median 10 20)"
_t_eq "median of 4 (even, fractional)" "2.5" "$(ab::math::median 1 2 3 100)"
_t_eq "median of 1" "42" "$(ab::math::median 42)"
_t_eq "median unsorted input" "3" "$(ab::math::median 5 1 3)"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
