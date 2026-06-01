#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: prompt — Interactive User Input Prompts
# =============================================================================
# Provides rich interactive prompts for terminal UIs.
# All prompts read from /dev/tty to work correctly even in pipelines.
# Falls back gracefully when not on a TTY (returns defaults).
#
# Quick start:
#   ab::import prompt
#   name="$(ab::prompt::text "Your name" "World")"
#   if ab::prompt::confirm "Continue?" y; then
#     choice="$(ab::prompt::select "Pick one" "apple" "banana" "cherry")"
#   fi
# =============================================================================

[[ -n "${_AB_MOD_PROMPT_LOADED:-}" ]] && return 0
readonly _AB_MOD_PROMPT_LOADED=1

# ---------------------------------------------------------------------------
# Theme — color codes
# ---------------------------------------------------------------------------
_AB_PROMPT_CLR_QUERY="\033[1;36m"
_AB_PROMPT_CLR_INPUT="\033[0;37m"
_AB_PROMPT_CLR_DEFAULT="\033[0;90m"
_AB_PROMPT_CLR_ERR="\033[0;31m"
_AB_PROMPT_CLR_OK="\033[0;32m"
_AB_PROMPT_CLR_RESET="\033[0m"
_AB_PROMPT_CLR_SEL="\033[1;32m"
_AB_PROMPT_SYMBOL="?"

# ---------------------------------------------------------------------------
# ab::prompt::set_theme THEME
# Available: default, minimal, arrow
# ---------------------------------------------------------------------------
ab::prompt::set_theme() {
  case "${1:-default}" in
    minimal)
      _AB_PROMPT_CLR_QUERY=""
      _AB_PROMPT_CLR_INPUT=""
      _AB_PROMPT_CLR_DEFAULT=""
      _AB_PROMPT_CLR_ERR=""
      _AB_PROMPT_CLR_OK=""
      _AB_PROMPT_CLR_RESET=""
      _AB_PROMPT_SYMBOL="?"
      ;;
    arrow)
      _AB_PROMPT_SYMBOL="›"
      _AB_PROMPT_CLR_QUERY="\033[1;35m"
      ;;
    *) : ;;
  esac
}

# Internal: print prompt prefix
_ab_prompt_prefix() {
  printf '%b%s %b%s%b ' \
    "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
    "${_AB_PROMPT_CLR_INPUT}" "$1" \
    "${_AB_PROMPT_CLR_RESET}" >&2
}

# Internal: read from TTY or stdin
_ab_prompt_read() {
  local _var="$1"
  if [[ -t 0 ]]; then
    # shellcheck disable=SC2229
    IFS= read -r "${_var}" </dev/tty
  else
    # shellcheck disable=SC2229
    IFS= read -r "${_var}"
  fi
}

# ---------------------------------------------------------------------------
# ab::prompt::text PROMPT_TEXT [DEFAULT]
# Read a line of text. Prints the entered value to stdout.
# ---------------------------------------------------------------------------
ab::prompt::text() {
  local prompt_text="$1" default="${2:-}"
  local default_hint=""
  [[ -n "${default}" ]] && default_hint=" ${_AB_PROMPT_CLR_DEFAULT}(${default})${_AB_PROMPT_CLR_RESET}"

  printf '%b%s %b%s%b%s: ' \
    "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
    "${_AB_PROMPT_CLR_INPUT}" "${prompt_text}" \
    "${_AB_PROMPT_CLR_RESET}" "${default_hint}" >&2

  local _inp=""
  _ab_prompt_read _inp

  if [[ -z "${_inp}" && -n "${default}" ]]; then
    _inp="${default}"
  fi

  printf '%s' "${_inp}"
}

# ---------------------------------------------------------------------------
# ab::prompt::confirm QUESTION [DEFAULT: y|n]
# Returns 0 for yes, 1 for no.
# ---------------------------------------------------------------------------
ab::prompt::confirm() {
  local question="$1" default="${2:-n}"
  local hint
  if [[ "${default,,}" == "y" ]]; then
    hint=" [Y/n]"
  else
    hint=" [y/N]"
  fi

  while true; do
    printf '%b%s %b%s%b%s: ' \
      "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
      "${_AB_PROMPT_CLR_INPUT}" "${question}" \
      "${_AB_PROMPT_CLR_DEFAULT}" "${hint}" >&2
    printf '%b' "${_AB_PROMPT_CLR_RESET}" >&2

    local _ans=""
    _ab_prompt_read _ans
    _ans="${_ans:-${default}}"
    _ans="${_ans,,}"

    case "${_ans}" in
      y | yes) return 0 ;;
      n | no) return 1 ;;
      *)
        printf '%b  Please answer y or n.%b\n' \
          "${_AB_PROMPT_CLR_ERR}" "${_AB_PROMPT_CLR_RESET}" >&2
        ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# ab::prompt::select QUESTION OPTION [OPTION ...]
# Present a numbered menu; returns the selected value to stdout.
# ---------------------------------------------------------------------------
ab::prompt::select() {
  local question="$1"
  shift
  local -a options=("$@")
  local n_opts=${#options[@]}

  if [[ "${n_opts}" -eq 0 ]]; then
    printf '[prompt] ERROR: select requires at least one option\n' >&2
    return 1
  fi

  printf '%b%s %b%s%b\n' \
    "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
    "${_AB_PROMPT_CLR_INPUT}" "${question}" \
    "${_AB_PROMPT_CLR_RESET}" >&2

  local i
  for ((i = 0; i < n_opts; i++)); do
    printf '  %b%d)%b %s\n' \
      "${_AB_PROMPT_CLR_SEL}" "$((i + 1))" \
      "${_AB_PROMPT_CLR_RESET}" "${options[$i]}" >&2
  done

  while true; do
    printf '%b  Enter number (1-%d):%b ' \
      "${_AB_PROMPT_CLR_DEFAULT}" "${n_opts}" "${_AB_PROMPT_CLR_RESET}" >&2

    local _sel=""
    _ab_prompt_read _sel

    if [[ "${_sel}" =~ ^[0-9]+$ ]] &&
      ((_sel >= 1)) && ((_sel <= n_opts)); then
      printf '%s' "${options[$((_sel - 1))]}"
      return 0
    fi
    printf '%b  Invalid selection. Please enter 1-%d.%b\n' \
      "${_AB_PROMPT_CLR_ERR}" "${n_opts}" "${_AB_PROMPT_CLR_RESET}" >&2
  done
}

# ---------------------------------------------------------------------------
# ab::prompt::multiselect QUESTION OPTION [OPTION ...]
# Multi-selection via comma-separated or space-separated numbers.
# Prints selected values (newline-separated) to stdout.
# ---------------------------------------------------------------------------
ab::prompt::multiselect() {
  local question="$1"
  shift
  local -a options=("$@")
  local n_opts=${#options[@]}

  printf '%b%s %b%s%b\n' \
    "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
    "${_AB_PROMPT_CLR_INPUT}" "${question}" \
    "${_AB_PROMPT_CLR_RESET}" >&2

  local i
  for ((i = 0; i < n_opts; i++)); do
    printf '  %b%d)%b %s\n' \
      "${_AB_PROMPT_CLR_SEL}" "$((i + 1))" \
      "${_AB_PROMPT_CLR_RESET}" "${options[$i]}" >&2
  done

  printf '%b  Enter numbers (e.g. 1,3 or 1 2 3):%b ' \
    "${_AB_PROMPT_CLR_DEFAULT}" "${_AB_PROMPT_CLR_RESET}" >&2

  local _raw=""
  _ab_prompt_read _raw

  # Parse comma or space separated selections
  local -a selected_nums=()
  local token
  for token in ${_raw//,/ }; do
    [[ "${token}" =~ ^[0-9]+$ ]] || continue
    ((token >= 1)) && ((token <= n_opts)) && selected_nums+=("${token}")
  done

  local n
  for n in "${selected_nums[@]+"${selected_nums[@]}"}"; do
    printf '%s\n' "${options[$((n - 1))]}"
  done
}

# ---------------------------------------------------------------------------
# ab::prompt::password PROMPT_TEXT
# Read a password with input hidden (no echo). Prints value to stdout.
# ---------------------------------------------------------------------------
ab::prompt::password() {
  local prompt_text="${1:-Password}"

  printf '%b%s %b%s:%b ' \
    "${_AB_PROMPT_CLR_QUERY}" "🔒" \
    "${_AB_PROMPT_CLR_INPUT}" "${prompt_text}" \
    "${_AB_PROMPT_CLR_RESET}" >&2

  local _pass=""
  if [[ -t 0 ]]; then
    IFS= read -rs _pass </dev/tty
  else
    IFS= read -rs _pass
  fi
  printf '\n' >&2

  printf '%s' "${_pass}"
}

# ---------------------------------------------------------------------------
# ab::prompt::number PROMPT_TEXT [MIN] [MAX] [DEFAULT]
# Prompt for a number within an optional range.
# ---------------------------------------------------------------------------
ab::prompt::number() {
  local prompt_text="$1" min="${2:-}" max="${3:-}" default="${4:-}"

  local range_hint=""
  [[ -n "${min}" && -n "${max}" ]] && range_hint=" (${min}-${max})"
  [[ -n "${min}" && -z "${max}" ]] && range_hint=" (≥${min})"
  [[ -z "${min}" && -n "${max}" ]] && range_hint=" (≤${max})"
  local def_hint=""
  [[ -n "${default}" ]] && def_hint=" [${default}]"

  while true; do
    printf '%b%s %b%s%b%s%s: ' \
      "${_AB_PROMPT_CLR_QUERY}" "${_AB_PROMPT_SYMBOL}" \
      "${_AB_PROMPT_CLR_INPUT}" "${prompt_text}" \
      "${_AB_PROMPT_CLR_DEFAULT}" "${range_hint}" "${def_hint}" >&2
    printf '%b' "${_AB_PROMPT_CLR_RESET}" >&2

    local _num=""
    _ab_prompt_read _num
    [[ -z "${_num}" && -n "${default}" ]] && _num="${default}"

    if [[ ! "${_num}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
      printf '%b  Please enter a valid number.%b\n' \
        "${_AB_PROMPT_CLR_ERR}" "${_AB_PROMPT_CLR_RESET}" >&2
      continue
    fi

    if [[ -n "${min}" ]] && ((${_num%.*} < ${min%.*})); then
      printf '%b  Value must be ≥ %s.%b\n' \
        "${_AB_PROMPT_CLR_ERR}" "${min}" "${_AB_PROMPT_CLR_RESET}" >&2
      continue
    fi

    if [[ -n "${max}" ]] && ((${_num%.*} > ${max%.*})); then
      printf '%b  Value must be ≤ %s.%b\n' \
        "${_AB_PROMPT_CLR_ERR}" "${max}" "${_AB_PROMPT_CLR_RESET}" >&2
      continue
    fi

    printf '%s' "${_num}"
    return 0
  done
}

# ---------------------------------------------------------------------------
# ab::prompt::file PROMPT_TEXT [DEFAULT_PATH]
# Prompt for a file path with optional tab-completion hint.
# Validates that the entered path exists.
# ---------------------------------------------------------------------------
ab::prompt::file() {
  local prompt_text="${1:-File path}" default="${2:-}"

  while true; do
    local result
    result="$(ab::prompt::text "${prompt_text}" "${default}")"

    if [[ -z "${result}" ]]; then
      printf '%b  Path cannot be empty.%b\n' \
        "${_AB_PROMPT_CLR_ERR}" "${_AB_PROMPT_CLR_RESET}" >&2
      continue
    fi

    # Expand ~ and $HOME
    result="${result/#\~/${HOME}}"

    if [[ -f "${result}" || -d "${result}" ]]; then
      printf '%s' "${result}"
      return 0
    fi

    printf '%b  Path not found: %s%b\n' \
      "${_AB_PROMPT_CLR_ERR}" "${result}" "${_AB_PROMPT_CLR_RESET}" >&2
  done
}

# ---------------------------------------------------------------------------
# ab::prompt::date PROMPT_TEXT [DEFAULT_DATE]
# Prompt for a date (YYYY-MM-DD format).
# ---------------------------------------------------------------------------
ab::prompt::date() {
  local prompt_text="${1:-Date}" default="${2:-}"

  while true; do
    local result
    result="$(ab::prompt::text "${prompt_text} (YYYY-MM-DD)" "${default}")"

    if [[ "${result}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
      printf '%s' "${result}"
      return 0
    fi

    printf '%b  Invalid date format. Use YYYY-MM-DD.%b\n' \
      "${_AB_PROMPT_CLR_ERR}" "${_AB_PROMPT_CLR_RESET}" >&2
  done
}
