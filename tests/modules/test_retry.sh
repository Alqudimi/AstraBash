#!/usr/bin/env bash
# =============================================================================
# Tests: retry module
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_PASS=0
_FAIL=0
_ok() {
  printf "\033[0;32m  ✔ %s\033[0m\n" "$*"
  _PASS=$((_PASS + 1))
}
_fail() {
  printf "\033[0;31m  ✖ %s\033[0m\n" "$*"
  _FAIL=$((_FAIL + 1))
}
_sect() { printf "\n\033[1;36m── %s ──\033[0m\n" "$*"; }

AB_BOOT_MODE=minimal source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/modules/retry/retry.sh"

_sect "retry::run: success on first attempt"
_calls=0
_succeed_cmd() {
  ((_calls++))
  return 0
}
ab::retry::run 3 0 _succeed_cmd 2>/dev/null
[[ "${_calls}" -eq 1 ]] && _ok "success on first call (1 invocation)" || _fail "wrong invocations: ${_calls}"

_sect "retry::run: retries on failure, then succeeds"
_retry_count=0
_fail_twice_then_ok() {
  ((_retry_count++))
  ((_retry_count < 3)) && return 1
  return 0
}
ab::retry::run 5 0 _fail_twice_then_ok 2>/dev/null
[[ "${_retry_count}" -eq 3 ]] && _ok "retried until success (3 invocations)" || _fail "wrong retry count: ${_retry_count}"

_sect "retry::run: exhausts all attempts"
_always_fail() { return 42; }
rc=0
ab::retry::run 3 0 _always_fail 2>/dev/null || rc=$?
if [[ "${rc}" -ne 0 ]]; then
  _ok "correctly fails on exhaustion (rc=${rc})"
else
  _fail "should have failed but got rc=0"
fi

_sect "retry::run: defaults"
ab::retry::set_default_max 4
ab::retry::set_default_delay 0
[[ "${_AB_RETRY_DEFAULT_MAX}" -eq 4 ]] && _ok "set_default_max works" || _fail "set_default_max failed"
[[ "${_AB_RETRY_DEFAULT_DELAY}" == "0" ]] && _ok "set_default_delay works" || _fail "set_default_delay failed"

_sect "retry::linear: increasing delay counter"
_lin_count=0
_fail_three_times() {
  ((_lin_count++))
  ((_lin_count <= 3)) && return 1
  return 0
}
ab::retry::linear 5 0 0 _fail_three_times 2>/dev/null
[[ "${_lin_count}" -eq 4 ]] && _ok "linear retry: called 4 times (3 failures + 1 success)" || _fail "linear count wrong: ${_lin_count}"

_sect "retry::exponential: retries with zero delay for speed"
_exp_count=0
_fail_four_times() {
  ((_exp_count++))
  ((_exp_count <= 4)) && return 1
  return 0
}
ab::retry::exponential 6 0 0 _fail_four_times 2>/dev/null
[[ "${_exp_count}" -eq 5 ]] && _ok "exponential: 5 invocations (4 fail + 1 success)" || _fail "exponential count wrong: ${_exp_count}"

_sect "retry::until: polls until success"
_poll_count=0
_become_ready_at_3() {
  ((_poll_count++))
  ((_poll_count >= 3)) && return 0
  return 1
}
ab::retry::until 10 0 _become_ready_at_3 2>/dev/null
[[ "${_poll_count}" -ge 3 ]] && _ok "until: polls until condition met" || _fail "until count wrong: ${_poll_count}"

_sect "retry::until: times out"
ab::retry::until 1 1 false 2>/dev/null && _fail "until should time out" || _ok "until correctly times out"

_sect "circuit_breaker: normal operation"
ab::retry::circuit_breaker_open "test_cb" 3 5
ab::retry::circuit_breaker_run "test_cb" true 2>/dev/null
_ok "circuit breaker passes successful command"

_sect "circuit_breaker: opens after threshold"
ab::retry::circuit_breaker_open "cb_fail" 2 5
ab::retry::circuit_breaker_run "cb_fail" false 2>/dev/null || true
ab::retry::circuit_breaker_run "cb_fail" false 2>/dev/null || true
# Circuit should now be OPEN
ab::retry::circuit_breaker_run "cb_fail" true 2>/dev/null && _fail "open circuit should reject" || _ok "circuit breaker OPEN rejects requests"

_sect "circuit_breaker: close resets"
ab::retry::circuit_breaker_close "cb_fail"
state="$(ab::compat::assoc_get _AB_CB_STATES "cb_fail")"
[[ "${state}" == "CLOSED" ]] && _ok "close sets state to CLOSED" || _fail "close failed: state=${state}"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
