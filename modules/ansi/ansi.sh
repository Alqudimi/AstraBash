#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: ansi — Terminal ANSI Escape Sequences
# =============================================================================
# Low-level terminal control: cursor movement, screen manipulation,
# text attributes, and 8/256/24-bit color support.
#
# All functions are TTY-aware: they emit empty strings when not on a terminal
# unless AB_ANSI_FORCE=1 is set.
#
# Quick start:
#   ab::import ansi
#   ab::ansi::cursor_pos 10 20
#   printf '%s%s%s\n' "$(ab::ansi::bold)" "Hello" "$(ab::ansi::reset)"
#   printf '%s%s%s\n' "$(ab::ansi::fg_rgb 255 100 0)" "Orange" "$(ab::ansi::reset)"
# =============================================================================

[[ -n "${_AB_MOD_ANSI_LOADED:-}" ]] && return 0
readonly _AB_MOD_ANSI_LOADED=1

# Force ANSI output even when not on a TTY.
# Unset-safe by contract: every read below uses "${AB_ANSI_FORCE:-0}" so that
# callers who run `unset AB_ANSI_FORCE` after import keep working under `set -u`
# (fixed 2.3.21 — an unset value used to abort the functions with
# "AB_ANSI_FORCE: unbound variable").
AB_ANSI_FORCE="${AB_ANSI_FORCE:-0}"

# ---------------------------------------------------------------------------
# Internal: emit an escape sequence only if on TTY or forced
# ---------------------------------------------------------------------------
_ab_ansi_emit() {
  # "${AB_ANSI_FORCE:-0}" (not "${AB_ANSI_FORCE}") — must survive `unset` under set -u.
  if [[ "${AB_ANSI_FORCE:-0}" == "1" || -t 1 ]]; then
    printf '%b' "$1"
  fi
}

# ---------------------------------------------------------------------------
# ab::ansi::supports_color
# Returns 0 if the terminal supports color, 1 otherwise.
# ---------------------------------------------------------------------------
ab::ansi::supports_color() {
  # "${AB_ANSI_FORCE:-0}" (not "${AB_ANSI_FORCE}") — must survive `unset` under set -u.
  [[ "${AB_ANSI_FORCE:-0}" == "1" ]] && return 0
  [[ -t 1 ]] || return 1
  [[ "${TERM:-}" != "dumb" ]] || return 1
  return 0
}

# ---------------------------------------------------------------------------
# ab::ansi::color_depth
# Returns: 0 (none), 8 (basic), 256, or 16777216 (truecolor)
# ---------------------------------------------------------------------------
ab::ansi::color_depth() {
  # "${AB_ANSI_FORCE:-0}" (not "${AB_ANSI_FORCE}") — must survive `unset` under set -u.
  if [[ ! -t 1 && "${AB_ANSI_FORCE:-0}" != "1" ]]; then
    printf '0'
    return
  fi
  # Check for truecolor support
  if [[ "${COLORTERM:-}" =~ (truecolor|24bit) ]]; then
    printf '16777216'
    return
  fi
  # Check TERM_PROGRAM
  case "${TERM_PROGRAM:-}" in
    iTerm.app | Hyper | vscode)
      printf '16777216'
      return
      ;;
  esac
  # Check TERM for 256color
  if [[ "${TERM:-}" =~ 256color ]]; then
    printf '256'
    return
  fi
  printf '8'
}

# ---------------------------------------------------------------------------
# Cursor movement
# ---------------------------------------------------------------------------

ab::ansi::cursor_up() { _ab_ansi_emit "\033[${1:-1}A"; }
ab::ansi::cursor_down() { _ab_ansi_emit "\033[${1:-1}B"; }
ab::ansi::cursor_right() { _ab_ansi_emit "\033[${1:-1}C"; }
ab::ansi::cursor_left() { _ab_ansi_emit "\033[${1:-1}D"; }

# Move cursor to absolute position (row, col — 1-indexed)
ab::ansi::cursor_pos() {
  local row="${1:-1}" col="${2:-1}"
  _ab_ansi_emit "\033[${row};${col}H"
}

ab::ansi::cursor_save() { _ab_ansi_emit "\033[s"; }
ab::ansi::cursor_restore() { _ab_ansi_emit "\033[u"; }
ab::ansi::cursor_hide() { _ab_ansi_emit "\033[?25l"; }
ab::ansi::cursor_show() { _ab_ansi_emit "\033[?25h"; }

# ---------------------------------------------------------------------------
# Screen / line erase
# ---------------------------------------------------------------------------

# Erase entire line (cursor stays)
ab::ansi::erase_line() { _ab_ansi_emit "\033[2K\r"; }

# Erase from cursor to end of line
ab::ansi::erase_to_eol() { _ab_ansi_emit "\033[K"; }

# Erase entire screen and move cursor to top-left
ab::ansi::erase_screen() { _ab_ansi_emit "\033[2J\033[H"; }

# Scroll terminal up / down N lines
ab::ansi::scroll_up() { _ab_ansi_emit "\033[${1:-1}S"; }
ab::ansi::scroll_down() { _ab_ansi_emit "\033[${1:-1}T"; }

# ---------------------------------------------------------------------------
# Text attributes (return string, not side-effect print)
# ---------------------------------------------------------------------------

ab::ansi::reset() { printf '\033[0m'; }
ab::ansi::bold() { printf '\033[1m'; }
ab::ansi::dim() { printf '\033[2m'; }
ab::ansi::italic() { printf '\033[3m'; }
ab::ansi::underline() { printf '\033[4m'; }
ab::ansi::blink() { printf '\033[5m'; }
ab::ansi::inverse() { printf '\033[7m'; }

# ---------------------------------------------------------------------------
# 8-color foreground / background (named)
# Color names: black red green yellow blue magenta cyan white
# Bright variants: bright_black bright_red ...
# ---------------------------------------------------------------------------

declare -gA _AB_ANSI_FG_CODES
_AB_ANSI_FG_CODES=(
  [black]=30 [red]=31 [green]=32 [yellow]=33
  [blue]=34 [magenta]=35 [cyan]=36 [white]=37
  [bright_black]=90 [bright_red]=91 [bright_green]=92 [bright_yellow]=93
  [bright_blue]=94 [bright_magenta]=95 [bright_cyan]=96 [bright_white]=97
  [default]=39
)

declare -gA _AB_ANSI_BG_CODES
_AB_ANSI_BG_CODES=(
  [black]=40 [red]=41 [green]=42 [yellow]=43
  [blue]=44 [magenta]=45 [cyan]=46 [white]=47
  [bright_black]=100 [bright_red]=101 [bright_green]=102 [bright_yellow]=103
  [bright_blue]=104 [bright_magenta]=105 [bright_cyan]=106 [bright_white]=107
  [default]=49
)

ab::ansi::fg() {
  local color="${1:-default}"
  local code="${_AB_ANSI_FG_CODES[${color,,}]:-39}"
  printf '\033[%sm' "${code}"
}

ab::ansi::bg() {
  local color="${1:-default}"
  local code="${_AB_ANSI_BG_CODES[${color,,}]:-49}"
  printf '\033[%sm' "${code}"
}

# ---------------------------------------------------------------------------
# 256-color support (0-255)
# ---------------------------------------------------------------------------

ab::ansi::fg256() {
  local n="${1:-15}"
  printf '\033[38;5;%dm' "${n}"
}

ab::ansi::bg256() {
  local n="${1:-0}"
  printf '\033[48;5;%dm' "${n}"
}

# ---------------------------------------------------------------------------
# True color (24-bit RGB)
# ---------------------------------------------------------------------------

ab::ansi::fg_rgb() {
  local r="${1:-255}" g="${2:-255}" b="${3:-255}"
  printf '\033[38;2;%d;%d;%dm' "${r}" "${g}" "${b}"
}

ab::ansi::bg_rgb() {
  local r="${1:-0}" g="${2:-0}" b="${3:-0}"
  printf '\033[48;2;%d;%d;%dm' "${r}" "${g}" "${b}"
}

# ---------------------------------------------------------------------------
# ab::ansi::strip STRING
# Remove all ANSI escape sequences from a string.
# Uses sed for portability.
# ---------------------------------------------------------------------------
ab::ansi::strip() {
  printf '%s' "$1" | sed 's/\x1b\[[0-9;]*[mGKHFJABCDsuhl]//g' 2>/dev/null
}
