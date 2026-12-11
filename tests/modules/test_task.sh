#!/usr/bin/env bash
# =============================================================================
# Test Suite: task module
# =============================================================================
#
# IMPORTANT: Do NOT call ab::task::run_async via command substitution:
#   BAD:  TID="$(ab::task::run_async sleep 5)"
#   GOOD: ab::task::run_async sleep 5; TID="${_AB_TASK_LAST_ID}"
#
# Reason: bash's $() waits for ALL background jobs inside the subshell before
# returning, which defeats the purpose of async execution.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import task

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
_t_hdr "Synchronous run"

RESULT="$(ab::task::run printf '%s' hello)"
_t_eq "sync run: captures output" "hello" "${RESULT}"

RC=0
ab::task::run true || RC=$?
_t_eq "sync run: true returns 0" "0" "${RC}"

RC=0
ab::task::run false 2>/dev/null || RC=$?
[[ "${RC}" -ne 0 ]] && _t_ok "sync run: false returns non-0" || _t_fail "sync run: false returns non-0"

# ---------------------------------------------------------------------------
_t_hdr "Configuration"

ab::task::set_max_jobs 8
_t_eq "set_max_jobs" "8" "$(ab::task::get_max_jobs)"
ab::task::set_max_jobs 4

# ---------------------------------------------------------------------------
_t_hdr "Async run"

# Use direct call + _AB_TASK_LAST_ID — never use TID=$(run_async ...) because
# bash $() waits for background jobs before returning.
ab::task::run_async sleep 2
TID="${_AB_TASK_LAST_ID}"
[[ -n "${TID}" ]] && _t_ok "run_async returns task ID: ${TID}" || _t_fail "run_async returns task ID"
_t_true "is_running: task is running" ab::task::is_running "${TID}"
ab::task::wait "${TID}"
_t_true "is_done after wait" ab::task::is_done "${TID}"
EC="$(ab::task::exit_code "${TID}")"
_t_eq "exit_code: 0 for sleep" "0" "${EC}"

# ---------------------------------------------------------------------------
_t_hdr "Task output capture"

ab::task::run_async printf '%s' "captured_output"
TID2="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID2}"
OUTPUT="$(ab::task::output "${TID2}")"
_t_eq "output captured" "captured_output" "${OUTPUT}"

RESULT2="$(ab::task::result "${TID2}")"
_t_eq "result == output" "captured_output" "${RESULT2}"

# ---------------------------------------------------------------------------
_t_hdr "Failed task"

ab::task::run_async false
TID3="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID3}" 2>/dev/null || true
_t_true "is_failed: false task" ab::task::is_failed "${TID3}"
EC3="$(ab::task::exit_code "${TID3}")"
[[ "${EC3}" -ne 0 ]] && _t_ok "exit_code non-0 for failed task: ${EC3}" || _t_fail "exit_code non-0"

# ---------------------------------------------------------------------------
_t_hdr "Parallel run"

CMDS=("printf '%s' a" "printf '%s' b" "printf '%s' c")
ab::task::run_parallel --jobs 3 "${CMDS[@]}" 2>/dev/null
_t_ok "parallel run completed without error"

# ---------------------------------------------------------------------------
_t_hdr "Callbacks"

_CALLBACK_FIRED=0
_test_done_cb() { _CALLBACK_FIRED=1; }
ab::task::run_async --done _test_done_cb printf '%s' x
TID4="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID4}"
_t_eq "on_complete callback fired" "1" "${_CALLBACK_FIRED}"

_FAIL_CB_FIRED=0
_test_fail_cb() { _FAIL_CB_FIRED=1; }
ab::task::run_async --fail _test_fail_cb false
TID5="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID5}" 2>/dev/null || true
_t_eq "on_fail callback fired" "1" "${_FAIL_CB_FIRED}"

# ---------------------------------------------------------------------------
_t_hdr "Map / filter / reduce"

_double() { printf '%d' $(($1 * 2)); }
RESULT="$(_double 5)"
_t_eq "map helper works: double(5)" "10" "${RESULT}"

_is_even() { (($1 % 2 == 0)); }
EVENS="$(ab::task::filter _is_even 1 2 3 4 5 6)"
[[ "${EVENS}" == *"2"* && "${EVENS}" == *"4"* && "${EVENS}" == *"6"* ]] &&
  _t_ok "filter: keeps evens" || _t_fail "filter: keeps evens"
[[ "${EVENS}" != *"1"* && "${EVENS}" != *"3"* ]] &&
  _t_ok "filter: removes odds" || _t_fail "filter: removes odds"

_add() { printf '%d' $(($1 + $2)); }
SUM="$(ab::task::reduce _add 0 1 2 3 4 5)"
_t_eq "reduce: sum 0..5" "15" "${SUM}"

# ---------------------------------------------------------------------------
_t_hdr "Unique task IDs (regression: subshell counter)"

# The documented pattern TID="$(ab::task::run_async ...)" runs inside a
# command-substitution subshell. The counter used to be in-memory only, so
# EVERY task minted the same id "task_1" and their status/rc/output files
# collided. Regression: ids captured via $() must be unique and concurrent
# tasks must keep separate status files.
A="$(ab::task::run_async sleep 0.15)"
B="$(ab::task::run_async sleep 0.15)"
C="$(ab::task::run_async sleep 0.15)"
[[ -n "${A}" && -n "${B}" && -n "${C}" && "${A}" != "${B}" && "${B}" != "${C}" && "${A}" != "${C}" ]] &&
  _t_ok "ids unique across \$() calls: ${A} ${B} ${C}" ||
  _t_fail "ids unique across \$() calls" "${A} ${B} ${C} distinct" "${A} ${B} ${C}"

ab::task::wait_all
_t_true "wait_all: all three finished" ab::task::is_done "${A}"
_t_true "wait_all: B done" ab::task::is_done "${B}"
_t_true "wait_all: C done" ab::task::is_done "${C}"

# ---------------------------------------------------------------------------
_t_hdr "Cleanup"

ab::task::cleanup
_t_ok "cleanup ran without error"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
