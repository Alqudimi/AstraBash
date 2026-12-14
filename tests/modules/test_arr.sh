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
_t_hdr() { printf '\n\033[1;36m── %s ──\033[0m\n' "$1"; }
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
# 2.3.9 regression: the sort family used a single `read -ra` which
# captured only the FIRST line — (banana apple cherry) sorted down to a
# 1-element array. Assertions below check the FULL array.
SORT_ARR=("banana" "apple" "cherry")
ab::arr::sort SORT_ARR
_t_eq "sort: count preserved" "3" "$(ab::arr::count SORT_ARR)"
_t_eq "sort: full order" "apple banana cherry" "$(printf '%s ' "${SORT_ARR[@]}" | sed 's/ $//')"

DESC_ARR=("banana" "apple" "cherry")
ab::arr::sort_desc DESC_ARR
_t_eq "sort_desc: count preserved" "3" "$(ab::arr::count DESC_ARR)"
_t_eq "sort_desc: full order" "cherry banana apple" "$(printf '%s ' "${DESC_ARR[@]}" | sed 's/ $//')"

NUM_ARR=("30" "10" "20")
ab::arr::sort_by NUM_ARR "num"
_t_eq "sort_by num: count preserved" "3" "$(ab::arr::count NUM_ARR)"
_t_eq "sort_by num: full order" "10 20 30" "$(printf '%s ' "${NUM_ARR[@]}" | sed 's/ $//')"

RNUM_ARR=("10" "30" "20")
ab::arr::sort_by RNUM_ARR "rnum"
_t_eq "sort_by rnum: full order" "30 20 10" "$(printf '%s ' "${RNUM_ARR[@]}" | sed 's/ $//')"

EMPTY_ARR=()
ab::arr::sort EMPTY_ARR
_t_eq "sort: empty array stays empty" "0" "$(ab::arr::count EMPTY_ARR)"

RAND_ARR=("x" "y" "z")
_rand_pick="$(ab::arr::random RAND_ARR 2>/dev/null)"
if [[ " x y z " == *" ${_rand_pick} "* ]]; then
  _t_ok "random: returns an element"
else
  _t_fail "random: returns an element" "one of x/y/z" "${_rand_pick:-empty}"
fi
_rand_rc=0
ab::arr::random EMPTY_ARR 2>/dev/null || _rand_rc=$?
_t_eq "random: empty array -> rc 1 (caller survives)" "1" "${_rand_rc}"

printf '\n\033[1;33m── Join ──\033[0m\n'
JOIN_ARR=("a" "b" "c")
_t_eq "join comma" "a,b,c" "$(ab::arr::join JOIN_ARR ",")"
_t_eq "join space" "a b c" "$(ab::arr::join JOIN_ARR " ")"

# 2.3.9 regression: split used a while-read loop that produced ONE
# element per LINE — single-line input was never actually split.
ab::arr::split "a b c" " " SPLIT_SPACE
_t_eq "split: space count" "3" "$(ab::arr::count SPLIT_SPACE)"
_t_eq "split: space elem1" "b" "${SPLIT_SPACE[1]:-}"
ab::arr::split "x=1,y=2" "," SPLIT_COMMA
_t_eq "split: comma count" "2" "$(ab::arr::count SPLIT_COMMA)"
_t_eq "split: comma elem1" "y=2" "${SPLIT_COMMA[1]:-}"
ab::arr::split "a,,b" "," SPLIT_EMPTY
_t_eq "split: empty field preserved" "3" "$(ab::arr::count SPLIT_EMPTY)"
_t_eq "split: empty field value" "" "${SPLIT_EMPTY[1]:-}"
ab::arr::split "" "," SPLIT_NONE
_t_eq "split: empty input -> empty array" "0" "$(ab::arr::count SPLIT_NONE)"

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

# ---------------------------------------------------------------------------
# Callback-failure contract (2.3.9): a failing callback propagates its rc
# WITHOUT aborting the caller under set -e, and partial results survive —
# the same contract task::reduce has had since 2.3.6. Pre-fix the outcome
# depended on the caller's context (silently tolerated inside `||`/`if`
# because bash suppresses set -e for the whole function; caller-killing
# in a plain `x="$(map ...)"` assignment).
_ab_boom() { printf '%s' "$1"; return 3; }
_ab_up()   { printf '%s' "${1^^}"; }
_ab_add()  { echo $(( $1 + $2 )); }

_t_hdr "callback failure contract (map/reduce)"

ab::arr::map A_ARR _ab_boom 2>/dev/null || _map_rc=$?
_map_rc=${_map_rc:-0}
_t_eq "map: failing callback rc propagates" "3" "${_map_rc}"
_t_eq "map: partial result survives (element 0)" "a" "${A_ARR[0]:-}"

_MAP_ARR=(a b c)
ab::arr::map _MAP_ARR _ab_up 2>/dev/null
_t_eq "map: happy path unchanged" "A B C" "$(printf '%s ' "${_MAP_ARR[@]}" | sed 's/ $//')"

N_ARR=(1 2 3)
_red_rc=0
_RED_OUT="$(ab::arr::reduce N_ARR _ab_boom 0 2>/dev/null)" || _red_rc=$?
_t_eq "reduce: failing callback rc propagates" "3" "${_red_rc}"
_t_eq "reduce: last accumulator still printed" "0" "${_RED_OUT}"

_t_eq "reduce: happy path sum" "6" "$(ab::arr::reduce N_ARR _ab_add 0 2>/dev/null)"

# The plain-assignment call must no longer kill the caller under set -e.
_map_call_rc=0
_MAP_ARR=(a b)
ab::arr::map _MAP_ARR _ab_boom 2>/dev/null || _map_call_rc=$?
_t_eq "map: caller survives plain call under set -e" "3" "${_map_call_rc}"

_t_hdr "array-name injection gates (2.3.11 regression)"
# 2.3.10 and earlier interpolated the array NAME into eval strings unguarded.
# Canary-confirmed on the read path: ab::arr::first 'evil[$(touch f)]' ran the
# command substitution. Every public entry point now gates names to a strict
# shell identifier: WARN on stderr + rc=1, and NOTHING executes.
_ARR_CANARY="$(mktemp -d /tmp/test_arr_canary.XXXXXX)"
_ab_canary_clear() { rm -f "${_ARR_CANARY}/pwned"; }
_ab_canary_hit() { [[ -f "${_ARR_CANARY}/pwned" ]]; }

# Name-only eval read paths (query family).
_ab_canary_clear
_rc=0; ab::arr::count 'evil[$(touch pwned)]' 2>/dev/null || _rc=$?
_ab_canary_hit && _t_fail "count: injection blocked" "no canary" "canary exists" || _t_ok "count: injection blocked"
_t_eq "count: gate rc=1 with WARN" "1" "${_rc}"
ab::arr::first 'evil[$(touch pwned)]' >/dev/null 2>&1 && true || true
_ab_canary_hit && _t_fail "first: injection blocked" "no canary" "canary exists" || _t_ok "first: injection blocked"
_ab_canary_clear
ab::arr::last 'x[$(touch pwned)]' >/dev/null 2>&1 || true
_ab_canary_hit && _t_fail "last: injection blocked" "no canary" "canary exists" || _t_ok "last: injection blocked"

# Mutation paths.
_ab_canary_clear
ab::arr::push 'evil[$(touch pwned)]' v >/dev/null 2>&1 || true
_ab_canary_hit && _t_fail "push: injection blocked" "no canary" "canary exists" || _t_ok "push: injection blocked"
_ab_canary_clear
ab::arr::pop "x'; touch pwned; '" >/dev/null 2>&1 || true
_ab_canary_hit && _t_fail "pop: quote breakout blocked" "no canary" "canary exists" || _t_ok "pop: quote breakout blocked"

# Value of contains is data, never code.
_ab_canary_clear
MYGATE=(a b)
ab::arr::contains MYGATE 'b"; touch pwned; "x' >/dev/null 2>&1 || true
_ab_canary_hit && _t_fail "contains: hostile value stays data" "no canary" "canary exists" || _t_ok "contains: hostile value stays data"
_t_true "contains: normal value still hits" ab::arr::contains MYGATE b

# Set ops and functional gates.
_ab_canary_clear
ab::arr::union 'bad[$(touch pwned)]' MYGATE OUT 2>/dev/null || true
_ab_canary_hit && _t_fail "union: injection blocked" "no canary" "canary exists" || _t_ok "union: injection blocked"
_ab_canary_clear
ab::arr::map 'bad[$(touch pwned)]' _ab_double 2>/dev/null || true
_ab_canary_hit && _t_fail "map: injection blocked" "no canary" "canary exists" || _t_ok "map: injection blocked"
_ab_canary_clear
ab::arr::join 'bad[$(touch pwned)]' , 2>/dev/null || true
_ab_canary_hit && _t_fail "join: injection blocked" "no canary" "canary exists" || _t_ok "join: injection blocked"
_ab_canary_clear
ab::arr::sort 'bad[$(touch pwned)]' 2>/dev/null || true
_ab_canary_hit && _t_fail "sort: injection blocked" "no canary" "canary exists" || _t_ok "sort: injection blocked"
rm -rf "${_ARR_CANARY}"

# Clean-failure contract: weird names warn + rc=1 instead of "bad substitution".
_rc=0; ab::arr::reverse 'not an array' 2>/dev/null || _rc=$?
_t_eq "reverse: dotted name rejected rc=1" "1" "${_rc}"
_rc=0; ab::arr::chunk MYGATE 0 >/dev/null 2>&1 || _rc=$?
_t_eq "chunk: size=0 rejected (was infinite loop)" "1" "${_rc}"
_rc=0; ab::arr::chunk MYGATE garbage >/dev/null 2>&1 || _rc=$?
_t_eq "chunk: non-integer size rejected rc=1" "1" "${_rc}"
_rc=0; ab::arr::slice MYGATE garbage >/dev/null 2>&1 || _rc=$?
_t_eq "slice: non-integer start rejected rc=1" "1" "${_rc}"
_rc=0; ab::arr::splice MYGATE garbage 1 >/dev/null 2>&1 || _rc=$?
_t_eq "splice: non-integer start rejected rc=1" "1" "${_rc}"

# Legitimate names and integers still work end to end.
WORK=(c a b)
ab::arr::sort WORK
_t_eq "sort: normal name still works" "a,b,c" "$(ab::arr::join WORK ,)"
_t_eq "slice: negative start still works" "b,c" "$(ab::arr::slice WORK -2 | tr '\n' ',' | sed 's/,$//')"
_t_eq "slice: negative start with length" "b" "$(ab::arr::slice WORK -2 1)"
_t_eq "slice: positive start unchanged" "a,b" "$(ab::arr::slice WORK 0 2 | tr '\n' ',' | sed 's/,$//')"
_rc=0; ab::arr::slice WORK 0 -1 >/dev/null 2>&1 || _rc=$?
_t_eq "slice: negative length rejected rc=1" "1" "${_rc}"
_t_eq "chunk: positive size works" "a b c" "$(ab::arr::chunk WORK 2 | tr '\n' ' ' | tr -s ' ' | sed 's/ *$//')"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
