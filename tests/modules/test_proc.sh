#!/usr/bin/env bash
# =============================================================================
# Test Suite: proc module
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
  if "$@"; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@"; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_is_nonempty() { test -n "$1"; }
_is_pos_int() { [[ "$1" =~ ^[0-9]+$ ]] && test "$1" -ge 1; }
_ne_zero() { test "$1" -ne 0; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import proc

# ---------------------------------------------------------------------------
_t_hdr "run / capture / exit_code"

OUT="$(ab::proc::run echo "hello proc" 2>/dev/null)"
_t_eq "run: captures stdout" "hello proc" "${OUT}"

CAPTURED="$(ab::proc::capture echo "captured output" 2>/dev/null)"
_t_eq "capture: captures stdout" "captured output" "${CAPTURED}"

ab::proc::run true 2>/dev/null
EC="$(ab::proc::exit_code 2>/dev/null)"
_t_eq "exit_code: true returns 0" "0" "${EC}"

ab::proc::run false 2>/dev/null || true
EC2="$(ab::proc::exit_code 2>/dev/null)"
_t_true "exit_code: false returns non-0" _ne_zero "${EC2}"

# ---------------------------------------------------------------------------
_t_hdr "is_running / pid_of"

bash -c 'sleep 5' &
_BG_PID=$!
sleep 0.1 2>/dev/null || true

_t_true "is_running: running PID" ab::proc::is_running "${_BG_PID}"
kill "${_BG_PID}" 2>/dev/null || true
wait "${_BG_PID}" 2>/dev/null || true
sleep 0.1 2>/dev/null || true
_t_false "is_running: killed PID" ab::proc::is_running "${_BG_PID}"

BASH_PID="$(ab::proc::pid_of "bash" 2>/dev/null | head -1)"
_t_true "pid_of bash: returns PID" _is_nonempty "${BASH_PID}"

# ---------------------------------------------------------------------------
_t_hdr "run_with_timeout"

OUT_TO="$(ab::proc::run_with_timeout 5 echo "timeout ok" 2>/dev/null)"
_t_eq "run_with_timeout: short cmd succeeds" "timeout ok" "${OUT_TO}"

ab::proc::run_with_timeout 1 sleep 10 2>/dev/null || true
EC_TO="$(ab::proc::exit_code 2>/dev/null)"
_t_true "run_with_timeout: slow cmd times out (non-0)" _ne_zero "${EC_TO}"

# ---------------------------------------------------------------------------
_t_hdr "run_retry"

_RETRY_COUNT=0
_retry_fn() {
  _RETRY_COUNT=$((_RETRY_COUNT + 1))
  ((_RETRY_COUNT >= 3))
}

ab::proc::run_retry 5 0 _retry_fn 2>/dev/null || true
_t_eq "run_retry: succeeds on 3rd attempt" "3" "${_RETRY_COUNT}"

# ---------------------------------------------------------------------------
_t_hdr "run_parallel"

# Note: run_parallel takes all args as commands (no max_jobs param)
_POUT_FILE="$(mktemp /tmp/ab_proc_par.XXXXXX)"
ab::proc::run_parallel "echo job1" "echo job2" 2>/dev/null >"${_POUT_FILE}" || true
_t_true "run_parallel: output has content" test -s "${_POUT_FILE}"
_t_true "run_parallel: contains job1" grep -q "job1" "${_POUT_FILE}"
_t_true "run_parallel: contains job2" grep -q "job2" "${_POUT_FILE}"
rm -f "${_POUT_FILE}"

# ---------------------------------------------------------------------------
_t_hdr "parent / list"

PPID_RES="$(ab::proc::parent $$ 2>/dev/null)"
_t_true "parent: returns PID" _is_pos_int "${PPID_RES:-0}"

PROC_LIST="$(ab::proc::list 2>/dev/null | head -5)"
_t_true "list: returns results" _is_nonempty "${PROC_LIST}"

# ---------------------------------------------------------------------------
_t_hdr "signal"

bash -c 'sleep 10' &
_SIG_PID=$!
sleep 0.1 2>/dev/null || true

ab::proc::signal "${_SIG_PID}" "TERM" 2>/dev/null || true
wait "${_SIG_PID}" 2>/dev/null || true
sleep 0.1 2>/dev/null || true
_t_false "signal TERM: process gone" ab::proc::is_running "${_SIG_PID}"

# ---------------------------------------------------------------------------
_t_hdr "PID files (BASHPID)"

# lock_pid must record the real current process (BASHPID), not the parent
# shell's $$ — inside a subshell the two differ.
_lockpid_file="${TMPDIR:-/tmp}/ab_test_lockpid.$$"
( ab::proc::lock_pid "${_lockpid_file}" ) 2>/dev/null || true
_written_pid="$(cat "${_lockpid_file}" 2>/dev/null || printf '')"
[[ "${_written_pid}" =~ ^[0-9]+$ ]] && _t_ok "lock_pid: writes a numeric pid" || _t_fail "lock_pid: numeric pid" "numeric" "${_written_pid:-empty}"
[[ "${_written_pid}" != "$$" ]] && _t_ok "lock_pid: records subshell BASHPID (not $$)" || _t_fail "lock_pid: subshell pid" "BASHPID of subshell (!= $$)" "${_written_pid}"
ab::proc::release_pid "${_lockpid_file}"
[[ ! -f "${_lockpid_file}" ]] && _t_ok "release_pid: removes pidfile" || _t_fail "release_pid: removes pidfile" "absent" "still present"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
