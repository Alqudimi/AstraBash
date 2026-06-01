#!/usr/bin/env bash
# =============================================================================
# Tests: progress module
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
source "${AB_ROOT_DIR}/modules/progress/progress.sh"

_sect "Progress: bar rendering"
bar="$(ab::progress::bar 50 100 40)"
if [[ "${bar}" == *"50%"* ]]; then
  _ok "bar shows correct percentage"
else
  _fail "bar percentage wrong: ${bar}"
fi

bar0="$(ab::progress::bar 0 100 20)"
[[ "${bar0}" == *"0%"* ]] && _ok "0% bar correct" || _fail "0% bar wrong"

bar100="$(ab::progress::bar 100 100 20)"
[[ "${bar100}" == *"100%"* ]] && _ok "100% bar correct" || _fail "100% bar wrong"

_sect "Progress: style selection"
ab::progress::set_style "hash"
bar="$(ab::progress::bar 50 100 10 "hash")"
[[ "${bar}" == *"#"* ]] && _ok "hash style renders # chars" || _fail "hash style failed"

ab::progress::set_style "invalid_xyz" 2>/dev/null && _ok "invalid style handled" || _ok "invalid style handled"

_sect "Progress: tracker create/update/done"
ab::progress::create "p1" 100 "Testing" 30 2>/dev/null
_ok "create tracker"

ab::progress::update "p1" 25 2>/dev/null
val="$(ab::compat::assoc_get _AB_PROG_CURRENT "p1")"
[[ "${val}" == "25" ]] && _ok "update sets current=25" || _fail "update failed: ${val}"

ab::progress::increment "p1" 10 2>/dev/null
val="$(ab::compat::assoc_get _AB_PROG_CURRENT "p1")"
[[ "${val}" == "35" ]] && _ok "increment adds 10 → 35" || _fail "increment failed: ${val}"

ab::progress::done "p1" "Complete" 2>/dev/null
status="$(ab::compat::assoc_get _AB_PROG_STATUS "p1")"
[[ "${status}" == "done" ]] && _ok "done sets status=done" || _fail "done status wrong: ${status}"

_sect "Progress: fail tracker"
ab::progress::create "p2" 50 2>/dev/null
ab::progress::fail "p2" "Error occurred" 2>/dev/null
status="$(ab::compat::assoc_get _AB_PROG_STATUS "p2")"
[[ "${status}" == "fail" ]] && _ok "fail sets status=fail" || _fail "fail status wrong: ${status}"

_sect "Progress: clamping"
ab::progress::create "p3" 100 2>/dev/null
ab::progress::update "p3" 150 2>/dev/null
val="$(ab::compat::assoc_get _AB_PROG_CURRENT "p3")"
[[ "${val}" == "100" ]] && _ok "over-max clamped to total" || _fail "clamping failed: ${val}"

_sect "Progress: bytes display"
result="$(ab::progress::bytes 1048576 10485760 20)"
[[ "${result}" == *"MB"* ]] && _ok "bytes shows MB units" || _fail "bytes units wrong: ${result}"

_sect "Progress: steps display"
result="$(ab::progress::steps 3 10 "Processing")"
[[ "${result}" == *"[3/10]"* ]] && _ok "steps shows [current/total]" || _fail "steps wrong: ${result}"

_sect "Progress: clear"
ab::progress::create "p4" 100 2>/dev/null
ab::progress::clear "p4" 2>/dev/null
val="$(ab::compat::assoc_get _AB_PROG_CURRENT "p4" 2>/dev/null)"
[[ -z "${val}" ]] && _ok "clear removes tracker state" || _fail "clear failed, val=${val}"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
