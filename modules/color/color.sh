#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: color — Color & Theme Management System
# =============================================================================
# Supports: standard 16 ANSI colors, 256-color, TrueColor (RGB/hex),
# theme management, color detection, color-safe wrappers.
# All output functions check color availability and auto-degrade.
# =============================================================================

[[ -n "${_AB_MOD_COLOR_LOADED:-}" ]] && return 0
readonly _AB_MOD_COLOR_LOADED=1

# ---------------------------------------------------------------------------
# Color state
# ---------------------------------------------------------------------------
_AB_COLOR_ENABLED=1
_AB_COLOR_DEPTH=0 # 0=none, 1=16, 2=256, 3=truecolor

# Detect color support at load time
_ab_color_detect_depth() {
  [[ "${NO_COLOR:-}" != "" ]] && {
    _AB_COLOR_ENABLED=0
    return
  }
  [[ "${TERM:-}" == "dumb" ]] && {
    _AB_COLOR_ENABLED=0
    return
  }
  [[ ! -t 1 ]] && {
    _AB_COLOR_ENABLED=0
    return
  }

  if [[ "${COLORTERM:-}" == "truecolor" || "${COLORTERM:-}" == "24bit" ]]; then
    _AB_COLOR_DEPTH=3
  elif [[ "${TERM:-}" == *"256color"* || "${COLORTERM:-}" == *"256"* ]]; then
    _AB_COLOR_DEPTH=2
  elif [[ -n "${TERM:-}" ]]; then
    _AB_COLOR_DEPTH=1
  fi
  _AB_COLOR_ENABLED=1
}
_ab_color_detect_depth

# ---------------------------------------------------------------------------
# Control
# ---------------------------------------------------------------------------
ab::color::enable() {
  _AB_COLOR_ENABLED=1
  _ab_color_detect_depth
}
ab::color::disable() { _AB_COLOR_ENABLED=0; }
ab::color::is_enabled() { [[ "${_AB_COLOR_ENABLED}" == "1" ]]; }
ab::color::depth() { printf '%d' "${_AB_COLOR_DEPTH}"; }

ab::color::supported() {
  [[ "${_AB_COLOR_ENABLED}" == "1" ]] && ((_AB_COLOR_DEPTH >= 1))
}

# ---------------------------------------------------------------------------
# Core ANSI code builders
# ---------------------------------------------------------------------------

# ab::color::ansi CODE — raw ANSI escape (e.g. "1;32")
ab::color::ansi() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  printf '\033[%sm' "$1"
}

ab::color::reset() { ab::color::ansi "0"; }
ab::color::bold() { ab::color::ansi "1"; }
ab::color::dim() { ab::color::ansi "2"; }
ab::color::italic() { ab::color::ansi "3"; }
ab::color::underline() { ab::color::ansi "4"; }
ab::color::blink() { ab::color::ansi "5"; }
ab::color::inverse() { ab::color::ansi "7"; }
ab::color::strike() { ab::color::ansi "9"; }

# Standard 16 foreground colors
ab::color::fg() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  local color="$1"
  case "${color}" in
    black) ab::color::ansi "30" ;;
    red) ab::color::ansi "31" ;;
    green) ab::color::ansi "32" ;;
    yellow) ab::color::ansi "33" ;;
    blue) ab::color::ansi "34" ;;
    magenta) ab::color::ansi "35" ;;
    cyan) ab::color::ansi "36" ;;
    white) ab::color::ansi "37" ;;
    bblack | gray | grey) ab::color::ansi "90" ;;
    bred) ab::color::ansi "91" ;;
    bgreen) ab::color::ansi "92" ;;
    byellow) ab::color::ansi "93" ;;
    bblue) ab::color::ansi "94" ;;
    bmagenta) ab::color::ansi "95" ;;
    bcyan) ab::color::ansi "96" ;;
    bwhite) ab::color::ansi "97" ;;
    *) ab::color::ansi "37" ;;
  esac
}

# Standard 16 background colors
ab::color::bg() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  local color="$1"
  case "${color}" in
    black) ab::color::ansi "40" ;;
    red) ab::color::ansi "41" ;;
    green) ab::color::ansi "42" ;;
    yellow) ab::color::ansi "43" ;;
    blue) ab::color::ansi "44" ;;
    magenta) ab::color::ansi "45" ;;
    cyan) ab::color::ansi "46" ;;
    white) ab::color::ansi "47" ;;
    bblack | gray | grey) ab::color::ansi "100" ;;
    bred) ab::color::ansi "101" ;;
    bgreen) ab::color::ansi "102" ;;
    byellow) ab::color::ansi "103" ;;
    bblue) ab::color::ansi "104" ;;
    bmagenta) ab::color::ansi "105" ;;
    bcyan) ab::color::ansi "106" ;;
    bwhite) ab::color::ansi "107" ;;
  esac
}

# ---------------------------------------------------------------------------
# 256-color support
# ab::color::color256 N — foreground color 0-255
# ab::color::color256_bg N — background color 0-255
# ---------------------------------------------------------------------------
ab::color::color256() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  ((_AB_COLOR_DEPTH < 2)) && return 0
  if [[ ! "${1:-}" =~ ^[0-9]{1,3}$ ]] || (( ${1} > 255 )); then
    printf '[color::color256] N out of range: %s (expected 0-255)\n' "${1:-}" >&2
    return 1
  fi
  printf '\033[38;5;%dm' "$1"
}

ab::color::color256_bg() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  ((_AB_COLOR_DEPTH < 2)) && return 0
  if [[ ! "${1:-}" =~ ^[0-9]{1,3}$ ]] || (( ${1} > 255 )); then
    printf '[color::color256_bg] N out of range: %s (expected 0-255)\n' "${1:-}" >&2
    return 1
  fi
  printf '\033[48;5;%dm' "$1"
}

# ---------------------------------------------------------------------------
# TrueColor (24-bit) RGB
# ab::color::rgb R G B — foreground
# ab::color::rgb_bg R G B — background
# ---------------------------------------------------------------------------
ab::color::rgb() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  if (( $# < 3 )); then
    printf '[color::rgb] usage: ab::color::rgb R G B (each 0-255)\n' >&2
    return 1
  fi
  local _v
  for _v in "$1" "$2" "$3"; do
    if [[ ! "${_v}" =~ ^[0-9]{1,3}$ ]] || (( _v > 255 )); then
      printf '[color::rgb] channel out of range: %s (expected 0-255)\n' "${_v}" >&2
      return 1
    fi
  done
  ((_AB_COLOR_DEPTH < 3)) && {
    # Fallback to closest 256 color
    ab::color::color256 "$(ab::color::_rgb_to_256 "$1" "$2" "$3")"
    return
  }
  printf '\033[38;2;%d;%d;%dm' "$1" "$2" "$3"
}

ab::color::rgb_bg() {
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && return 0
  if (( $# < 3 )); then
    printf '[color::rgb_bg] usage: ab::color::rgb_bg R G B (each 0-255)\n' >&2
    return 1
  fi
  local _v
  for _v in "$1" "$2" "$3"; do
    if [[ ! "${_v}" =~ ^[0-9]{1,3}$ ]] || (( _v > 255 )); then
      printf '[color::rgb_bg] channel out of range: %s (expected 0-255)\n' "${_v}" >&2
      return 1
    fi
  done
  ((_AB_COLOR_DEPTH < 3)) && {
    ab::color::color256_bg "$(ab::color::_rgb_to_256 "$1" "$2" "$3")"
    return
  }
  printf '\033[48;2;%d;%d;%dm' "$1" "$2" "$3"
}

# ---------------------------------------------------------------------------
# Hex color support (#RRGGBB or RRGGBB)
# ab::color::hex "#FF5500" — foreground
# ab::color::hex_bg "#FF5500" — background
# ---------------------------------------------------------------------------
ab::color::hex() {
  local hex="${1#\#}"
  # Gate BEFORE arithmetic: `16#zz` is a hard arithmetic error that kills the
  # caller under `set -e` (batch-6 canary). Input domain: exactly six hex
  # digits, optional leading '#'.
  if [[ ! "${hex}" =~ ^[0-9A-Fa-f]{6}$ ]]; then
    printf '[color::hex] invalid hex color: %s (expected RRGGBB)\n' "${hex}" >&2
    return 1
  fi
  local r=$((16#${hex:0:2}))
  local g=$((16#${hex:2:2}))
  local b=$((16#${hex:4:2}))
  ab::color::rgb "${r}" "${g}" "${b}"
}

ab::color::hex_bg() {
  local hex="${1#\#}"
  # Gate BEFORE arithmetic: same 16# abort class as hex() above.
  if [[ ! "${hex}" =~ ^[0-9A-Fa-f]{6}$ ]]; then
    printf '[color::hex_bg] invalid hex color: %s (expected RRGGBB)\n' "${hex}" >&2
    return 1
  fi
  local r=$((16#${hex:0:2}))
  local g=$((16#${hex:2:2}))
  local b=$((16#${hex:4:2}))
  ab::color::rgb_bg "${r}" "${g}" "${b}"
}

# Approximate RGB to xterm-256 color cube
ab::color::_rgb_to_256() {
  local r="$1" g="$2" b="$3"
  # Simple approximation using 6x6x6 color cube (indices 16-231)
  local ri=$((r * 5 / 255))
  local gi=$((g * 5 / 255))
  local bi=$((b * 5 / 255))
  printf '%d' $((16 + 36 * ri + 6 * gi + bi))
}

# ---------------------------------------------------------------------------
# ab::color::strip STR — remove all ANSI codes from string
# ---------------------------------------------------------------------------
ab::color::strip() {
  local str="$1"
  printf '%s' "${str}" | sed $'s/\033\[[0-9;]*[mKHFABCDGJsuhl]//g' 2>/dev/null || printf '%s' "${str}"
}

# ---------------------------------------------------------------------------
# ab::color::wrap COLOR_CODE STR — wrap string in color code + reset
# ab::color::paint COLOR_NAME STR — wrap with named color
# ---------------------------------------------------------------------------
ab::color::wrap() {
  local code="$1" str="$2"
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && {
    printf '%s' "${str}"
    return
  }
  printf '\033[%sm%s\033[0m' "${code}" "${str}"
}

ab::color::paint() {
  local color="$1" str="$2"
  [[ "${_AB_COLOR_ENABLED}" != "1" ]] && {
    printf '%s' "${str}"
    return
  }
  printf '%s%s%s' "$(ab::color::fg "${color}")" "${str}" "$(ab::color::reset)"
}

# ---------------------------------------------------------------------------
# Theme system
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_COLOR_THEME

# Built-in theme: default
_ab_color_theme_load_default() {
  ab::compat::assoc_set _AB_COLOR_THEME "primary" "cyan"
  ab::compat::assoc_set _AB_COLOR_THEME "secondary" "blue"
  ab::compat::assoc_set _AB_COLOR_THEME "success" "green"
  ab::compat::assoc_set _AB_COLOR_THEME "warning" "yellow"
  ab::compat::assoc_set _AB_COLOR_THEME "error" "red"
  ab::compat::assoc_set _AB_COLOR_THEME "info" "bcyan"
  ab::compat::assoc_set _AB_COLOR_THEME "muted" "gray"
  ab::compat::assoc_set _AB_COLOR_THEME "highlight" "byellow"
}
_ab_color_theme_load_default

# Built-in theme: solarized
_ab_color_theme_solarized() {
  ab::compat::assoc_set _AB_COLOR_THEME "primary" "blue"
  ab::compat::assoc_set _AB_COLOR_THEME "secondary" "cyan"
  ab::compat::assoc_set _AB_COLOR_THEME "success" "green"
  ab::compat::assoc_set _AB_COLOR_THEME "warning" "yellow"
  ab::compat::assoc_set _AB_COLOR_THEME "error" "red"
  ab::compat::assoc_set _AB_COLOR_THEME "info" "bblue"
  ab::compat::assoc_set _AB_COLOR_THEME "muted" "gray"
  ab::compat::assoc_set _AB_COLOR_THEME "highlight" "bmagenta"
}

ab::color::theme_get() {
  local role="$1"
  ab::compat::assoc_get _AB_COLOR_THEME "${role}"
}

ab::color::theme_set() {
  local role="$1" color="$2"
  ab::compat::assoc_set _AB_COLOR_THEME "${role}" "${color}"
}

ab::color::theme_load() {
  local theme="${1:-default}"
  case "${theme}" in
    default) _ab_color_theme_load_default ;;
    solarized) _ab_color_theme_solarized ;;
    *)
      printf '[color] WARN: unknown theme: %s\n' "${theme}" >&2
      return 1
      ;;
  esac
}

ab::color::theme_list() {
  printf 'default\nsolarized\n'
}

# ---------------------------------------------------------------------------
# ab::color::gradient START_COLOR END_COLOR TEXT
# Applies a gradient across the text characters (truecolor only)
# ---------------------------------------------------------------------------
ab::color::gradient() {
  local start_hex="${1#\#}" end_hex="${2#\#}" text="$3"
  [[ "${_AB_COLOR_ENABLED}" != "1" || "${_AB_COLOR_DEPTH}" -lt 3 ]] && {
    printf '%s' "${text}"
    return
  }
  # Gate BEFORE arithmetic: invalid hex kills the caller under `set -e`
  # through the same 16# abort class as hex()/hex_bg() (batch-6 canary).
  if [[ ! "${start_hex}" =~ ^[0-9A-Fa-f]{6}$ ]] || [[ ! "${end_hex}" =~ ^[0-9A-Fa-f]{6}$ ]]; then
    printf '[color::gradient] invalid hex color: %s / %s (expected RRGGBB)\n' "${start_hex}" "${end_hex}" >&2
    return 1
  fi
  local r1=$((16#${start_hex:0:2}))
  local g1=$((16#${start_hex:2:2}))
  local b1=$((16#${start_hex:4:2}))
  local r2=$((16#${end_hex:0:2}))
  local g2=$((16#${end_hex:2:2}))
  local b2=$((16#${end_hex:4:2}))
  local len="${#text}"
  ((len == 0)) && return
  local i
  for ((i = 0; i < len; i++)); do
    local r=$((r1 + (r2 - r1) * i / len))
    local g=$((g1 + (g2 - g1) * i / len))
    local b=$((b1 + (b2 - b1) * i / len))
    printf '\033[38;2;%d;%d;%dm%s' "${r}" "${g}" "${b}" "${text:$i:1}"
  done
  printf '\033[0m'
}

# ---------------------------------------------------------------------------
# ab::color::palette — show all 256 colors
# ---------------------------------------------------------------------------
ab::color::palette() {
  printf 'Standard 16:\n'
  local i
  for ((i = 0; i < 16; i++)); do
    printf '\033[38;5;%dm  %3d  \033[0m' "${i}" "${i}"
    (((i + 1) % 8 == 0)) && printf '\n'
  done

  printf '\n256-color cube:\n'
  for ((i = 16; i < 232; i++)); do
    printf '\033[38;5;%dm  %3d  \033[0m' "${i}" "${i}"
    (((i - 16 + 1) % 12 == 0)) && printf '\n'
  done

  printf '\nGrayscale:\n'
  for ((i = 232; i < 256; i++)); do
    printf '\033[38;5;%dm  %3d  \033[0m' "${i}" "${i}"
  done
  printf '\n'
}
