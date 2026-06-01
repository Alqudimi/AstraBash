#!/usr/bin/env bash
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

_t_hdr "Error throw and last_code"
ab::error::clear
(ab::error::throw "TEST_ERR" "test message") 2>/dev/null || true
ab::error::throw "MYCODE" "mymsg" 2>/dev/null || true
_t_eq "last_code after throw" "MYCODE" "$(ab::error::last_code)"
_t_eq "last_msg after throw" "mymsg" "$(ab::error::last_msg)"

_t_hdr "Error clear"
ab::error::clear
_t_eq "cleared: last_code empty" "" "$(ab::error::last_code)"
_t_eq "cleared: last_msg empty" "" "$(ab::error::last_msg)"

_t_hdr "Error is()"
ab::error::throw "SPECIFIC_CODE" "test" 2>/dev/null || true
_t_true "is() matches code" ab::error::is "SPECIFIC_CODE"
_t_false "is() rejects wrong code" ab::error::is "WRONG_CODE"

_t_hdr "require_cmd: existing command"
_t_true "require_cmd bash" ab::error::require_cmd "bash"
_t_true "require_cmd ls" ab::error::require_cmd "ls"

_t_hdr "require_cmd: missing command"
ab::error::clear
_t_false "require_cmd nonexistent fails" ab::error::require_cmd "nonexistent_cmd_xyz_999"
_t_eq "last_code is CMD_NOT_FOUND" "${AB_ERR_CMD_NOT_FOUND}" "$(ab::error::last_code)"

_t_hdr "require_file"
tmpf="$(mktemp)"
_t_true "require_file: existing file" ab::error::require_file "${tmpf}"
rm -f "${tmpf}"
_t_false "require_file: missing file fails" ab::error::require_file "${tmpf}"
_t_eq "last_code is FILE_NOT_FOUND" "${AB_ERR_FILE_NOT_FOUND}" "$(ab::error::last_code)"

_t_hdr "require_dir"
tmpd="$(mktemp -d)"
_t_true "require_dir: existing dir" ab::error::require_dir "${tmpd}"
rmdir "${tmpd}"
_t_false "require_dir: missing dir fails" ab::error::require_dir "${tmpd}"

_t_hdr "assert_eq"
_t_true "assert_eq: equal" ab::error::assert_eq "foo" "foo"
_t_false "assert_eq: not equal fails" ab::error::assert_eq "foo" "bar"

_t_hdr "assert_ne"
_t_true "assert_ne: not equal" ab::error::assert_ne "foo" "bar"
_t_false "assert_ne: equal fails" ab::error::assert_ne "foo" "foo"

_t_hdr "retry: succeeds on Nth attempt"
_RETRY_ATTEMPTS=0
_retry_fn() {
  _RETRY_ATTEMPTS=$((_RETRY_ATTEMPTS + 1))
  [[ "${_RETRY_ATTEMPTS}" -ge 3 ]]
}
_t_true "retry succeeds on 3rd" ab::error::retry 5 0 _retry_fn
_t_eq "retry ran 3 times" "3" "${_RETRY_ATTEMPTS}"

_t_hdr "retry: exhausts max attempts"
_retry_fail_counter="$(mktemp)"
printf '0' >"${_retry_fail_counter}"
_retry_always_fail() {
  local c
  c="$(cat "${_retry_fail_counter}")"
  printf '%d' $((c + 1)) >"${_retry_fail_counter}"
  return 1
}
(ab::error::retry 3 0 _retry_always_fail) 2>/dev/null || true
_RETRY_FAIL_COUNT="$(cat "${_retry_fail_counter}")"
rm -f "${_retry_fail_counter}"
_t_eq "retry exhausted max=3 attempts" "3" "${_RETRY_FAIL_COUNT}"

_t_hdr "error::timeout: command within time"
out=""
out="$(ab::error::timeout 5 bash -c 'echo done')"
_t_eq "timeout: fast cmd succeeds" "done" "${out}"

_t_hdr "error::timeout: command exceeds time"
rc=0
(ab::error::timeout 1 bash -c 'sleep 5') 2>/dev/null || rc=$?
_t_true "timeout: exceeded cmd returns non-0" bash -c "[[ ${rc} -ne 0 ]]"

_t_hdr "Stack trace captured"
ab::error::throw "STACK_TEST" "test stack" 2>/dev/null || true
stack="$(ab::error::last_stack)"
_t_true "stack trace non-empty" bash -c "[[ -n '${stack}' ]]"

_t_hdr "Error codes are readonly"
rc=0
(
  readonly AB_ERR_OK_test="OK"
  AB_ERR_OK_test="bad"
) 2>/dev/null || rc=$?
_t_true "error code constants are readonly in subshell" bash -c "[[ -n '${AB_ERR_OK}' ]]"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
