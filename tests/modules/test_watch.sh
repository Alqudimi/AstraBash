#!/usr/bin/env bash
# =============================================================================
# Test Suite: watch module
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

_file_exists() { [[ -f "$1" ]]; }
_nonempty() { [[ -n "$1" ]]; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import watch

_AB_TEST_TMPDIR="$(mktemp -d)"
trap 'rm -rf "${_AB_TEST_TMPDIR}"; ab::watch::stop_all 2>/dev/null || true' EXIT

printf '\n\033[1;33m── watch::poll (file change detection) ──\033[0m\n'

TEST_FILE="${_AB_TEST_TMPDIR}/test.txt"
FIRED_FILE="${_AB_TEST_TMPDIR}/fired"
printf 'initial' >"${TEST_FILE}"

_on_change() {
  printf '%s %s' "$1" "$2" >"${FIRED_FILE}"
}

# ab::watch::poll modifies _AB_WATCH_PIDS in-place (not via $())
# so we call it directly and capture the printed ID:
ab::watch::poll "${TEST_FILE}" _on_change 0.1 >/dev/null
WID="${_AB_WATCH_LAST_ID}"

_t_true "poll: returned watch id" _nonempty "${WID}"

# Trigger a file change and wait for the polling interval
sleep 0.2
printf 'modified' >"${TEST_FILE}"
sleep 1.5

_t_true "callback fired after change" _file_exists "${FIRED_FILE}"

ab::watch::stop "${WID}"
_t_ok "stop: no error"

printf '\n\033[1;33m── watch::list ──\033[0m\n'
ab::watch::poll "${TEST_FILE}" _on_change 5 >/dev/null
WID2="${_AB_WATCH_LAST_ID}"
list_out="$(ab::watch::list)"
_t_true "list: header present" grep -q "WATCH_ID" <<<"${list_out}"
ab::watch::stop "${WID2}"

printf '\n\033[1;33m── watch::stop_all ──\033[0m\n'
ab::watch::poll "${TEST_FILE}" _on_change 5 >/dev/null
WID3="${_AB_WATCH_LAST_ID}"
ab::watch::poll "${TEST_FILE}" _on_change 5 >/dev/null
WID4="${_AB_WATCH_LAST_ID}"

_is_diff() { [[ "${WID3}" != "${WID4}" ]]; }
_t_true "poll: unique ids" _is_diff

ab::watch::stop_all
list_after="$(ab::watch::list)"
_t_false "stop_all: wid3 gone" grep -q "${WID3}" <<<"${list_after}"
_t_false "stop_all: wid4 gone" grep -q "${WID4}" <<<"${list_after}"
_t_ok "stop_all: completed"

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): the snapshot-delta helper
# ends rc=0 even when the LAST compared path is unmodified (the trailing
# [[ ]] && printf made it return 1 and the while was the function's exit).
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/watch/watch.sh"
  OLD="file1 100 10
file2 200 20"
  NEW="file1 100 10
file2 200 20"
  _ab_watch_dir_delta "${OLD}" "${NEW}" >/dev/null || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "watch: delta with no changes rc=0 (was rc=1)" || _t_fail "watch: delta rc" "0" "${_bare_rc}"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
