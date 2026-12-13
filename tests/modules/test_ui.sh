#!/usr/bin/env bash
# =============================================================================
# Test Suite: ui module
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
  ("$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_is_int() {
  local name="$1" val="$2"
  [[ "${val}" =~ ^[0-9]+$ ]] && _t_ok "${name}" || _t_fail "${name}" "integer" "${val}"
}
_t_nonempty() {
  local name="$1" val="$2"
  [[ -n "${val}" ]] && _t_ok "${name}" || _t_fail "${name}" "non-empty" "empty"
}
_t_contains() {
  local name="$1" haystack="$2" needle="$3"
  # Bash-native LITERAL substring match (no pipeline) — avoids SIGPIPE
  # flakiness under set -o pipefail. For regex assertions use _t_regex.
  if [[ "${haystack}" == *"${needle}"* ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "contains '${needle}'" "not found in: ${haystack:0:60}"
  fi
}
_t_regex() {
  local name="$1" haystack="$2" pattern="$3"
  # Bash-native regex match (no pipeline) — same SIGPIPE rationale.
  if [[ "${haystack}" =~ ${pattern} ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "matches '${pattern}'" "not found in: ${haystack:0:60}"
  fi
}

# Load runtime + ui module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import ui

# Disable color for deterministic text output in CI / non-TTY
_AB_UI_COLOR=0

# ---------------------------------------------------------------------------
_t_hdr "Terminal Dimensions"

W="$(ab::ui::terminal_width 2>/dev/null)"
_t_is_int "terminal_width: returns integer" "${W}"
_t_true "terminal_width: >= 1" test "${W}" -ge 1

H="$(ab::ui::terminal_height 2>/dev/null)"
_t_is_int "terminal_height: returns integer" "${H}"
_t_true "terminal_height: >= 1" test "${H}" -ge 1

# ---------------------------------------------------------------------------
_t_hdr "Color Support Detection"

_t_false "supports_color: false when _AB_UI_COLOR=0" ab::ui::supports_color

_AB_UI_COLOR=1
_t_true "supports_color: true when _AB_UI_COLOR=1" ab::ui::supports_color
_AB_UI_COLOR=0

# ---------------------------------------------------------------------------
_t_hdr "Text Styling (no-color mode)"

_t_eq "bold: plain text in no-color" "hello" "$(ab::ui::bold "hello")"
_t_eq "italic: plain text in no-color" "world" "$(ab::ui::italic "world")"
_t_eq "underline: plain text in no-color" "test" "$(ab::ui::underline "test")"

# ---------------------------------------------------------------------------
_t_hdr "Status Messages"

SUCCESS_OUT="$(ab::ui::success "all done" 2>/dev/null)"
_t_contains "success: contains message text" "${SUCCESS_OUT}" "all done"

INFO_OUT="$(ab::ui::info "information" 2>/dev/null)"
_t_contains "info: contains message text" "${INFO_OUT}" "information"

# warn and error write to stderr — capture with 2>&1
WARN_OUT="$(ab::ui::warn "be careful" 2>&1)"
_t_contains "warn: contains message text" "${WARN_OUT}" "be careful"

ERR_OUT="$(ab::ui::error "failed" 2>&1)"
_t_contains "error: contains message text" "${ERR_OUT}" "failed"

# ---------------------------------------------------------------------------
_t_hdr "Print / Println"

PRINT_OUT="$(ab::ui::print "no newline")"
_t_eq "print: text without trailing newline" "no newline" "${PRINT_OUT}"

PRINTLN_OUT="$(printf '%s' "$(ab::ui::println "with newline")")"
_t_contains "println: contains text" "${PRINTLN_OUT}" "with newline"

# ---------------------------------------------------------------------------
_t_hdr "Header / Divider"

HDR_OUT="$(ab::ui::header "My Section" 2>/dev/null)"
_t_contains "header: contains section title" "${HDR_OUT}" "My Section"
_t_nonempty "header: non-empty output" "${HDR_OUT}"

DIV_OUT="$(ab::ui::divider 2>/dev/null)"
_t_nonempty "divider: non-empty output" "${DIV_OUT}"

# ---------------------------------------------------------------------------
_t_hdr "Box"

BOX_OUT="$(ab::ui::box "Hello Box" 40 2>/dev/null)"
_t_contains "box: contains title text" "${BOX_OUT}" "Hello Box"
_t_contains "box: has border chars" "${BOX_OUT}" "+"

# ---------------------------------------------------------------------------
_t_hdr "Banner"

BAN_OUT="$(ab::ui::banner "AstraBash" 2>/dev/null)"
_t_contains "banner: contains title text" "${BAN_OUT}" "AstraBash"

# ---------------------------------------------------------------------------
_t_hdr "Table"

_t_headers=("Name" "Version" "Status")
_t_rows=("str" "2.0.0" "ok" "math" "2.0.0" "ok")
TABLE_OUT="$(ab::ui::table "_t_headers" "_t_rows" 3 2>/dev/null)"
_t_contains "table: contains header Name" "${TABLE_OUT}" "Name"
_t_contains "table: contains header Version" "${TABLE_OUT}" "Version"
_t_contains "table: contains row data" "${TABLE_OUT}" "str"
_t_contains "table: has border plus chars" "${TABLE_OUT}" "+--"

# ---------------------------------------------------------------------------
_t_hdr "List"

_items=("alpha" "beta" "gamma")
LIST_BULLET="$(ab::ui::list "_items" "bullet" 2>/dev/null)"
_t_contains "list bullet: contains alpha" "${LIST_BULLET}" "alpha"
_t_contains "list bullet: contains beta" "${LIST_BULLET}" "beta"
_t_contains "list bullet: contains gamma" "${LIST_BULLET}" "gamma"

LIST_NUM="$(ab::ui::list "_items" "numbered" 2>/dev/null)"
_t_regex "list numbered: has numbers" "${LIST_NUM}" "[1-9]\."

LIST_DASH="$(ab::ui::list "_items" "dash" 2>/dev/null)"
_t_contains "list dash: contains alpha" "${LIST_DASH}" "alpha"
_t_regex "list dash: has dash marker" "${LIST_DASH}" "^[[:space:]]*-"

# ---------------------------------------------------------------------------
_t_hdr "Progress Bar"

PB_OUT="$(ab::ui::progress_bar 50 100 20 "Loading" 2>/dev/null)"
_t_contains "progress_bar 50%: shows percent" "${PB_OUT}" "50%"
_t_contains "progress_bar 50%: shows label" "${PB_OUT}" "Loading"

PB_DONE="$(ab::ui::progress_bar 100 100 20 "Done" 2>/dev/null)"
_t_contains "progress_bar 100%: shows 100%" "${PB_DONE}" "100%"

PB_ZERO="$(ab::ui::progress_bar 0 100 20 "" 2>/dev/null)"
_t_contains "progress_bar 0%: shows 0%" "${PB_ZERO}" "0%"

# ---------------------------------------------------------------------------
_t_hdr "Color Rendering"

_AB_UI_COLOR=1
COLOR_OUT="$(ab::ui::color "green" "hello")"
_t_contains "color: output contains text" "${COLOR_OUT}" "hello"
_t_contains "color: output contains escape code" "${COLOR_OUT}" $'\033'
_AB_UI_COLOR=0

NOCOLOR_OUT="$(ab::ui::color "green" "hello")"
_t_eq "color: plain text when color off" "hello" "${NOCOLOR_OUT}"

# ---------------------------------------------------------------------------
_t_hdr "Badge and Code Block"

BADGE_OUT="$(ab::ui::badge "v2.0" 2>/dev/null)"
_t_contains "badge: contains text" "${BADGE_OUT}" "v2.0"

CODE_OUT="$(ab::ui::code_block "echo hello" "bash" 2>/dev/null)"
_t_contains "code_block: contains code" "${CODE_OUT}" "echo hello"

# ---------------------------------------------------------------------------
_t_hdr "Module Registration"

_t_true "ui module is loaded" ab::registry::is_loaded "ui"
_t_true "ab::ui::success registered" ab::registry::func_registered "ab::ui::success"
_t_true "ab::ui::error registered" ab::registry::func_registered "ab::ui::error"
_t_true "ab::ui::warn registered" ab::registry::func_registered "ab::ui::warn"
_t_true "ab::ui::info registered" ab::registry::func_registered "ab::ui::info"
_t_true "ab::ui::table registered" ab::registry::func_registered "ab::ui::table"
_t_true "ab::ui::progress_bar registered" ab::registry::func_registered "ab::ui::progress_bar"
_t_true "ab::ui::spinner_start registered" ab::registry::func_registered "ab::ui::spinner_start"
_t_true "ab::ui::banner registered" ab::registry::func_registered "ab::ui::banner"
_t_true "ab::ui::terminal_width registered" ab::registry::func_registered "ab::ui::terminal_width"
_t_true "ab::ui::terminal_height registered" ab::registry::func_registered "ab::ui::terminal_height"
_t_true "ab::ui::supports_color registered" ab::registry::func_registered "ab::ui::supports_color"
_t_true "ab::ui::badge registered" ab::registry::func_registered "ab::ui::badge"
_t_true "ab::ui::code_block registered" ab::registry::func_registered "ab::ui::code_block"

# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
_t_hdr "Regression: array-name gates & progress_bar contract (2.3.10)"
# Array-name arguments are interpolated into eval strings — unsafe names must
# be rejected loudly (rc=1), and total<=0 must be a clean rc=1, not garbage
# output from a division-by-zero.

_t_false "table rejects unsafe headers name" ab::ui::table "h[" rows 1
_t_false "table rejects unsafe rows name" ab::ui::table headers "r;" 1
_t_false "list rejects unsafe array name" ab::ui::list "bad name"
_t_false "select rejects unsafe array name" ab::ui::select "pick one" "bad/name"
_t_false "multiselect rejects unsafe array name" ab::ui::multiselect "pick" "bad=name"

_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import ui >/dev/null 2>&1
  ab::ui::progress_bar 5 0 >/dev/null 2>&1 || true
  echo ALIVE
' 2>/dev/null)"
_t_eq "progress_bar total=0 returns cleanly under set -e" "${_T_R}" "ALIVE"

PB_BAD_RC=0
ab::ui::progress_bar 5 0 >/dev/null 2>&1 || PB_BAD_RC=$?
_t_eq "progress_bar total=0 exit code is 1" "${PB_BAD_RC}" "1"

PB_BAD2_RC=0
ab::ui::progress_bar "abc" 10 >/dev/null 2>&1 || PB_BAD2_RC=$?
_t_eq "progress_bar non-numeric current exit code is 1" "${PB_BAD2_RC}" "1"

# Valid inputs keep working (existing behavior preserved).
PB_OK="$(ab::ui::progress_bar 1 2 10 "x" 2>/dev/null)"
_t_contains "progress_bar valid input still renders" "${PB_OK}" "50%"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  Passed:  %d\n' "${TESTS_PASSED}"
printf '  Failed:  %d\n' "${TESTS_FAILED}"
printf '\n'

[[ "${TESTS_FAILED}" -eq 0 ]]
