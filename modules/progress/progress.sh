#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: progress — Terminal Progress Bars
# =============================================================================
# Renders animated, configurable progress bars for terminal UIs.
# Supports: percentage bars, byte transfer bars, step counters, ETA display.
# Zero external dependencies — pure shell rendering.
#
# Quick start:
#   ab::import progress
#   ab::progress::create "dl" 100 "Downloading"
#   for i in $(seq 1 100); do
#     ab::progress::update "dl" "${i}"
#     sleep 0.05
#   done
#   ab::progress::done "dl"
# =============================================================================

[[ -n "${_AB_MOD_PROGRESS_LOADED:-}" ]] && return 0
readonly _AB_MOD_PROGRESS_LOADED=1

# ---------------------------------------------------------------------------
# Global defaults
# ---------------------------------------------------------------------------
_AB_PROG_DEFAULT_WIDTH=40
_AB_PROG_DEFAULT_STYLE="blocks"

# Named tracker state
ab::compat::declare_assoc _AB_PROG_TOTAL    # id → total
ab::compat::declare_assoc _AB_PROG_CURRENT  # id → current value
ab::compat::declare_assoc _AB_PROG_LABELS   # id → label
ab::compat::declare_assoc _AB_PROG_START_TS # id → start epoch (for ETA)
ab::compat::declare_assoc _AB_PROG_WIDTH    # id → bar width
ab::compat::declare_assoc _AB_PROG_STATUS   # id → active|done|fail

# Built-in bar characters: [filled, empty, left_cap, right_cap]
declare -gA _AB_PROG_STYLES
_AB_PROG_STYLES=(
  [blocks]="█ ░ [ ]"
  [hash]="# - [ ]"
  [equals]="= - [ ]"
  [arrow]="= > - [ ]"
  [slim]="─ · ╞ ╡"
  [round]="● ○ ( )"
)

# ---------------------------------------------------------------------------
# ab::progress::set_width WIDTH
# Set default bar width for all new trackers.
# ---------------------------------------------------------------------------
ab::progress::set_width() {
  _AB_PROG_DEFAULT_WIDTH="${1:-40}"
}

# ---------------------------------------------------------------------------
# ab::progress::set_style STYLE
# ---------------------------------------------------------------------------
ab::progress::set_style() {
  if [[ -v "_AB_PROG_STYLES[$1]" ]]; then
    _AB_PROG_DEFAULT_STYLE="$1"
  else
    printf '[progress] WARN: unknown style: %s\n' "$1" >&2
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::bar VALUE MAX [WIDTH] [STYLE]
# Render a single progress bar string (no state tracking).
# Prints the bar to stdout.
# ---------------------------------------------------------------------------
ab::progress::bar() {
  local value="${1:-0}"
  local max="${2:-100}"
  local width="${3:-${_AB_PROG_DEFAULT_WIDTH}}"
  local style="${4:-${_AB_PROG_DEFAULT_STYLE}}"

  # Clamp value
  if ((value < 0)); then
    value=0
  fi
  if ((max < 1)); then
    max=1
  fi
  if ((value > max)); then
    value="${max}"
  fi

  local pct=$(((value * 100) / max))
  local filled=$(((value * width) / max))
  local empty=$((width - filled))

  local style_str="${_AB_PROG_STYLES[${style}]:-${_AB_PROG_STYLES[blocks]}}"
  local fill_char="${style_str%% *}"
  local rest="${style_str#* }"
  local empty_char="${rest%% *}"
  rest="${rest#* }"
  local left_cap="${rest%% *}"
  rest="${rest#* }"
  local right_cap="${rest%% *}"

  local bar=""
  local i
  for ((i = 0; i < filled; i++)); do bar+="${fill_char}"; done
  for ((i = 0; i < empty; i++)); do bar+="${empty_char}"; done

  printf '%s%s%s %3d%%' "${left_cap}" "${bar}" "${right_cap}" "${pct}"
}

# ---------------------------------------------------------------------------
# ab::progress::create TRACKER_ID TOTAL [LABEL] [WIDTH]
# Create a named progress tracker.
# ---------------------------------------------------------------------------
ab::progress::create() {
  local id="$1" total="${2:-100}" label="${3:-}" width="${4:-${_AB_PROG_DEFAULT_WIDTH}}"

  ab::compat::assoc_set _AB_PROG_TOTAL "${id}" "${total}"
  ab::compat::assoc_set _AB_PROG_CURRENT "${id}" "0"
  ab::compat::assoc_set _AB_PROG_LABELS "${id}" "${label}"
  ab::compat::assoc_set _AB_PROG_WIDTH "${id}" "${width}"
  ab::compat::assoc_set _AB_PROG_STATUS "${id}" "active"

  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    ab::compat::assoc_set _AB_PROG_START_TS "${id}" "${EPOCHSECONDS}"
  else
    ab::compat::assoc_set _AB_PROG_START_TS "${id}" "$(date +%s 2>/dev/null || printf '0')"
  fi

  # Print initial bar (only on TTY)
  if [[ -t 2 ]]; then
    _ab_prog_render "${id}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: render one tracker line in-place
# ---------------------------------------------------------------------------
_ab_prog_render() {
  local id="$1" final_flag="${2:-0}"
  local current total label width

  current="$(ab::compat::assoc_get _AB_PROG_CURRENT "${id}")"
  total="$(ab::compat::assoc_get _AB_PROG_TOTAL "${id}")"
  label="$(ab::compat::assoc_get _AB_PROG_LABELS "${id}")"
  width="$(ab::compat::assoc_get _AB_PROG_WIDTH "${id}")"

  local bar
  bar="$(ab::progress::bar "${current}" "${total}" "${width}")"

  local pct=$(((current * 100) / (total > 0 ? total : 1)))
  local status
  status="$(ab::compat::assoc_get _AB_PROG_STATUS "${id}")"

  local status_color="\033[0;36m"
  local status_sym="▶"
  case "${status}" in
    done)
      status_color="\033[0;32m"
      status_sym="✔"
      ;;
    fail)
      status_color="\033[0;31m"
      status_sym="✖"
      ;;
  esac

  local eta_str=""
  if [[ "${pct}" -gt 0 && "${pct}" -lt 100 ]]; then
    local now start elapsed
    if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
      now="${EPOCHSECONDS}"
    else
      now="$(date +%s 2>/dev/null || printf '0')"
    fi
    start="$(ab::compat::assoc_get _AB_PROG_START_TS "${id}")"
    elapsed=$((now - start))
    if ((elapsed > 0)); then
      local eta=$(((elapsed * (100 - pct)) / pct))
      eta_str="  ETA ${eta}s"
    fi
  fi

  local erase="\033[2K\r"
  if [[ "${final_flag}" == "1" ]]; then
    printf "${erase}${status_color}%s\033[0m  " "${status_sym}" >&2
    [[ -n "${label}" ]] && printf '%s  ' "${label}" >&2
    printf '%s\n' "${bar}" >&2
  else
    printf "${erase}\033[0;36m%s\033[0m  " "▶" >&2
    [[ -n "${label}" ]] && printf '%s  ' "${label}" >&2
    printf '%s%s' "${bar}" "${eta_str}" >&2
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::update TRACKER_ID VALUE
# Set the current value and redraw.
# ---------------------------------------------------------------------------
ab::progress::update() {
  local id="$1" value="$2"
  local total
  total="$(ab::compat::assoc_get _AB_PROG_TOTAL "${id}")"
  if ((value > total)); then
    value="${total}"
  fi
  if ((value < 0)); then
    value=0
  fi

  ab::compat::assoc_set _AB_PROG_CURRENT "${id}" "${value}"

  if [[ -t 2 ]]; then
    _ab_prog_render "${id}"
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::increment TRACKER_ID [AMOUNT]
# Increment current value by AMOUNT (default: 1).
# ---------------------------------------------------------------------------
ab::progress::increment() {
  local id="$1" amount="${2:-1}"
  local current
  current="$(ab::compat::assoc_get _AB_PROG_CURRENT "${id}")"
  ab::progress::update "${id}" $((current + amount))
}

# ---------------------------------------------------------------------------
# ab::progress::set_label TRACKER_ID LABEL
# Update the label of a tracker without changing its value.
# ---------------------------------------------------------------------------
ab::progress::set_label() {
  local id="$1" label="$2"
  ab::compat::assoc_set _AB_PROG_LABELS "${id}" "${label}"
  if [[ -t 2 ]]; then
    _ab_prog_render "${id}"
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::done TRACKER_ID [LABEL]
# Mark tracker as complete at 100%.
# ---------------------------------------------------------------------------
ab::progress::done() {
  local id="$1" label="${2:-}"
  local total
  total="$(ab::compat::assoc_get _AB_PROG_TOTAL "${id}")"
  [[ -n "${label}" ]] && ab::compat::assoc_set _AB_PROG_LABELS "${id}" "${label}"
  ab::compat::assoc_set _AB_PROG_CURRENT "${id}" "${total}"
  ab::compat::assoc_set _AB_PROG_STATUS "${id}" "done"
  if [[ -t 2 ]]; then
    _ab_prog_render "${id}" 1
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::fail TRACKER_ID [LABEL]
# Mark tracker as failed.
# ---------------------------------------------------------------------------
ab::progress::fail() {
  local id="$1" label="${2:-}"
  [[ -n "${label}" ]] && ab::compat::assoc_set _AB_PROG_LABELS "${id}" "${label}"
  ab::compat::assoc_set _AB_PROG_STATUS "${id}" "fail"
  if [[ -t 2 ]]; then
    _ab_prog_render "${id}" 1
  fi
}

# ---------------------------------------------------------------------------
# ab::progress::clear TRACKER_ID
# Erase the tracker line from terminal and remove state.
# ---------------------------------------------------------------------------
ab::progress::clear() {
  local id="$1"
  printf '\033[2K\r' >&2
  ab::compat::assoc_unset _AB_PROG_TOTAL "${id}"
  ab::compat::assoc_unset _AB_PROG_CURRENT "${id}"
  ab::compat::assoc_unset _AB_PROG_LABELS "${id}"
  ab::compat::assoc_unset _AB_PROG_WIDTH "${id}"
  ab::compat::assoc_unset _AB_PROG_STATUS "${id}"
  ab::compat::assoc_unset _AB_PROG_START_TS "${id}"
}

# ---------------------------------------------------------------------------
# ab::progress::bytes CURRENT_BYTES TOTAL_BYTES [WIDTH]
# Specialized bar for byte transfer (shows human-readable sizes).
# ---------------------------------------------------------------------------
ab::progress::bytes() {
  local current="$1" total="$2" width="${3:-${_AB_PROG_DEFAULT_WIDTH}}"

  _ab_prog_fmt_bytes() {
    local n="$1"
    if ((n >= 1073741824)); then
      printf '%d.%dGB' $((n / 1073741824)) $(((n % 1073741824) / 107374182))
    elif ((n >= 1048576)); then
      printf '%d.%dMB' $((n / 1048576)) $(((n % 1048576) / 104858))
    elif ((n >= 1024)); then
      printf '%d.%dKB' $((n / 1024)) $(((n % 1024) / 103))
    else
      printf '%dB' "${n}"
    fi
  }

  local bar
  bar="$(ab::progress::bar "${current}" "${total}" "${width}")"
  local cur_str total_str
  cur_str="$(_ab_prog_fmt_bytes "${current}")"
  total_str="$(_ab_prog_fmt_bytes "${total}")"
  printf '%s  %s / %s' "${bar}" "${cur_str}" "${total_str}"
}

# ---------------------------------------------------------------------------
# ab::progress::steps CURRENT TOTAL [LABEL]
# Simple step counter display: [3/10] Label
# ---------------------------------------------------------------------------
ab::progress::steps() {
  local current="$1" total="$2" label="${3:-}"
  local bar
  bar="$(ab::progress::bar "${current}" "${total}" 20)"
  printf '[%d/%d] %s  %s' "${current}" "${total}" "${bar}" "${label}"
}
