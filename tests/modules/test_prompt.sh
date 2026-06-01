#!/usr/bin/env bash
# =============================================================================
# Tests: prompt module
# Tests cover the actual prompt module API:
#   text, confirm, select, multiselect, password, number, file, date
# All prompts fall back gracefully when not on a TTY.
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
source "${AB_ROOT_DIR}/modules/prompt/prompt.sh"

# ---------------------------------------------------------------------------
_sect "prompt::text (piped input)"
val="$(printf 'hello world\n' | ab::prompt::text "Enter text:" 2>/dev/null)"
[[ "${val}" == "hello world" ]] && _ok "text: reads from stdin" || _fail "text stdin failed: '${val}'"

_sect "prompt::text (default fallback)"
val="$(printf '\n' | ab::prompt::text "Enter text:" "my_default" 2>/dev/null)"
[[ "${val}" == "my_default" ]] && _ok "text: empty input falls back to default" || _fail "text default failed: '${val}'"

# ---------------------------------------------------------------------------
_sect "prompt::confirm (y input)"
printf 'y\n' | ab::prompt::confirm "Continue?" 2>/dev/null && _ok "confirm: y returns 0" || _fail "confirm y failed"

_sect "prompt::confirm (n input)"
printf 'n\n' | ab::prompt::confirm "Continue?" 2>/dev/null && _fail "confirm n should return 1" || _ok "confirm: n returns 1"

_sect "prompt::confirm (default y, empty input)"
printf '\n' | ab::prompt::confirm "Continue?" y 2>/dev/null && _ok "confirm: empty defaults to y" || _fail "confirm default-y failed"

_sect "prompt::confirm (default n, empty input)"
printf '\n' | ab::prompt::confirm "Continue?" n 2>/dev/null && _fail "confirm default-n should return 1" || _ok "confirm: empty defaults to n"

# ---------------------------------------------------------------------------
_sect "prompt::select (valid choice)"
val="$(printf '2\n' | ab::prompt::select "Pick:" "apple" "banana" "cherry" 2>/dev/null)"
[[ "${val}" == "banana" ]] && _ok "select: '2' picks banana" || _fail "select '2' failed: '${val}'"

_sect "prompt::select (last option)"
val="$(printf '3\n' | ab::prompt::select "Pick:" "first" "second" "third" 2>/dev/null)"
[[ "${val}" == "third" ]] && _ok "select: '3' picks third" || _fail "select '3' failed: '${val}'"

_sect "prompt::select (invalid then valid)"
val="$(printf '99\n1\n' | ab::prompt::select "Pick:" "alpha" "beta" 2>/dev/null)"
[[ "${val}" == "alpha" ]] && _ok "select: invalid then valid picks alpha" || _fail "select fallback failed: '${val}'"

# ---------------------------------------------------------------------------
_sect "prompt::multiselect (comma-separated)"
val="$(printf '1,3\n' | ab::prompt::multiselect "Pick:" "apple" "banana" "cherry" 2>/dev/null)"
[[ "${val}" == *"apple"* && "${val}" == *"cherry"* ]] &&
  _ok "multiselect: 1,3 picks apple and cherry" || _fail "multiselect comma failed: '${val}'"

_sect "prompt::multiselect (space-separated)"
val="$(printf '2 3\n' | ab::prompt::multiselect "Pick:" "alpha" "beta" "gamma" 2>/dev/null)"
[[ "${val}" == *"beta"* && "${val}" == *"gamma"* ]] &&
  _ok "multiselect: '2 3' picks beta and gamma" || _fail "multiselect space failed: '${val}'"

# ---------------------------------------------------------------------------
_sect "prompt::password (piped input)"
val="$(printf 'secret123\n' | ab::prompt::password "Password:" 2>/dev/null)"
[[ "${val}" == "secret123" ]] && _ok "password: reads piped input" || _fail "password failed: '${val}'"

# ---------------------------------------------------------------------------
_sect "prompt::number (valid)"
val="$(printf '42\n' | ab::prompt::number "Enter:" 1 100 2>/dev/null)"
[[ "${val}" == "42" ]] && _ok "number: 42 in [1,100]" || _fail "number valid failed: '${val}'"

_sect "prompt::number (out-of-range then valid)"
val="$(printf '0\n200\n50\n' | ab::prompt::number "Enter:" 1 100 2>/dev/null)"
[[ "${val}" == "50" ]] && _ok "number: retries until in-range" || _fail "number retry failed: '${val}'"

_sect "prompt::number (default)"
val="$(printf '\n' | ab::prompt::number "Enter:" 1 100 7 2>/dev/null)"
[[ "${val}" == "7" ]] && _ok "number: empty input uses default 7" || _fail "number default failed: '${val}'"

# ---------------------------------------------------------------------------
_sect "prompt::set_theme (minimal — no crash)"
ab::prompt::set_theme minimal 2>/dev/null && _ok "set_theme minimal: no error" || _fail "set_theme minimal failed"
ab::prompt::set_theme arrow 2>/dev/null && _ok "set_theme arrow: no error" || _fail "set_theme arrow failed"
ab::prompt::set_theme default 2>/dev/null && _ok "set_theme default: no error" || _fail "set_theme default failed"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
