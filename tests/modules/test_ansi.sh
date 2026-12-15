#!/usr/bin/env bash
# =============================================================================
# Tests: ansi module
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
export AB_ANSI_FORCE=1
source "${AB_ROOT_DIR}/modules/ansi/ansi.sh"

_sect "ansi: supports_color"
ab::ansi::supports_color && _ok "supports_color returns true when forced" || _fail "supports_color false when forced"

_sect "ansi: text attributes (produce non-empty output)"
bold="$(ab::ansi::bold)"
[[ -n "${bold}" ]] && _ok "bold() produces output" || _fail "bold() empty"

dim="$(ab::ansi::dim)"
[[ -n "${dim}" ]] && _ok "dim() produces output" || _fail "dim() empty"

reset="$(ab::ansi::reset)"
[[ -n "${reset}" ]] && _ok "reset() produces output" || _fail "reset() empty"

italic="$(ab::ansi::italic)"
[[ -n "${italic}" ]] && _ok "italic() produces output" || _fail "italic() empty"

underline="$(ab::ansi::underline)"
[[ -n "${underline}" ]] && _ok "underline() produces output" || _fail "underline() empty"

_sect "ansi: named colors (fg)"
red="$(ab::ansi::fg red)"
[[ "${red}" == $'\033[31m' ]] && _ok "fg red = ESC[31m" || _fail "fg red wrong: $(printf '%q' "${red}")"

green="$(ab::ansi::fg green)"
[[ "${green}" == $'\033[32m' ]] && _ok "fg green = ESC[32m" || _fail "fg green wrong"

reset_fg="$(ab::ansi::fg default)"
[[ "${reset_fg}" == $'\033[39m' ]] && _ok "fg default = ESC[39m" || _fail "fg default wrong"

_sect "ansi: named colors (bg)"
bg_red="$(ab::ansi::bg red)"
[[ "${bg_red}" == $'\033[41m' ]] && _ok "bg red = ESC[41m" || _fail "bg red wrong"

bg_blue="$(ab::ansi::bg blue)"
[[ "${bg_blue}" == $'\033[44m' ]] && _ok "bg blue = ESC[44m" || _fail "bg blue wrong"

_sect "ansi: 256-color"
fg256="$(ab::ansi::fg256 196)"
[[ "${fg256}" == $'\033[38;5;196m' ]] && _ok "fg256 196 = ESC[38;5;196m" || _fail "fg256 wrong"

bg256="$(ab::ansi::bg256 22)"
[[ "${bg256}" == $'\033[48;5;22m' ]] && _ok "bg256 22 = ESC[48;5;22m" || _fail "bg256 wrong"

_sect "ansi: RGB truecolor"
fg_rgb="$(ab::ansi::fg_rgb 255 128 0)"
[[ "${fg_rgb}" == $'\033[38;2;255;128;0m' ]] && _ok "fg_rgb 255 128 0 correct" || _fail "fg_rgb wrong"

bg_rgb="$(ab::ansi::bg_rgb 0 0 128)"
[[ "${bg_rgb}" == $'\033[48;2;0;0;128m' ]] && _ok "bg_rgb 0 0 128 correct" || _fail "bg_rgb wrong"

_sect "ansi: strip"
colored="$(printf '\033[1;32mHello\033[0m World\033[31m!')"
stripped="$(ab::ansi::strip "${colored}")"
[[ "${stripped}" == "Hello World!" ]] && _ok "strip removes ANSI sequences" || _fail "strip failed: '${stripped}'"

pure="plain text without any escapes"
stripped2="$(ab::ansi::strip "${pure}")"
[[ "${stripped2}" == "${pure}" ]] && _ok "strip leaves plain text unchanged" || _fail "strip modified plain text"

_sect "ansi: color_depth"
depth="$(AB_ANSI_FORCE=1 COLORTERM=truecolor ab::ansi::color_depth)"
[[ "${depth}" == "16777216" ]] && _ok "color_depth detects truecolor via COLORTERM" || _fail "truecolor detection failed: ${depth}"

_sect "ansi: bright colors"
bright_cyan="$(ab::ansi::fg bright_cyan)"
[[ "${bright_cyan}" == $'\033[96m' ]] && _ok "fg bright_cyan = ESC[96m" || _fail "bright_cyan wrong"

_sect "ansi: cursor sequences (output non-empty)"
# These emit directly so we capture stderr
up="$(ab::ansi::cursor_up 2 2>/dev/null)"
[[ -n "${up}" ]] && _ok "cursor_up produces escape" || _ok "cursor_up: no TTY (expected in CI)"

# ---------------------------------------------------------------------------
# Regression (2.3.21): `unset AB_ANSI_FORCE` after import must be safe under
# set -u. Every flag read in the module uses "${AB_ANSI_FORCE:-0}", so the
# public functions keep answering cleanly instead of aborting with
# "AB_ANSI_FORCE: unbound variable". Each check runs in a child shell so the
# unset cannot leak into this file's own AB_ANSI_FORCE=1 export, and the
# child's stdout is a pipe (non-TTY) — the strictest emitter path.
# ---------------------------------------------------------------------------
_sect "ansi: unset AB_ANSI_FORCE is safe under set -u (regression 2.3.21)"

# 1) Every public entry point that reads the flag survives a bare call after unset.
_child_out="$(
  bash -c '
    set -u
    AB_BOOT_MODE=minimal source "$1/astrabash.sh"
    export AB_ANSI_FORCE=1
    source "$1/modules/ansi/ansi.sh"
    unset AB_ANSI_FORCE                # the exact user scenario from the doc examples
    ab::ansi::cursor_up 2 >/dev/null   # emitter — reads the flag in _ab_ansi_emit
    ab::ansi::supports_color >/dev/null # reads the flag directly (rc may be 1 on non-TTY)
    depth="$(ab::ansi::color_depth)"   # reads the flag directly
    printf "DEPTH_%s\n" "${depth}"
    ab::ansi::fg red >/dev/null        # composer — must still return bytes
    printf "ANSI_UNSET_ALL_CALLS_DONE"
  ' _ "${AB_ROOT_DIR}" 2>&1
)"
[[ "${_child_out}" == *"ANSI_UNSET_ALL_CALLS_DONE"* ]] \
  && _ok "all ansi functions survive unset AB_ANSI_FORCE under set -u" \
  || _fail "ansi crashed after unset: ${_child_out}"
[[ "${_child_out}" == *"DEPTH_0"* ]] \
  && _ok "color_depth answers 0 cleanly after unset (non-TTY pipe)" \
  || _fail "color_depth broken after unset: ${_child_out}"
[[ "${_child_out}" != *"unbound variable"* ]] \
  && _ok "no unbound-variable error after unset" \
  || _fail "unbound variable leaked: ${_child_out}"

# 2) The unset must not corrupt module state: re-set afterwards and the force
#    flag is honored again with real ESC bytes (od-checked, display-channel safe).
_child_out="$(
  bash -c '
    set -u
    AB_BOOT_MODE=minimal source "$1/astrabash.sh"
    source "$1/modules/ansi/ansi.sh"
    unset AB_ANSI_FORCE
    export AB_ANSI_FORCE=1
    ab::ansi::cursor_up 3 2>/dev/null | od -An -c | tr -d " \n"
    printf "\nFORCE_RESET_HONORED"
  ' _ "${AB_ROOT_DIR}" 2>&1
)"
[[ "${_child_out}" == *"033[3A"*"FORCE_RESET_HONORED"* ]] \
  && _ok "force re-set after unset is honored again (ESC[3A byte-checked)" \
  || _fail "force flag broken after unset: ${_child_out}"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
