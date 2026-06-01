#!/usr/bin/env bash
# =============================================================================
# Tests: spinner module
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
source "${AB_ROOT_DIR}/modules/spinner/spinner.sh"

_sect "Spinner: basic state"
ab::spinner::start "t1" "Testing..." "line"
if ab::spinner::is_running "t1"; then
  _ok "is_running returns true for active spinner"
else
  _fail "is_running should return true"
fi

ab::spinner::stop "t1" 2>/dev/null
if ! ab::spinner::is_running "t1"; then
  _ok "is_running returns false after stop"
else
  _fail "is_running should return false after stop"
fi

_sect "Spinner: update label"
ab::spinner::start "t2" "Loading" "dots"
ab::spinner::update "t2" "Still loading..."
if ab::spinner::is_running "t2"; then
  _ok "spinner still running after update"
else
  _fail "spinner should be running after update"
fi
ab::spinner::succeed "t2" "Done!" 2>/dev/null
_ok "succeed finalizes spinner"

_sect "Spinner: fail state"
ab::spinner::start "t3" "Risky op" "arc"
ab::spinner::fail "t3" "Failed!" 2>/dev/null
_ok "fail finalizes spinner"

_sect "Spinner: set_style"
ab::spinner::set_style "circle"
if [[ "${_AB_SPIN_STYLE}" == "circle" ]]; then
  _ok "set_style updates global style"
else
  _fail "set_style failed: got ${_AB_SPIN_STYLE}"
fi

ab::spinner::set_style "invalid_style_xyz" 2>/dev/null
if [[ "${_AB_SPIN_STYLE}" == "dots" ]]; then
  _ok "invalid style falls back to dots"
else
  _fail "invalid style fallback failed"
fi

_sect "Spinner: run_with"
ab::spinner::run_with "Test true command" true 2>/dev/null
_ok "run_with: succeeds with true"

if ab::spinner::run_with "Test false command" false 2>/dev/null; then
  _fail "run_with: should fail with false"
else
  _ok "run_with: correctly reports failure"
fi

_sect "Spinner: list_styles"
styles="$(ab::spinner::list_styles)"
if [[ "${styles}" == *"dots"* && "${styles}" == *"line"* ]]; then
  _ok "list_styles shows expected styles"
else
  _fail "list_styles missing expected styles"
fi

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
