#!/usr/bin/env bash
# verify_color_doc.sh — mechanically verify every claim in
# docs/api/modules/color.md against the real module (house standard, see
# verify_units_doc.sh / verify_crypto_clipboard_docs.sh): documentation
# that documents an output must be re-executed at publish time.
#
# Layers verified here:
#   1. Byte-exact escape sequences in an ENABLED state. The module
#      auto-degrades on a non-TTY, so the verifier sets the same in-process
#      state a real truecolor terminal gets at import (_AB_COLOR_ENABLED=1,
#      _AB_COLOR_DEPTH=3) — identical state, identical bytes.
#   2. Depth-2 fallback bytes for rgb/hex (the 6x6x6 cube approximation).
#   3. Degradation: with color disabled, emitters print nothing and the
#      text-safe wrappers print plain text.
#   4. Every error gate: verbatim stderr + rc=1.
#   5. Theme tables for both built-ins, palette line count.
#   6. Zero-ghost audit: every ab::color::* token on the page must exist
#      in the real imported module (declare -F) — the page may never
#      document a function that does not exist.
set -uo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASSED=0
FAILED=0

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import color

ok()   { PASSED=$((PASSED + 1)); }
bad()  { FAILED=$((FAILED + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; }
expect() { # expect <label> <expected> <actual>
  if [[ "$2" == "$3" ]]; then ok; else bad "$1" "$2" "$3"; fi
}
expect_bytes() { # expect_bytes <label> <expected-esc-string> <cmd...>
  local label="$1" want="$2"; shift 2
  local got
  got="$("$@" 2>&1)"
  if [[ "$got" == "$want" ]]; then ok; else bad "$label (bytes)" "$want" "$got"; fi
}
expect_err() { # expect_err <label> <expected-warning> <cmd...>
  local label="$1" want="$2"; shift 2
  local got rc=0
  got="$("$@" 2>&1)" || rc=$?
  if [[ "$got" == "$want" && "$rc" -eq 1 ]]; then
    ok
  else
    bad "$label (stderr+rc)" "rc=1 ${want}" "rc=${rc} ${got}"
  fi
}
expect_rc() { # expect_rc <label> <wanted-rc> <cmd...>
  local label="$1" want="$2"; shift 2
  "$@" >/dev/null 2>&1
  local rc=$?
  if [[ "$rc" -eq "$want" ]]; then ok; else bad "$label (rc)" "$want" "$rc"; fi
}

page="${AB_ROOT_DIR}/docs/api/modules/color.md"

# ---------------------------------------------------------------------------
# 6. Zero-ghost audit of the page itself
# ---------------------------------------------------------------------------
while IFS= read -r tok; do
  [[ "$tok" == "ab::import" || "$tok" == "ab::version" ]] && continue
  if declare -F "$tok" >/dev/null 2>&1; then ok; else bad "page symbol ${tok}" "exists" "missing"; fi
done < <(grep -oE 'ab::color::[a-z0-9_]+' "$page" | sort -u)

# ---------------------------------------------------------------------------
# 1. Enabled truecolor bytes (state identical to a real terminal)
# ---------------------------------------------------------------------------
_AB_COLOR_ENABLED=1
_AB_COLOR_DEPTH=3

expect_bytes "fg red"        $'\033[31m'   ab::color::fg red
expect_bytes "fg bred"       $'\033[91m'   ab::color::fg bred
expect_bytes "fg gray alias" $'\033[90m'   ab::color::fg gray
expect_bytes "fg grey alias" $'\033[90m'   ab::color::fg grey
expect_bytes "fg bwhite"     $'\033[97m'   ab::color::fg bwhite
expect_bytes "fg unknown -> white fallback" $'\033[37m' ab::color::fg nosuchcolor
expect_bytes "bg red"        $'\033[41m'   ab::color::bg red
expect_bytes "bg byellow"    $'\033[103m'  ab::color::bg byellow
expect_bytes "bg unknown -> empty" ""      ab::color::bg nosuchcolor

expect_bytes "reset"    $'\033[0m' ab::color::reset
expect_bytes "bold"     $'\033[1m' ab::color::bold
expect_bytes "dim"      $'\033[2m' ab::color::dim
expect_bytes "italic"   $'\033[3m' ab::color::italic
expect_bytes "underline" $'\033[4m' ab::color::underline
expect_bytes "blink"    $'\033[5m' ab::color::blink
expect_bytes "inverse"  $'\033[7m' ab::color::inverse
expect_bytes "strike"   $'\033[9m' ab::color::strike
expect_bytes "ansi 1;31" $'\033[1;31m' ab::color::ansi "1;31"

expect_bytes "color256 208" $'\033[38;5;208m' ab::color::color256 208
expect_bytes "color256_bg 21" $'\033[48;5;21m' ab::color::color256_bg 21

expect_bytes "rgb truecolor"        $'\033[38;2;255;165;0m'  ab::color::rgb 255 165 0
expect_bytes "rgb truecolor 2"      $'\033[38;2;100;200;100m' ab::color::rgb 100 200 100
expect_bytes "rgb_bg truecolor"     $'\033[48;2;30;30;46m'   ab::color::rgb_bg 30 30 46
expect_bytes "hex #FF5500"          $'\033[38;2;255;85;0m'   ab::color::hex "#FF5500"
expect_bytes "hex without # identical" $'\033[38;2;255;85;0m' ab::color::hex "FF5500"
expect_bytes "hex_bg #1E1E2E"       $'\033[48;2;30;30;46m'   ab::color::hex_bg "#1E1E2E"

expect_bytes "paint red X"  $'\033[31mX\033[0m'        ab::color::paint red X
expect_bytes "wrap 41 HELLO" $'\033[41mHELLO\033[0m'   ab::color::wrap 41 HELLO
expect_bytes "wrap 1;4 U"   $'\033[1;4mU\033[0m'       ab::color::wrap "1;4" U

# gradient: per-character escape + char, trailing reset (pattern-matched,
# no fixed offsets — escape byte lengths differ per channel width)
_GRAD="$(ab::color::gradient "#FF0000" "#0000FF" "red-to-blue")"
expect "gradient escape count (11 chars)" 11 "$(printf '%s' "${_GRAD}" | grep -o $'\033\[38;2;[0-9;]*m' | wc -l | tr -d ' ')"
if [[ "${_GRAD}" == $'\033[38;2;255;0;0m'r* ]]; then ok; else bad "gradient char1" "ESC[38;2;255;0;0m r" "${_GRAD:0:16}"; fi
if [[ "${_GRAD}" == *$'\033[38;2;232;0;23m'e* ]]; then ok; else bad "gradient char2" "ESC[38;2;232;0;23m e" "not found"; fi
if [[ "${_GRAD}" == *$'\033[38;2;209;0;46m'd* ]]; then ok; else bad "gradient char3" "ESC[38;2;209;0;46m d" "not found"; fi
if [[ "${_GRAD}" == *$'\033[38;2;24;0;231m'e$'\033[0m' ]]; then ok; else bad "gradient last char" "ESC[38;2;24;0;231m e ESC[0m" "not found"; fi

# strip (works in any state)
expect "strip removes paint"  "error message" "$(ab::color::strip "$(ab::color::paint red "error message")")"
expect "strip removes codes"  "err" "$(ab::color::strip "$(printf '\033[31merr\033[0m')")"
expect "strip removes cursor codes" "x" "$(ab::color::strip "$(printf '\033[2J\033[Hx')")"

# ---------------------------------------------------------------------------
# 2. Depth-2 fallback (256-color cube approximation)
# ---------------------------------------------------------------------------
_AB_COLOR_ENABLED=1
_AB_COLOR_DEPTH=2
expect_bytes "rgb @d2 falls to cube 214" $'\033[38;5;214m' ab::color::rgb 255 165 0
expect_bytes "rgb @d2 falls to cube 71"  $'\033[38;5;71m'  ab::color::rgb 100 200 100
expect_bytes "rgb_bg @d2 falls to cube 16" $'\033[48;5;16m' ab::color::rgb_bg 30 30 46
expect_bytes "hex @d2 falls to cube 202" $'\033[38;5;202m' ab::color::hex "#FF5500"
expect_bytes "hex_bg @d2 falls to cube 16" $'\033[48;5;16m' ab::color::hex_bg "#1E1E2E"
expect_bytes "color256 works @d2" $'\033[38;5;208m' ab::color::color256 208

# Depth 1: 256/truecolor emitters go silent
_AB_COLOR_ENABLED=1
_AB_COLOR_DEPTH=1
expect_bytes "color256 @d1 empty" "" ab::color::color256 208
expect_bytes "rgb @d1 empty"      "" ab::color::rgb 255 165 0

# ---------------------------------------------------------------------------
# 4. Error gates (enabled) — verbatim warnings + rc=1
# ---------------------------------------------------------------------------
_AB_COLOR_ENABLED=1
_AB_COLOR_DEPTH=3
expect_err "color256 999"  "[color::color256] N out of range: 999 (expected 0-255)" ab::color::color256 999
expect_err "color256 abc"  "[color::color256] N out of range: abc (expected 0-255)" ab::color::color256 abc
expect_err "color256_bg 999" "[color::color256_bg] N out of range: 999 (expected 0-255)" ab::color::color256_bg 999
expect_err "rgb 300 0 0"   "[color::rgb] channel out of range: 300 (expected 0-255)" ab::color::rgb 300 0 0
expect_err "rgb usage"     "[color::rgb] usage: ab::color::rgb R G B (each 0-255)" ab::color::rgb 1 2
expect_err "rgb_bg 300 0 0" "[color::rgb_bg] channel out of range: 300 (expected 0-255)" ab::color::rgb_bg 300 0 0
expect_err "hex invalid"   "[color::hex] invalid hex color: zzzzzz (expected RRGGBB)" ab::color::hex "zzzzzz"
expect_err "hex_bg invalid" "[color::hex_bg] invalid hex color: 12345 (expected RRGGBB)" ab::color::hex_bg "#12345"
expect_err "gradient invalid hex" "[color::gradient] invalid hex color: FF00 / 0000FF (expected RRGGBB)" ab::color::gradient "#FF00" "#0000FF" x

# hex gate fires even when DISABLED (validation precedes the delegate)
ab::color::disable
expect_err "hex invalid while disabled (gate not enable-gated)" \
  "[color::hex] invalid hex color: zzzzzz (expected RRGGBB)" ab::color::hex "zzzzzz"

# ---------------------------------------------------------------------------
# 3. Degradation (disabled: what a pipe receives)
# ---------------------------------------------------------------------------
expect "paint degraded"   "X"            "$(ab::color::paint red X)"
expect "wrap degraded"    "HELLO"        "$(ab::color::wrap 41 HELLO)"
expect "gradient degraded" "red-to-blue" "$(ab::color::gradient "#FF0000" "#0000FF" "red-to-blue")"
expect_bytes "fg disabled empty"   "" ab::color::fg red
expect_bytes "bold disabled empty" "" ab::color::bold
expect_bytes "color256 disabled empty" "" ab::color::color256 208
expect_bytes "rgb disabled empty"      "" ab::color::rgb 255 165 0
expect_rc   "is_enabled rc=1 when disabled" 1 ab::color::is_enabled
expect_rc   "supported rc=1 when disabled" 1 ab::color::supported
expect      "depth still reports detected depth" "3" "$(ab::color::depth)"

# enable() re-detects: on a non-TTY it cannot force color on
ab::color::enable
expect_rc "enable on non-TTY cannot force (is_enabled rc=1)" 1 ab::color::is_enabled

# error gates are silent when disabled (enable gate runs first)
ab::color::disable
expect_bytes "color256 999 disabled -> silent rc=0" "" ab::color::color256 999

# strip still works when disabled
expect "strip works disabled" "err" "$(ab::color::strip "$(printf '\033[31merr\033[0m')")"

# ---------------------------------------------------------------------------
# 5. Theme system (direct calls — assoc state lives in THIS process)
# ---------------------------------------------------------------------------
ab::color::theme_load default
expect "theme default primary"   "cyan"    "$(ab::color::theme_get primary)"
expect "theme default secondary" "blue"    "$(ab::color::theme_get secondary)"
expect "theme default success"   "green"   "$(ab::color::theme_get success)"
expect "theme default warning"   "yellow"  "$(ab::color::theme_get warning)"
expect "theme default error"     "red"     "$(ab::color::theme_get error)"
expect "theme default info"      "bcyan"   "$(ab::color::theme_get info)"
expect "theme default muted"     "gray"    "$(ab::color::theme_get muted)"
expect "theme default highlight" "byellow" "$(ab::color::theme_get highlight)"

ab::color::theme_load solarized
expect "solarized primary"   "blue"     "$(ab::color::theme_get primary)"
expect "solarized secondary" "cyan"     "$(ab::color::theme_get secondary)"
expect "solarized info"      "bblue"    "$(ab::color::theme_get info)"
expect "solarized highlight" "bmagenta" "$(ab::color::theme_get highlight)"

expect "theme_list" "default
solarized" "$(ab::color::theme_list)"

expect_err "theme_load unknown" "[color] WARN: unknown theme: nope" ab::color::theme_load nope

ab::color::theme_set primary magenta
expect "theme_set override" "magenta" "$(ab::color::theme_get primary)"
ab::color::theme_set branch bcyan
expect "theme_set custom role" "bcyan" "$(ab::color::theme_get branch)"
ab::color::theme_load default   # restore default theme for any later reader

# palette line count (26: 2 header + 16-grid + header + 18 cube + header + 4 gray… = captured)
expect "palette line count" "26" "$(ab::color::palette | wc -l | tr -d ' ')"

# ---------------------------------------------------------------------------
echo
printf 'verify_color_doc: %d passed, %d failed\n' "${PASSED}" "${FAILED}"
[[ "${FAILED}" -eq 0 ]] || exit 1
exit 0
