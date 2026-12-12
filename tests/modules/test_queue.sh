#!/usr/bin/env bash
# =============================================================================
# Test Suite: queue module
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
  local n="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${n}" || _t_fail "${n}" "true" "false"
}
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}" "false" "true"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import queue

printf '\n\033[1;33m── FIFO Queue ──\033[0m\n'

ab::queue::new tq_fifo fifo
_t_true "new fifo: is_empty" ab::queue::is_empty tq_fifo
_t_eq "new fifo: size=0" "0" "$(ab::queue::size tq_fifo)"

ab::queue::push tq_fifo "first" "second" "third"
_t_eq "push 3: size=3" "3" "$(ab::queue::size tq_fifo)"
_t_false "push 3: not empty" ab::queue::is_empty tq_fifo

ab::queue::peek tq_fifo peeked
# shellcheck disable=SC2154
_t_eq "peek: first" "first" "${peeked}"

ab::queue::pop tq_fifo item1
# shellcheck disable=SC2154
_t_eq "pop: FIFO=first" "first" "${item1}"

ab::queue::pop tq_fifo item2
# shellcheck disable=SC2154
_t_eq "pop again: second" "second" "${item2}"
_t_eq "size after 2 pops: 1" "1" "$(ab::queue::size tq_fifo)"

printf '\n\033[1;33m── LIFO Stack ──\033[0m\n'

ab::queue::new_stack tq_stack
ab::queue::push tq_stack "a" "b" "c"

ab::queue::peek tq_stack s_peeked
# shellcheck disable=SC2154
_t_eq "stack peek: c" "c" "${s_peeked}"

ab::queue::pop tq_stack s_pop1
# shellcheck disable=SC2154
_t_eq "stack pop: c" "c" "${s_pop1}"

ab::queue::pop tq_stack s_pop2
# shellcheck disable=SC2154
_t_eq "stack pop: b" "b" "${s_pop2}"

printf '\n\033[1;33m── Priority Queue ──\033[0m\n'

ab::queue::new tq_prio
ab::queue::push_priority tq_prio 5 "low"
ab::queue::push_priority tq_prio 1 "critical"
ab::queue::push_priority tq_prio 3 "medium"

ab::queue::pop_priority tq_prio p1
# shellcheck disable=SC2154
_t_eq "priority pop 1st: critical" "critical" "${p1}"

ab::queue::pop_priority tq_prio p2
# shellcheck disable=SC2154
_t_eq "priority pop 2nd: medium" "medium" "${p2}"

ab::queue::pop_priority tq_prio p3
# shellcheck disable=SC2154
_t_eq "priority pop 3rd: low" "low" "${p3}"

printf '\n\033[1;33m── flush / to_array ──\033[0m\n'

ab::queue::new tq_arr
ab::queue::push tq_arr "x" "y" "z"

declare -a ARR=()
ab::queue::to_array tq_arr ARR
_t_eq "to_array: length 3" "3" "${#ARR[@]}"
_t_eq "to_array: [0]=x" "x" "${ARR[0]}"
_t_eq "to_array: [2]=z" "z" "${ARR[2]}"

ab::queue::flush tq_arr >/dev/null
_t_true "flush: is_empty" ab::queue::is_empty tq_arr

ab::queue::destroy tq_fifo
ab::queue::destroy tq_stack
ab::queue::destroy tq_prio
ab::queue::destroy tq_arr
_t_ok "destroy: all ok"

printf '\n\033[1;33m── Security: to_array rejects non-identifier names (v2.3.6) ──\033[0m\n'
# Regression: ARRAY_NAME was interpolated into eval "${arr_name}=()" and
# handed to `read -ra` — a hostile name that parsed as shell code EXECUTED
# arbitrary commands (injection confirmed during the 2026-12-13 audit).
# Fix: plain-identifier gate, warn + rc=1 on rejection.
ab::queue::new tq_sec fifo
ABQ_CANARY="/tmp/ab_queue_sec_canary.$$"
rm -f "${ABQ_CANARY}"
_t_false "to_array: hostile name rejected on empty queue" \
  ab::queue::to_array tq_sec "x]; touch ${ABQ_CANARY}; true"
_t_false "to_array: injection did not execute" "[[ -f ${ABQ_CANARY} ]]"
_t_false "to_array: name with space rejected" ab::queue::to_array tq_sec "bad name"
_t_false "to_array: empty name rejected" ab::queue::to_array tq_sec ""
ab::queue::push tq_sec "a" "b"
_t_false "to_array: hostile name rejected on items path" \
  ab::queue::to_array tq_sec "pwned=\$(touch ${ABQ_CANARY}); fine"
_t_false "to_array: injection did not execute on items path" "[[ -f ${ABQ_CANARY} ]]"
# valid identifiers still work after the gate
declare -a TQ_SEC_ARR=()
ab::queue::to_array tq_sec TQ_SEC_ARR
_t_eq "to_array: valid name still works (len)" "2" "${#TQ_SEC_ARR[@]}"
ab::queue::destroy tq_sec
rm -f "${ABQ_CANARY}"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
