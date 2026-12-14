#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: cli — CLI Framework
# =============================================================================
# Provides a declarative CLI application builder. Define commands, flags,
# options, and arguments; call ab::cli::parse; dispatch via ab::cli::run.
# =============================================================================

[[ -n "${_AB_MOD_CLI_LOADED:-}" ]] && return 0
readonly _AB_MOD_CLI_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_CLI_FLAGS         # flag_name → value
ab::compat::declare_assoc _AB_CLI_OPTIONS       # option_name → value
ab::compat::declare_assoc _AB_CLI_FLAG_DEFAULTS # flag_name → default
ab::compat::declare_assoc _AB_CLI_OPT_DEFAULTS  # option_name → default
ab::compat::declare_assoc _AB_CLI_OPT_DESC      # option_name → description
ab::compat::declare_assoc _AB_CLI_FLAG_DESC     # flag_name → description
ab::compat::declare_assoc _AB_CLI_COMMANDS      # cmd_name → handler_function
ab::compat::declare_assoc _AB_CLI_CMD_DESC      # cmd_name → description

_AB_CLI_APP_NAME=""
_AB_CLI_APP_VERSION="1.0.0"
_AB_CLI_APP_DESCRIPTION=""
_AB_CLI_APP_USAGE=""
_AB_CLI_CURRENT_CMD=""
declare -ga _AB_CLI_ARGS=()
declare -ga _AB_CLI_POSITIONAL=()

# ---------------------------------------------------------------------------
# App initialization
# ---------------------------------------------------------------------------

ab::cli::init() {
  local name="$1" version="${2:-1.0.0}" desc="${3:-}"
  _AB_CLI_APP_NAME="${name}"
  _AB_CLI_APP_VERSION="${version}"
  _AB_CLI_APP_DESCRIPTION="${desc}"

  # Built-in flags
  ab::cli::add_flag "help" -h --help "Show help and exit"
  ab::cli::add_flag "version" -v --version "Show version and exit"
}

# ---------------------------------------------------------------------------
# Command / flag / option / arg registration
# ---------------------------------------------------------------------------

# ab::cli::add_command NAME HANDLER [DESCRIPTION]
ab::cli::add_command() {
  local name="$1" handler="$2" desc="${3:-}"
  ab::compat::assoc_set _AB_CLI_COMMANDS "${name}" "${handler}"
  ab::compat::assoc_set _AB_CLI_CMD_DESC "${name}" "${desc}"
}

# ab::cli::add_flag NAME SHORT_FLAG LONG_FLAG [DESCRIPTION]
ab::cli::add_flag() {
  local name="$1" short="${2:-}" long="${3:-}" desc="${4:-}"
  ab::compat::assoc_set _AB_CLI_FLAGS "${name}" "0"
  ab::compat::assoc_set _AB_CLI_FLAG_DEFAULTS "${name}" "0"
  ab::compat::assoc_set _AB_CLI_FLAG_DESC "${name}" "${short}|${long}|${desc}"
}

# ab::cli::add_option NAME SHORT LONG DEFAULT [DESCRIPTION]
ab::cli::add_option() {
  local name="$1" short="${2:-}" long="${3:-}" default="${4:-}" desc="${5:-}"
  ab::compat::assoc_set _AB_CLI_OPTIONS "${name}" "${default}"
  ab::compat::assoc_set _AB_CLI_OPT_DEFAULTS "${name}" "${default}"
  ab::compat::assoc_set _AB_CLI_OPT_DESC "${name}" "${short}|${long}|${default}|${desc}"
}

ab::cli::add_arg() {
  : # Positional args are captured automatically in _AB_CLI_POSITIONAL
}

# ---------------------------------------------------------------------------
# Parser
# ---------------------------------------------------------------------------

ab::cli::parse() {
  local args=("$@")
  _AB_CLI_CURRENT_CMD=""
  _AB_CLI_ARGS=()
  _AB_CLI_POSITIONAL=()

  # Reset to defaults
  local fname
  for fname in $(ab::compat::assoc_keys _AB_CLI_FLAGS | tr ' ' '\n'); do
    local dv
    dv="$(ab::compat::assoc_get _AB_CLI_FLAG_DEFAULTS "${fname}")"
    ab::compat::assoc_set _AB_CLI_FLAGS "${fname}" "${dv}"
  done
  for fname in $(ab::compat::assoc_keys _AB_CLI_OPTIONS | tr ' ' '\n'); do
    local dv
    dv="$(ab::compat::assoc_get _AB_CLI_OPT_DEFAULTS "${fname}")"
    ab::compat::assoc_set _AB_CLI_OPTIONS "${fname}" "${dv}"
  done

  local i=0
  while ((i < ${#args[@]})); do
    local arg="${args[$i]}"
    case "${arg}" in
      --help | -h) ab::compat::assoc_set _AB_CLI_FLAGS "help" "1" ;;
      --version | -v) ab::compat::assoc_set _AB_CLI_FLAGS "version" "1" ;;
      --*)
        # Long option/flag
        local key="${arg#--}"
        # Check if it's an option with = value
        if [[ "${key}" == *"="* ]]; then
          local oname="${key%%=*}" oval="${key#*=}"
          ab::compat::assoc_has _AB_CLI_OPTIONS "${oname}" &&
            ab::compat::assoc_set _AB_CLI_OPTIONS "${oname}" "${oval}"
        elif ab::compat::assoc_has _AB_CLI_OPTIONS "${key}"; then
          i=$((i + 1))
          ab::compat::assoc_set _AB_CLI_OPTIONS "${key}" "${args[$i]:-}"
        else
          # Look for matching flag by long name
          local fn
          for fn in $(ab::compat::assoc_keys _AB_CLI_FLAG_DESC | tr ' ' '\n'); do
            local finfo flong
            finfo="$(ab::compat::assoc_get _AB_CLI_FLAG_DESC "${fn}")"
            flong="${finfo#*|}"
            flong="${flong%%|*}"
            [[ "${flong}" == "--${key}" ]] && ab::compat::assoc_set _AB_CLI_FLAGS "${fn}" "1" && break
          done
        fi
        ;;
      -*)
        # Short flags (possibly combined: -abc)
        local chars="${arg#-}" ci
        for ((ci = 0; ci < ${#chars}; ci++)); do
          local ch="${chars:$ci:1}"
          local fn
          for fn in $(ab::compat::assoc_keys _AB_CLI_FLAG_DESC | tr ' ' '\n'); do
            local finfo
            finfo="$(ab::compat::assoc_get _AB_CLI_FLAG_DESC "${fn}")"
            local fshort="${finfo%%|*}"
            [[ "${fshort}" == "-${ch}" ]] && ab::compat::assoc_set _AB_CLI_FLAGS "${fn}" "1" && break
          done
        done
        ;;
      *)
        # First non-flag argument might be a subcommand
        if [[ -z "${_AB_CLI_CURRENT_CMD}" ]] &&
          ab::compat::assoc_has _AB_CLI_COMMANDS "${arg}"; then
          _AB_CLI_CURRENT_CMD="${arg}"
        else
          _AB_CLI_POSITIONAL+=("${arg}")
          _AB_CLI_ARGS+=("${arg}")
        fi
        ;;
    esac
    i=$((i + 1))
  done
}

# ---------------------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------------------

ab::cli::get_flag() {
  ab::compat::assoc_get _AB_CLI_FLAGS "$1"
}

ab::cli::has_flag() {
  [[ "$(ab::compat::assoc_get _AB_CLI_FLAGS "$1")" == "1" ]]
}

ab::cli::get_option() {
  ab::compat::assoc_get _AB_CLI_OPTIONS "$1"
}

ab::cli::get_arg() {
  printf '%s' "${_AB_CLI_POSITIONAL[${1:-0}]:-}"
}

ab::cli::get_command() {
  printf '%s' "${_AB_CLI_CURRENT_CMD}"
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------

ab::cli::run() {
  # Handle built-ins
  if ab::cli::has_flag "help"; then
    ab::cli::help
    return 0
  fi
  if ab::cli::has_flag "version"; then
    ab::cli::version
    return 0
  fi

  if [[ -z "${_AB_CLI_CURRENT_CMD}" ]]; then
    ab::cli::help
    return 0
  fi

  local handler
  handler="$(ab::compat::assoc_get _AB_CLI_COMMANDS "${_AB_CLI_CURRENT_CMD}")"
  if [[ -z "${handler}" ]]; then
    ab::cli::error "Unknown command: ${_AB_CLI_CURRENT_CMD}"
    return 1
  fi

  "${handler}" "${_AB_CLI_POSITIONAL[@]:-}"
}

# ---------------------------------------------------------------------------
# Help / usage generation
# ---------------------------------------------------------------------------

ab::cli::help() {
  printf '\n'
  if [[ -n "${_AB_CLI_APP_DESCRIPTION}" ]]; then
    printf '%s — %s\n\n' "${_AB_CLI_APP_NAME}" "${_AB_CLI_APP_DESCRIPTION}"
  fi
  printf 'Usage: %s [command] [flags] [options]\n\n' "${_AB_CLI_APP_NAME}"

  if [[ "$(ab::compat::assoc_keys _AB_CLI_COMMANDS | wc -w | tr -d ' ')" -gt 0 ]]; then
    printf 'Commands:\n'
    local cmd
    for cmd in $(ab::compat::assoc_keys _AB_CLI_COMMANDS | tr ' ' '\n' | sort); do
      local desc
      desc="$(ab::compat::assoc_get _AB_CLI_CMD_DESC "${cmd}")"
      printf '  %-20s  %s\n' "${cmd}" "${desc}"
    done
    printf '\n'
  fi

  printf 'Flags:\n'
  local fn
  for fn in $(ab::compat::assoc_keys _AB_CLI_FLAG_DESC | tr ' ' '\n' | sort); do
    local info short long desc
    info="$(ab::compat::assoc_get _AB_CLI_FLAG_DESC "${fn}")"
    short="${info%%|*}"
    info="${info#*|}"
    long="${info%%|*}"
    desc="${info#*|}"
    printf '  %-6s %-20s  %s\n' "${short}" "${long}" "${desc}"
  done

  if [[ "$(ab::compat::assoc_keys _AB_CLI_OPTIONS | wc -w | tr -d ' ')" -gt 0 ]]; then
    printf '\nOptions:\n'
    local on
    for on in $(ab::compat::assoc_keys _AB_CLI_OPT_DESC | tr ' ' '\n' | sort); do
      local info short long default desc
      info="$(ab::compat::assoc_get _AB_CLI_OPT_DESC "${on}")"
      short="${info%%|*}"
      info="${info#*|}"
      long="${info%%|*}"
      info="${info#*|}"
      default="${info%%|*}"
      desc="${info#*|}"
      printf '  %-6s %-20s  %s (default: %s)\n' "${short}" "${long}" "${desc}" "${default}"
    done
  fi
  printf '\n'
}

ab::cli::usage() {
  printf 'Usage: %s [command] [flags]\nRun "%s --help" for details.\n' \
    "${_AB_CLI_APP_NAME}" "${_AB_CLI_APP_NAME}"
}

ab::cli::version() {
  printf '%s v%s\n' "${_AB_CLI_APP_NAME}" "${_AB_CLI_APP_VERSION}"
}

ab::cli::error() {
  printf '\033[0;31mError: %s\033[0m\n' "$*" >&2
  printf 'Run "%s --help" for usage.\n' "${_AB_CLI_APP_NAME}" >&2
  return 1
}

ab::cli::complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  local cmds
  cmds="$(ab::compat::assoc_keys _AB_CLI_COMMANDS | tr ' ' '\n')"
  COMPREPLY=()
  local c
  while IFS= read -r c; do
    [[ "${c}" == "${cur}"* ]] && COMPREPLY+=("${c}")
  done <<<"${cmds}"
  # Explicit rc=0: no completion match made the loop return 1; the completion
  # machinery ignores rc but bare callers under set -e would die
  # (scan_trailing_and 2026-12-15).
  return 0
}

ab::cli::complete_install() {
  local app="${_AB_CLI_APP_NAME}"
  printf 'complete -F _ab_cli_%s %s\n' "${app//-/_}" "${app}"
  printf '_ab_cli_%s() {\n  ab::cli::complete\n}\n' "${app//-/_}"
}
