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

_t_hdr "Signal handler registration"
_SIG_COUNT=0
_test_sig_handler() { _SIG_COUNT=$((_SIG_COUNT + 1)); }
ab::signal::on "USR1" "_test_sig_handler"
_t_true "handler registered in map" bash -c "[[ '$(ab::compat::assoc_get _AB_SIG_HANDLERS USR1)' == *'_test_sig_handler'* ]]"

_t_hdr "Manual emit (ab::signal::emit)"
ab::signal::emit "USR1"
_t_eq "handler fired on emit" "1" "${_SIG_COUNT}"
ab::signal::emit "USR1"
_t_eq "handler fired again" "2" "${_SIG_COUNT}"

_t_hdr "Multiple handlers for same signal"
_SIG_COUNT2=0
_test_sig_handler2() { _SIG_COUNT2=$((_SIG_COUNT2 + 1)); }
ab::signal::on "USR1" "_test_sig_handler2"
ab::signal::emit "USR1"
_t_eq "handler1 still fires" "3" "${_SIG_COUNT}"
_t_eq "handler2 also fires" "1" "${_SIG_COUNT2}"

_t_hdr "Duplicate registration prevention"
ab::signal::on "USR1" "_test_sig_handler"
ab::signal::emit "USR1"
_t_eq "no duplicate: handler1 fires once" "4" "${_SIG_COUNT}"

_t_hdr "Unregister handler"
ab::signal::off "USR1" "_test_sig_handler"
_SIG_COUNT=0
_SIG_COUNT2=0
ab::signal::emit "USR1"
_t_eq "unregistered handler not called" "0" "${_SIG_COUNT}"
_t_eq "remaining handler2 still called" "1" "${_SIG_COUNT2}"

_t_hdr "Block / unblock signal"
ab::signal::block "USR1"
_SIG_COUNT2=0
ab::signal::emit "USR1"
_t_eq "blocked signal: handler not called" "0" "${_SIG_COUNT2}"
ab::signal::unblock "USR1"
ab::signal::emit "USR1"
_t_eq "unblocked: handler fires again" "1" "${_SIG_COUNT2}"

_t_hdr "Reset signal"
ab::signal::reset "USR1"
_SIG_COUNT2=0
ab::signal::emit "USR1"
_t_eq "reset: no handlers left" "0" "${_SIG_COUNT2}"

_t_hdr "Signal for invalid name"
_t_false "invalid signal name rejected" ab::signal::on "FAKESIG999" "_test_sig_handler"

_t_hdr "Cleanup on exit handler"
_EXIT_FIRED=0
_test_exit_handler() { _EXIT_FIRED=$((_EXIT_FIRED + 1)); }
ab::signal::cleanup_on_exit "_test_exit_handler"
ab::signal::emit "EXIT"
_t_eq "exit handler fires on emit" "1" "${_EXIT_FIRED}"

_t_hdr "Graceful shutdown"
_TERM_COUNT=0
_TERM_handler() { _TERM_COUNT=$((_TERM_COUNT + 1)); }
ab::signal::on "TERM" "_TERM_handler"
ab::signal::graceful_shutdown
_t_eq "graceful_shutdown fires TERM handler" "1" "${_TERM_COUNT}"

_t_hdr "Status output is non-empty"
status_out="$(ab::signal::status)"
_t_true "status output non-empty" bash -c "[[ -n '${status_out}' ]]"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
