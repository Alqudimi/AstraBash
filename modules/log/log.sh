#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: log — Structured Logging System
# =============================================================================
# Features:
#   - 5 severity levels: DEBUG, INFO, WARN, ERROR, FATAL
#   - Color-coded terminal output (TTY-aware, auto-disables if non-TTY)
#   - Structured output (key=value pairs)
#   - File output with rotation support
#   - Audit trail logging
#   - Stack trace on FATAL
#   - Zero-subprocess hot path (array lookup for level filtering)
# =============================================================================

[[ -n "${_AB_MOD_LOG_LOADED:-}" ]] && return 0
readonly _AB_MOD_LOG_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
_AB_LOG_LEVEL_NUM=1   # current numeric level (0=DEBUG..4=FATAL)
_AB_LOG_FILE=""       # log file path (empty = no file output)
_AB_LOG_COLOR=1       # colored output (1=yes)
_AB_LOG_TIMESTAMPS=1  # include timestamps (1=yes)
_AB_LOG_FORMAT="text" # text | json | structured
_AB_LOG_PREFIX=""     # optional prefix for all log lines

# Level name → numeric (using positional mapping — no subshell needed)
declare -gA _AB_LOG_LEVEL_MAP
_AB_LOG_LEVEL_MAP=([DEBUG]=0 [INFO]=1 [WARN]=2 [ERROR]=3 [FATAL]=4)

# ANSI color codes
_AB_LOG_CLR_DEBUG="\033[0;90m"
_AB_LOG_CLR_INFO="\033[0;37m"
_AB_LOG_CLR_WARN="\033[0;33m"
_AB_LOG_CLR_ERROR="\033[0;31m"
_AB_LOG_CLR_FATAL="\033[1;31m"
_AB_LOG_CLR_RESET="\033[0m"
_AB_LOG_CLR_TIME="\033[0;90m"
_AB_LOG_CLR_CTX="\033[0;36m"

# Disable color if stdout is not a TTY
[[ ! -t 1 ]] && _AB_LOG_COLOR=0

# ---------------------------------------------------------------------------
# Configuration API
# ---------------------------------------------------------------------------

ab::log::set_level() {
  local level
  level="$(printf '%s' "${1}" | tr '[:lower:]' '[:upper:]')"
  if [[ -v "_AB_LOG_LEVEL_MAP[${level}]" ]]; then
    _AB_LOG_LEVEL_NUM="${_AB_LOG_LEVEL_MAP[${level}]}"
  else
    printf '[log] WARN: invalid log level: %s\n' "${1}" >&2
  fi
}

ab::log::get_level() {
  local level name
  for name in DEBUG INFO WARN ERROR FATAL; do
    [[ "${_AB_LOG_LEVEL_MAP[${name}]}" == "${_AB_LOG_LEVEL_NUM}" ]] &&
      {
        printf '%s' "${name}"
        return
      }
  done
}

ab::log::set_file() {
  local path="$1"
  local dir
  dir="$(dirname "${path}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null
  _AB_LOG_FILE="${path}"
}

ab::log::set_format() {
  _AB_LOG_FORMAT="${1:-text}"
}

ab::log::enable_color() { _AB_LOG_COLOR=1; }
ab::log::disable_color() { _AB_LOG_COLOR=0; }
ab::log::enable_timestamps() { _AB_LOG_TIMESTAMPS=1; }
ab::log::disable_timestamps() { _AB_LOG_TIMESTAMPS=0; }

# ---------------------------------------------------------------------------
# Internal: emit a log record
# ---------------------------------------------------------------------------
_ab_log_emit() {
  local level="$1" msg="$2"
  local level_num="${_AB_LOG_LEVEL_MAP[${level}]:-0}"

  # Filter by level
  ((level_num < _AB_LOG_LEVEL_NUM)) && return 0

  # Build timestamp
  local ts=""
  if [[ "${_AB_LOG_TIMESTAMPS}" == "1" ]]; then
    if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
      printf -v ts '%(%Y-%m-%dT%H:%M:%S)T' -1
    else
      ts="$(date '+%Y-%m-%dT%H:%M:%S' 2>/dev/null)"
    fi
  fi

  local output

  case "${_AB_LOG_FORMAT}" in
    json)
      output="{\"ts\":\"${ts}\",\"level\":\"${level}\",\"msg\":$(printf '%s' "${msg}" | _ab_log_json_escape)}"
      ;;
    structured)
      output="ts=${ts} level=${level} msg=\"${msg}\""
      ;;
    *)
      # Text format with optional colors
      if [[ "${_AB_LOG_COLOR}" == "1" ]]; then
        local clr_var="_AB_LOG_CLR_${level}"
        local clr="${!clr_var:-}"
        local ts_str=""
        [[ -n "${ts}" ]] && ts_str="${_AB_LOG_CLR_TIME}${ts}${_AB_LOG_CLR_RESET} "
        output="${ts_str}${clr}${level}${_AB_LOG_CLR_RESET} ${_AB_LOG_PREFIX}${msg}"
      else
        local ts_str=""
        [[ -n "${ts}" ]] && ts_str="${ts} "
        output="${ts_str}${level} ${_AB_LOG_PREFIX}${msg}"
      fi
      ;;
  esac

  # Output to stderr for WARN/ERROR/FATAL, stdout for others
  # NOTE: %b is required ONLY for the colored text branch (the color vars hold
  # literal "\033[..." sequences that must be expanded). json/structured/plain
  # must use %s: %b would interpret caller data like "\\\" or "\n" as escapes,
  # which corrupts the JSON escaping done by _ab_log_json_escape (bug fixed
  # in 2.3.12: messages containing backslashes produced invalid JSON).
  local _ab_log_use_b=0
  [[ "${_AB_LOG_FORMAT}" == "text" && "${_AB_LOG_COLOR}" == "1" ]] && _ab_log_use_b=1
  if [[ "${level}" == "WARN" || "${level}" == "ERROR" || "${level}" == "FATAL" ]]; then
    if ((_ab_log_use_b)); then
      printf '%b\n' "${output}" >&2
    else
      printf '%s\n' "${output}" >&2
    fi
  else
    if ((_ab_log_use_b)); then
      printf '%b\n' "${output}"
    else
      printf '%s\n' "${output}"
    fi
  fi

  # Write to file (plain, no ANSI)
  if [[ -n "${_AB_LOG_FILE}" ]]; then
    local plain_ts=""
    [[ -n "${ts}" ]] && plain_ts="${ts} "
    printf '%s\n' "${plain_ts}${level} ${_AB_LOG_PREFIX}${msg}" >>"${_AB_LOG_FILE}"
  fi

  # On FATAL, print stack trace if debug enabled
  if [[ "${level}" == "FATAL" ]] &&
    [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]] &&
    ab::compat::function_exists "ab::compat::stack_trace"; then
    ab::compat::stack_trace 20 >&2
  fi
}

_ab_log_json_escape() {
  sed 's/\\/\\\\/g; s/"/\\"/g; s/^/"/; s/$/"/'
}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

ab::log::debug() { _ab_log_emit "DEBUG" "$*"; }
ab::log::info() { _ab_log_emit "INFO" "$*"; }
ab::log::warn() { _ab_log_emit "WARN" "$*"; }
ab::log::error() { _ab_log_emit "ERROR" "$*"; }

ab::log::fatal() {
  _ab_log_emit "FATAL" "$*"
  exit 1
}

# Structured log with extra fields: ab::log::structured INFO "msg" key1=val1 key2=val2
ab::log::structured() {
  local level="$1" msg="$2"
  shift 2
  local extra=""
  local kv
  for kv in "$@"; do
    extra+=" ${kv}"
  done
  _ab_log_emit "${level}" "${msg}${extra}"
}

# Audit log: always written to file regardless of log level
ab::log::audit() {
  local msg="$1"
  local ts
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf -v ts '%(%Y-%m-%dT%H:%M:%S)T' -1
  else
    ts="$(date '+%Y-%m-%dT%H:%M:%S' 2>/dev/null)"
  fi
  # SC2155 hygiene (2.3.13): declare first, assign second. The id(1) probe
  # is already rescued inline (|| echo unknown), so the split changes no
  # reachable behavior — it just keeps the rc observable instead of masked.
  local record
  record="AUDIT ${ts} user=$(id -un 2>/dev/null || echo unknown) ${msg}"
  printf '%s\n' "${record}"
  if [[ -n "${_AB_LOG_FILE}" ]]; then
    printf '%s\n' "${record}" >>"${_AB_LOG_FILE}"
  fi
}

# Trace log: prints function call chain
ab::log::trace() {
  [[ "${_AB_LOG_LEVEL_NUM}" -gt 0 ]] && return 0
  local trace_msg="TRACE"
  if [[ "${AB_SHELL}" == "bash" ]]; then
    local i
    for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do
      trace_msg+=" → ${FUNCNAME[$i]}"
    done
  fi
  _ab_log_emit "DEBUG" "${trace_msg}: $*"
}

# Rotate log file when it exceeds a size limit
ab::log::rotate() {
  local max_bytes="${1:-10485760}" # 10MB default
  [[ -z "${_AB_LOG_FILE}" || ! -f "${_AB_LOG_FILE}" ]] && return 0

  local size
  size="$(stat -c %s "${_AB_LOG_FILE}" 2>/dev/null || stat -f %z "${_AB_LOG_FILE}" 2>/dev/null || echo 0)"

  if ((size >= max_bytes)); then
    # SC2155 hygiene (2.3.13): declare first, assign second — date with a
    # fixed format and no input cannot fail; keep the rc observable.
    local backup
    backup="${_AB_LOG_FILE}.$(date '+%Y%m%d%H%M%S').bak"
    mv "${_AB_LOG_FILE}" "${backup}" 2>/dev/null || true
    _ab_log_emit "INFO" "Log rotated: ${backup}"
  fi
}

ab::log::flush() {
  : # In shell, writes are synchronous — this is a no-op / API compatibility
}
