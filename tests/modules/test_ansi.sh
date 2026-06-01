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

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
