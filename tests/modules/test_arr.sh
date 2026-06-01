#!/usr/bin/env bash
# =============================================================================
# Test Suite: arr module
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
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import arr

printf '\n\033[1;33m── Contains / Index ──\033[0m\n'
TEST_ARR=("apple" "banana" "cherry")
_t_true "contains: found" ab::arr::contains TEST_ARR "banana"
_t_false "contains: not found" ab::arr::contains TEST_ARR "mango"
_t_eq "index_of: found" "1" "$(ab::arr::index_of TEST_ARR "banana")"
_t_eq "index_of: not found" "-1" "$(ab::arr::index_of TEST_ARR "mango")"
_t_eq "count" "3" "$(ab::arr::count TEST_ARR)"
_t_eq "first" "apple" "$(ab::arr::first TEST_ARR)"
_t_eq "last" "cherry" "$(ab::arr::last TEST_ARR)"

printf '\n\033[1;33m── Mutation ──\033[0m\n'
PUSH_ARR=("a" "b")
ab::arr::push PUSH_ARR "c"
_t_eq "push" "3" "$(ab::arr::count PUSH_ARR)"
_t_eq "push: last element" "c" "$(ab::arr::last PUSH_ARR)"

ab::arr::pop PUSH_ARR
_t_eq "pop" "2" "$(ab::arr::count PUSH_ARR)"

REV_ARR=("a" "b" "c")
ab::arr::reverse REV_ARR
_t_eq "reverse: first" "c" "$(ab::arr::first REV_ARR)"

UNIQ_ARR=("a" "b" "a" "c" "b")
ab::arr::unique UNIQ_ARR
_t_eq "unique: count" "3" "$(ab::arr::count UNIQ_ARR)"

printf '\n\033[1;33m── Sorting ──\033[0m\n'
SORT_ARR=("banana" "apple" "cherry")
ab::arr::sort SORT_ARR
_t_eq "sort: first" "apple" "$(ab::arr::first SORT_ARR)"

NUM_ARR=("30" "10" "20")
ab::arr::sort_by NUM_ARR "num"
_t_eq "sort_by num: first" "10" "$(ab::arr::first NUM_ARR)"

printf '\n\033[1;33m── Join ──\033[0m\n'
JOIN_ARR=("a" "b" "c")
_t_eq "join comma" "a,b,c" "$(ab::arr::join JOIN_ARR ",")"
_t_eq "join space" "a b c" "$(ab::arr::join JOIN_ARR " ")"

printf '\n\033[1;33m── Set Operations ──\033[0m\n'
A_ARR=("a" "b" "c")
B_ARR=("b" "c" "d")
ab::arr::intersect A_ARR B_ARR INTER_ARR
_t_eq "intersect: count" "2" "$(ab::arr::count INTER_ARR)"
_t_true "intersect: has b" ab::arr::contains INTER_ARR "b"
_t_true "intersect: has c" ab::arr::contains INTER_ARR "c"

ab::arr::diff A_ARR B_ARR DIFF_ARR
_t_eq "diff: count" "1" "$(ab::arr::count DIFF_ARR)"
_t_eq "diff: element" "a" "$(ab::arr::first DIFF_ARR)"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
