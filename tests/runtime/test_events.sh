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

_t_hdr "Subscribe & Emit"
_EVT_COUNT=0
_evt_handler_a() { _EVT_COUNT=$((_EVT_COUNT + 1)); }
ab::events::on "TEST_EVENT" "_evt_handler_a"
ab::events::emit "TEST_EVENT"
_t_eq "handler fired once" "1" "${_EVT_COUNT}"
ab::events::emit "TEST_EVENT"
_t_eq "handler fired twice" "2" "${_EVT_COUNT}"

_t_hdr "Handler Count"
_t_eq "handler_count=1" "1" "$(ab::events::handler_count "TEST_EVENT")"
_SECOND_HANDLER_COUNT=0
_evt_handler_b() { _SECOND_HANDLER_COUNT=$((_SECOND_HANDLER_COUNT + 1)); }
ab::events::on "TEST_EVENT" "_evt_handler_b"
_t_eq "handler_count=2" "2" "$(ab::events::handler_count "TEST_EVENT")"

_t_hdr "Duplicate subscription prevention"
ab::events::on "TEST_EVENT" "_evt_handler_a"
_t_eq "no duplicate (still 2)" "2" "$(ab::events::handler_count "TEST_EVENT")"

_t_hdr "Unsubscribe"
ab::events::off "TEST_EVENT" "_evt_handler_a"
_t_eq "handler_count after off=1" "1" "$(ab::events::handler_count "TEST_EVENT")"
_EVT_COUNT=0
ab::events::emit "TEST_EVENT"
_t_eq "unsubscribed handler not called" "0" "${_EVT_COUNT}"
_t_eq "remaining handler still called" "1" "${_SECOND_HANDLER_COUNT}"

_t_hdr "Once handler"
_ONCE_COUNT=0
_evt_once_handler() { _ONCE_COUNT=$((_ONCE_COUNT + 1)); }
ab::events::once "ONCE_EVENT" "_evt_once_handler"
ab::events::emit "ONCE_EVENT"
ab::events::emit "ONCE_EVENT"
ab::events::emit "ONCE_EVENT"
_t_eq "once fires exactly once" "1" "${_ONCE_COUNT}"
_t_eq "once handler auto-removed" "0" "$(ab::events::handler_count "ONCE_EVENT")"

_t_hdr "Event with arguments"
_LAST_ARG=""
_evt_arg_handler() { _LAST_ARG="${2:-}"; }
ab::events::on "ARG_EVENT" "_evt_arg_handler"
ab::events::emit "ARG_EVENT" "hello_world"
_t_eq "handler receives arg" "hello_world" "${_LAST_ARG}"
ab::events::emit "ARG_EVENT" "second_arg"
_t_eq "handler receives updated arg" "second_arg" "${_LAST_ARG}"

_t_hdr "Enable / Disable event bus"
_DISABLED_COUNT=0
_evt_disabled_handler() { _DISABLED_COUNT=$((_DISABLED_COUNT + 1)); }
ab::events::on "DISABLED_EVENT" "_evt_disabled_handler"
ab::events::disable
ab::events::emit "DISABLED_EVENT"
_t_eq "disabled bus: handler not called" "0" "${_DISABLED_COUNT}"
ab::events::enable
ab::events::emit "DISABLED_EVENT"
_t_eq "re-enabled bus: handler called" "1" "${_DISABLED_COUNT}"

_t_hdr "Event history"
ab::events::on "HISTORY_EVENT" "_evt_handler_a"
ab::events::emit "HISTORY_EVENT"
local_hist="$(ab::events::history 10)"
_t_true "history contains HISTORY_EVENT" bash -c "[[ '${local_hist}' == *'HISTORY_EVENT'* ]]"

_t_hdr "List events"
events_list="$(ab::events::list_events)"
_t_true "list_events contains TEST_EVENT" bash -c "[[ '${events_list}' == *'TEST_EVENT'* ]]"

_t_hdr "Built-in BOOT events were emitted"
boot_hist="$(ab::events::history 50)"
_t_true "BOOT_START in history" bash -c "[[ '${boot_hist}' == *'BOOT_START'* ]]"
_t_true "BOOT_COMPLETE in history" bash -c "[[ '${boot_hist}' == *'BOOT_COMPLETE'* ]]"

_t_hdr "Emit unknown event (no handlers) is safe"
_t_true "emit with no handlers" ab::events::emit "NONEXISTENT_EVENT_XYZ"

_t_hdr "Async emit (fire and forget)"
_t_true "emit_async is callable" ab::events::emit_async "ASYNC_EVENT"
_t_true "wait_for API exists" ab::compat::function_exists "ab::events::wait_for"

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): history() ends rc=0 even
# when the last ring slot is empty (trailing [[ ]] && printf made rc=1).
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  cd '"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source astrabash.sh >/dev/null 2>&1 || true
  source runtime/events.sh
  ab::events::history >/dev/null || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "events::history: empty ring rc=0 (was rc=1)" || _t_fail "events::history rc" "0" "${_bare_rc}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
