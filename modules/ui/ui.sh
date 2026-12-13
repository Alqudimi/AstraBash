#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: ui — Terminal UI System
# =============================================================================
# ANSI-aware terminal UI: colors, tables, progress, spinners, dialogs.
# Gracefully degrades when stdout is not a TTY (no color, no escape codes).
#
# set -e safe: all conditional expressions end with || true where needed,
# and (( n++ )) is replaced with n=$(( n + 1 )) to avoid exit-on-zero.
# =============================================================================

[[ -n "${_AB_MOD_UI_LOADED:-}" ]] && return 0
readonly _AB_MOD_UI_LOADED=1

# ---------------------------------------------------------------------------
# TTY detection and color support
# ---------------------------------------------------------------------------
_AB_UI_COLOR=0
_AB_UI_UNICODE=1
[[ -t 1 ]] && _AB_UI_COLOR=1 || true

ab::ui::supports_color() { [[ "${_AB_UI_COLOR}" == "1" ]]; }

# Internal: strict shell-identifier gate for array-name arguments.
# These names are interpolated into eval strings — any other shape could
# only abort with a cryptic "bad substitution" (kills callers under set -e)
# or re-parse as shell syntax. Same contract as ab::queue::to_array.
_ab_ui_safe_name() {
  [[ "${1}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]
}

ab::ui::terminal_width() {
  local w
  w="$(tput cols 2>/dev/null)" || w="$(stty size 2>/dev/null | cut -d' ' -f2)" || w=80
  printf '%d' "${w}"
}

ab::ui::terminal_height() {
  local h
  h="$(tput lines 2>/dev/null)" || h="$(stty size 2>/dev/null | cut -d' ' -f1)" || h=24
  printf '%d' "${h}"
}

# ---------------------------------------------------------------------------
# ANSI codes (only used when _AB_UI_COLOR=1)
# ---------------------------------------------------------------------------
declare -gA _AB_UI_COLORS
_AB_UI_COLORS=(
  [black]="\033[30m" [red]="\033[31m" [green]="\033[32m"
  [yellow]="\033[33m" [blue]="\033[34m" [magenta]="\033[35m"
  [cyan]="\033[36m" [white]="\033[37m" [default]="\033[39m"
  [bblack]="\033[90m" [bred]="\033[91m" [bgreen]="\033[92m"
  [byellow]="\033[93m" [bblue]="\033[94m" [bmagenta]="\033[95m"
  [bcyan]="\033[96m" [bwhite]="\033[97m"
)
_AB_UI_RESET="\033[0m"
_AB_UI_BOLD="\033[1m"
_AB_UI_DIM="\033[2m"
_AB_UI_ITALIC="\033[3m"
_AB_UI_UNDER="\033[4m"
_AB_UI_STRIKE="\033[9m"

ab::ui::color() {
  if [[ "${_AB_UI_COLOR}" != "1" ]]; then
    printf '%s' "${2}"
    return
  fi
  local c="${_AB_UI_COLORS[${1}]:-${_AB_UI_COLORS[default]}}"
  printf "${c}%s${_AB_UI_RESET}" "${2}"
}

ab::ui::bold() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf "${_AB_UI_BOLD}%s${_AB_UI_RESET}" "$*" || printf '%s' "$*"; }
ab::ui::italic() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf "${_AB_UI_ITALIC}%s${_AB_UI_RESET}" "$*" || printf '%s' "$*"; }
ab::ui::underline() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf "${_AB_UI_UNDER}%s${_AB_UI_RESET}" "$*" || printf '%s' "$*"; }
ab::ui::dim() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf "${_AB_UI_DIM}%s${_AB_UI_RESET}" "$*" || printf '%s' "$*"; }
ab::ui::strike() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf "${_AB_UI_STRIKE}%s${_AB_UI_RESET}" "$*" || printf '%s' "$*"; }
ab::ui::reset() { [[ "${_AB_UI_COLOR}" == "1" ]] && printf '%b' "${_AB_UI_RESET}" || true; }

# ---------------------------------------------------------------------------
# Print helpers
# ---------------------------------------------------------------------------

ab::ui::print() { printf '%s' "$*"; }
ab::ui::println() { printf '%s\n' "$*"; }

ab::ui::success() { printf "${_AB_UI_COLOR:+\033[0;32m}✔ %s${_AB_UI_COLOR:+${_AB_UI_RESET}}\n" "$*"; }
ab::ui::info() { printf "${_AB_UI_COLOR:+\033[0;36m}ℹ %s${_AB_UI_COLOR:+${_AB_UI_RESET}}\n" "$*"; }
ab::ui::warn() { printf "${_AB_UI_COLOR:+\033[0;33m}⚠ %s${_AB_UI_COLOR:+${_AB_UI_RESET}}\n" "$*" >&2; }
ab::ui::error() { printf "${_AB_UI_COLOR:+\033[0;31m}✖ %s${_AB_UI_COLOR:+${_AB_UI_RESET}}\n" "$*" >&2; }

ab::ui::header() {
  local text="$1" width
  width="$(ab::ui::terminal_width)"
  local padding=$(((width - ${#text} - 2) / 2))
  local line
  line="$(printf '%0.s═' $(seq 1 "${width}"))"
  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "\033[1;36m%s\033[0m\n" "${line}"
    printf "\033[1;36m%*s %s %*s\033[0m\n" "${padding}" "" "${text}" "${padding}" ""
    printf "\033[1;36m%s\033[0m\n\n" "${line}"
  else
    printf '%s\n' "${line}"
    printf '%*s %s\n' "${padding}" "" "${text}"
    printf '%s\n\n' "${line}"
  fi
}

ab::ui::divider() {
  local char="${1:--}" width
  width="$(ab::ui::terminal_width)"
  printf '%0.s'"${char}" $(seq 1 "${width}")
  printf '\n'
}

ab::ui::badge() {
  local text="$1" color="${2:-blue}"
  local c="${_AB_UI_COLORS[${color}]:-${_AB_UI_COLORS[blue]}}"
  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "${c}${_AB_UI_BOLD} %s ${_AB_UI_RESET}" "${text}"
  else
    printf '[%s]' "${text}"
  fi
}

ab::ui::code_block() {
  local code="$1" lang="${2:-}"
  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "\033[0;90m┌──────────────────────────────────────┐\033[0m\n"
    if [[ -n "${lang}" ]]; then
      printf "\033[0;90m│ \033[0;33m%-38s\033[0;90m│\033[0m\n" "${lang}"
    fi
    local line
    while IFS= read -r line; do
      printf "\033[0;90m│\033[0m \033[0;37m%-38s\033[0;90m│\033[0m\n" "${line}"
    done <<<"${code}"
    printf "\033[0;90m└──────────────────────────────────────┘\033[0m\n"
  else
    printf '```\n%s\n```\n' "${code}"
  fi
}

# ---------------------------------------------------------------------------
# Box drawing
# ---------------------------------------------------------------------------

ab::ui::box() {
  local title="${1:-}" width="${2:-40}"
  local inner=$((width - 2))
  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "\033[1;36m╭%s╮\033[0m\n" "$(printf '%0.s─' $(seq 1 "${inner}"))"
    if [[ -n "${title}" ]]; then
      printf "\033[1;36m│\033[0m \033[1m%-$((inner - 2))s\033[0m \033[1;36m│\033[0m\n" "${title}"
    fi
    printf "\033[1;36m╰%s╯\033[0m\n" "$(printf '%0.s─' $(seq 1 "${inner}"))"
  else
    printf '+%s+\n' "$(printf '%0.s-' $(seq 1 "${inner}"))"
    if [[ -n "${title}" ]]; then
      printf '| %-'"$((inner - 2))"'s |\n' "${title}"
    fi
    printf '+%s+\n' "$(printf '%0.s-' $(seq 1 "${inner}"))"
  fi
}

# ---------------------------------------------------------------------------
# Table rendering
# ---------------------------------------------------------------------------

# Usage: ab::ui::table HEADER_ARRAY_NAME ROWS_ARRAY_NAME [COLS]
# Example:
#   headers=("Name" "Version" "Status")
#   rows=("str" "2.0.0" "loaded" "file" "2.0.0" "deferred")
#   ab::ui::table headers rows 3
ab::ui::table() {
  local headers_name="$1" rows_name="$2" cols="${3:-3}"
  if ! _ab_ui_safe_name "${headers_name}" || ! _ab_ui_safe_name "${rows_name}"; then
    printf '[ui] WARN: table rejected unsafe array name: %s\n' "${headers_name} ${rows_name}" >&2
    return 1
  fi
  eval "local _h=(\"\${${headers_name}[@]:-}\")"
  eval "local _r=(\"\${${rows_name}[@]:-}\")"

  # Calculate column widths
  local widths=()
  local i
  for ((i = 0; i < cols; i++)); do
    # shellcheck disable=SC2154
    widths[$i]="${#_h[$i]}"
  done

  local j
  # shellcheck disable=SC2154
  for ((j = 0; j < ${#_r[@]}; j++)); do
    local col=$((j % cols))
    local cell_len="${#_r[$j]}"
    if ((cell_len > widths[col])); then
      widths[$col]="${cell_len}"
    fi
  done

  # Build separator line
  local sep="+"
  for ((i = 0; i < cols; i++)); do
    sep+="$(printf '%0.s-' $(seq 1 $((widths[$i] + 2))))+"
  done

  # Print header row
  printf '%s\n' "${sep}"
  printf '|'
  for ((i = 0; i < cols; i++)); do
    printf " %-${widths[$i]}s |" "${_h[$i]}"
  done
  printf '\n%s\n' "${sep}"

  # Print data rows
  local row_idx=0
  while ((row_idx < ${#_r[@]})); do
    printf '|'
    for ((i = 0; i < cols; i++)); do
      printf " %-${widths[$i]}s |" "${_r[$row_idx]:-}"
      row_idx=$((row_idx + 1))
    done
    printf '\n'
  done
  printf '%s\n' "${sep}"
}

# ---------------------------------------------------------------------------
# Progress bar
# ---------------------------------------------------------------------------

ab::ui::progress_bar() {
  local current="$1" total="$2" width="${3:-40}" label="${4:-}"
  if [[ ! "${total}" =~ ^[0-9]+$ ]] || ((total <= 0)); then
    printf '[ui] WARN: progress_bar requires a positive integer total, got: %s\n' "${total}" >&2
    return 1
  fi
  if [[ ! "${current}" =~ ^[0-9]+$ ]]; then
    printf '[ui] WARN: progress_bar requires an integer current, got: %s\n' "${current}" >&2
    return 1
  fi
  local pct=$((current * 100 / total))
  local filled=$((current * width / total))
  local empty=$((width - filled))

  local bar_filled bar_empty
  if ((filled > 0)); then
    bar_filled="$(printf '%0.s█' $(seq 1 "${filled}") 2>/dev/null ||
      printf '%0.s#' $(seq 1 "${filled}"))"
  else
    bar_filled=""
  fi
  if ((empty > 0)); then
    bar_empty="$(printf '%0.s░' $(seq 1 "${empty}") 2>/dev/null ||
      printf '%0.s-' $(seq 1 "${empty}"))"
  else
    bar_empty=""
  fi

  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "\r\033[0;36m%s\033[0m [\033[0;32m%s\033[0;90m%s\033[0m] %3d%%" \
      "${label}" "${bar_filled}" "${bar_empty}" "${pct}"
  else
    printf "\r%s [%s%s] %3d%%" "${label}" "${bar_filled}" "${bar_empty}" "${pct}"
  fi

  if [[ "${current}" == "${total}" ]]; then
    printf '\n'
  fi
}

# ---------------------------------------------------------------------------
# Spinner
# ---------------------------------------------------------------------------
_AB_UI_SPINNER_PID=""
_AB_UI_SPINNER_FRAMES=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')

ab::ui::spinner_start() {
  local label="${1:-Loading...}"
  [[ -t 1 ]] || return 0 # Only in TTY
  (
    local i=0
    while true; do
      local frame="${_AB_UI_SPINNER_FRAMES[$((i % ${#_AB_UI_SPINNER_FRAMES[@]}))]}"
      if [[ "${_AB_UI_COLOR}" == "1" ]]; then
        printf "\r\033[0;36m%s\033[0m %s" "${frame}" "${label}"
      else
        printf "\r[%s] %s" "${i}" "${label}"
      fi
      sleep 0.1 2>/dev/null || sleep 1
      i=$((i + 1))
    done
  ) &
  _AB_UI_SPINNER_PID=$!
  disown "${_AB_UI_SPINNER_PID}" 2>/dev/null || true
}

ab::ui::spinner_stop() {
  local result="${1:-done}"
  if [[ -n "${_AB_UI_SPINNER_PID}" ]]; then
    kill "${_AB_UI_SPINNER_PID}" 2>/dev/null || true
    wait "${_AB_UI_SPINNER_PID}" 2>/dev/null || true
    _AB_UI_SPINNER_PID=""
  fi
  printf "\r\033[K"
  ab::ui::success "${result}"
}

ab::ui::spinner_update() {
  : # Label update not needed in this impl — spinner is self-contained
}

# ---------------------------------------------------------------------------
# Interactive prompts (requires TTY)
# ---------------------------------------------------------------------------

ab::ui::prompt() {
  local msg="${1:-Input}" default="${2:-}"
  local prompt_str="${msg}"
  if [[ -n "${default}" ]]; then
    prompt_str+=" [${default}]"
  fi
  prompt_str+=": "
  local reply
  read -r -p "${prompt_str}" reply
  printf '%s' "${reply:-${default}}"
}

ab::ui::confirm() {
  local msg="${1:-Are you sure?}" default="${2:-n}"
  local prompt_str
  if [[ "${default}" == "y" ]]; then
    prompt_str="${msg} [Y/n]: "
  else
    prompt_str="${msg} [y/N]: "
  fi
  local reply
  read -r -p "${prompt_str}" reply
  reply="${reply:-${default}}"
  [[ "${reply,,}" =~ ^(y|yes)$ ]]
}

ab::ui::password() {
  local msg="${1:-Password}: "
  local reply
  read -r -s -p "${msg}" reply
  printf '\n' >&2
  printf '%s' "${reply}"
}

ab::ui::select() {
  local prompt="$1" arr_name="$2"
  if ! _ab_ui_safe_name "${arr_name}"; then
    printf '[ui] WARN: select rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  eval "local _opts=(\"\${${arr_name}[@]:-}\")"
  local i
  printf '%s\n' "${prompt}"
  # shellcheck disable=SC2154
  for ((i = 0; i < ${#_opts[@]}; i++)); do
    printf '  %d) %s\n' $((i + 1)) "${_opts[$i]}"
  done
  local choice
  read -r -p "Choice [1-${#_opts[@]}]: " choice
  if [[ "${choice}" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#_opts[@]})); then
    printf '%s' "${_opts[$((choice - 1))]}"
    return 0
  fi
  return 1
}

ab::ui::multiselect() {
  local prompt="$1" arr_name="$2"
  if ! _ab_ui_safe_name "${arr_name}"; then
    printf '[ui] WARN: multiselect rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  eval "local _opts=(\"\${${arr_name}[@]:-}\")"
  printf '%s (comma-separated numbers)\n' "${prompt}"
  local i
  for ((i = 0; i < ${#_opts[@]}; i++)); do
    printf '  %d) %s\n' $((i + 1)) "${_opts[$i]}"
  done
  local choices_str
  read -r -p "Choices: " choices_str
  local selected=()
  local c
  IFS=',' read -ra choices <<<"${choices_str}"
  for c in "${choices[@]}"; do
    c="${c// /}"
    if [[ "${c}" =~ ^[0-9]+$ ]] && ((c >= 1 && c <= ${#_opts[@]})); then
      selected+=("${_opts[$((c - 1))]}")
    fi
  done
  printf '%s\n' "${selected[@]:-}"
}

ab::ui::list() {
  local arr_name="$1" style="${2:-bullet}"
  if ! _ab_ui_safe_name "${arr_name}"; then
    printf '[ui] WARN: list rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  eval "local _items=(\"\${${arr_name}[@]:-}\")"
  local i=1 item
  for item in "${_items[@]:-}"; do
    case "${style}" in
      numbered) printf '  %d. %s\n' "${i}" "${item}" ;;
      dash) printf '  - %s\n' "${item}" ;;
      *) printf '  • %s\n' "${item}" ;;
    esac
    i=$((i + 1))
  done
}

ab::ui::banner() {
  local text="$1" color="${2:-cyan}"
  local c="${_AB_UI_COLORS[${color}]:-${_AB_UI_COLORS[cyan]}}"
  local line
  line="$(printf '%0.s═' $(seq 1 $((${#text} + 4))))"
  if [[ "${_AB_UI_COLOR}" == "1" ]]; then
    printf "${c}╔%s╗\033[0m\n" "${line}"
    printf "${c}║  %s  ║\033[0m\n" "${text}"
    printf "${c}╚%s╝\033[0m\n" "${line}"
  else
    printf '+%s+\n' "${line}"
    printf '|  %s  |\n' "${text}"
    printf '+%s+\n' "${line}"
  fi
}

ab::ui::clear() { printf '\033[2J\033[H'; }
ab::ui::cursor_hide() { [[ -t 1 ]] && tput civis 2>/dev/null || printf '\033[?25l'; }
ab::ui::cursor_show() { [[ -t 1 ]] && tput cnorm 2>/dev/null || printf '\033[?25h'; }
