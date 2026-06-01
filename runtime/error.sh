#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Enterprise Error System
# =============================================================================
# Typed errors, structured stack traces, error propagation, retry helpers,
# timeout wrappers, and a global error event bus integration.
#
# Error codes are symbolic constants (strings) — never bare integers.
# All errors carry: code, message, module, function, file, line, stack.
# =============================================================================

[[ -n "${_AB_ERROR_LOADED:-}" ]] && return 0
readonly _AB_ERROR_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"

# ---------------------------------------------------------------------------
# Error code catalog
# ---------------------------------------------------------------------------
# Core runtime errors
readonly AB_ERR_OK="OK"
readonly AB_ERR_GENERIC="ERR_GENERIC"
readonly AB_ERR_ASSERTION="ERR_ASSERTION"
readonly AB_ERR_MODULE_NOT_FOUND="ERR_MODULE_NOT_FOUND"
readonly AB_ERR_MODULE_LOAD_FAILED="ERR_MODULE_LOAD_FAILED"
readonly AB_ERR_CIRCULAR_DEP="ERR_CIRCULAR_DEP"
readonly AB_ERR_MANIFEST_INVALID="ERR_MANIFEST_INVALID"
readonly AB_ERR_FUNC_NOT_FOUND="ERR_FUNC_NOT_FOUND"
readonly AB_ERR_PLUGIN_INVALID="ERR_PLUGIN_INVALID"
# Filesystem errors
readonly AB_ERR_FILE_NOT_FOUND="ERR_FILE_NOT_FOUND"
readonly AB_ERR_FILE_NOT_READABLE="ERR_FILE_NOT_READABLE"
readonly AB_ERR_FILE_NOT_WRITABLE="ERR_FILE_NOT_WRITABLE"
readonly AB_ERR_DIR_NOT_FOUND="ERR_DIR_NOT_FOUND"
readonly AB_ERR_PERMISSION_DENIED="ERR_PERMISSION_DENIED"
# Network errors
readonly AB_ERR_NET_TIMEOUT="ERR_NET_TIMEOUT"
readonly AB_ERR_NET_CONNECT="ERR_NET_CONNECT"
readonly AB_ERR_HTTP_ERROR="ERR_HTTP_ERROR"
# Runtime/exec errors
readonly AB_ERR_CMD_NOT_FOUND="ERR_CMD_NOT_FOUND"
readonly AB_ERR_TIMEOUT="ERR_TIMEOUT"
readonly AB_ERR_INVALID_ARGS="ERR_INVALID_ARGS"
readonly AB_ERR_TYPE_MISMATCH="ERR_TYPE_MISMATCH"
readonly AB_ERR_UNSUPPORTED="ERR_UNSUPPORTED"
readonly AB_ERR_OUT_OF_RANGE="ERR_OUT_OF_RANGE"

# ---------------------------------------------------------------------------
# Last-error state (lightweight — no subshell overhead)
# ---------------------------------------------------------------------------
_AB_LAST_ERROR_CODE=""
_AB_LAST_ERROR_MSG=""
_AB_LAST_ERROR_STACK=""

# ---------------------------------------------------------------------------
# Core: throw a typed error
# Usage: ab::error::throw ERROR_CODE "human message" [exit_process=0]
# ---------------------------------------------------------------------------
ab::error::throw() {
  local code="${1:-${AB_ERR_GENERIC}}"
  local msg="${2:-An error occurred}"
  local do_exit="${3:-0}"

  _AB_LAST_ERROR_CODE="${code}"
  _AB_LAST_ERROR_MSG="${msg}"
  _AB_LAST_ERROR_STACK="$(ab::error::_capture_stack 2)"

  # Emit event if event system is available
  if ab::compat::function_exists "ab::events::emit"; then
    ab::events::emit "ERROR_THROWN" "${code}" "${msg}" || true
  fi

  # Format structured error output
  printf '\033[0;31m[ERROR] %s: %s\033[0m\n' "${code}" "${msg}" >&2

  if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
    printf '\033[0;90mStack trace:\n%s\033[0m\n' "${_AB_LAST_ERROR_STACK}" >&2
  fi

  if [[ "${do_exit}" != "0" ]]; then
    exit "${do_exit}"
  fi

  return 1
}

# Throw and immediately exit with a specific exit code
ab::error::fatal() {
  local code="${1:-${AB_ERR_GENERIC}}"
  local msg="${2:-Fatal error}"
  local exit_code="${3:-1}"
  ab::error::throw "${code}" "${msg}" 0 >&2 || true
  printf '\033[0;31m[FATAL] Aborting (exit %d)\033[0m\n' "${exit_code}" >&2
  exit "${exit_code}"
}

# ---------------------------------------------------------------------------
# Stack capture
# ---------------------------------------------------------------------------
ab::error::_capture_stack() {
  local skip="${1:-1}"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    local i out=""
    # shellcheck disable=SC2154
    for ((i = skip + 1; i <= ${#funcstack[@]}; i++)); do
      out+="  #$((i - skip))  ${funcstack[$i]} (${funcfiletrace[$i]})"$'\n'
    done
    printf '%s' "${out}"
  else
    local i out=""
    for ((i = skip; i < ${#FUNCNAME[@]}; i++)); do
      out+="  #$((i - skip + 1))  ${FUNCNAME[$i]} (${BASH_SOURCE[$i]:-?}:${BASH_LINENO[$((i - 1))]})"$'\n'
    done
    printf '%s' "${out}"
  fi
}

# ---------------------------------------------------------------------------
# Last error accessors
# ---------------------------------------------------------------------------
ab::error::last_code() { printf '%s' "${_AB_LAST_ERROR_CODE}"; }
ab::error::last_msg() { printf '%s' "${_AB_LAST_ERROR_MSG}"; }
ab::error::last_stack() { printf '%s' "${_AB_LAST_ERROR_STACK}"; }
ab::error::clear() {
  _AB_LAST_ERROR_CODE=""
  _AB_LAST_ERROR_MSG=""
  _AB_LAST_ERROR_STACK=""
}

# Check last error matches a specific code
ab::error::is() { [[ "${_AB_LAST_ERROR_CODE}" == "$1" ]]; }

# ---------------------------------------------------------------------------
# Guard: require a command exists or throw
# Usage: ab::error::require_cmd CMDNAME [ERROR_CODE]
# ---------------------------------------------------------------------------
ab::error::require_cmd() {
  local cmd="$1" err="${2:-${AB_ERR_CMD_NOT_FOUND}}"
  if ! command -v "${cmd}" &>/dev/null; then
    ab::error::throw "${err}" "Required command not found: ${cmd}"
    return 1
  fi
}

# Guard: require a file exists and is readable
ab::error::require_file() {
  local path="$1"
  if [[ ! -f "${path}" ]]; then
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "File not found: ${path}"
    return 1
  fi
  if [[ ! -r "${path}" ]]; then
    ab::error::throw "${AB_ERR_FILE_NOT_READABLE}" "File not readable: ${path}"
    return 1
  fi
}

# Guard: require a directory exists
ab::error::require_dir() {
  local path="$1"
  if [[ ! -d "${path}" ]]; then
    ab::error::throw "${AB_ERR_DIR_NOT_FOUND}" "Directory not found: ${path}"
    return 1
  fi
}

# Guard: require a non-empty value
ab::error::require_arg() {
  local name="$1" val="$2"
  if [[ -z "${val}" ]]; then
    ab::error::throw "${AB_ERR_INVALID_ARGS}" "Required argument missing: ${name}"
    return 1
  fi
}

# ---------------------------------------------------------------------------
# Retry helper
# Usage: ab::error::retry MAX_ATTEMPTS DELAY_SEC COMMAND [ARGS...]
# ---------------------------------------------------------------------------
ab::error::retry() {
  local max_attempts="$1" delay="$2"
  shift 2
  local attempt=1 rc=0

  while ((attempt <= max_attempts)); do
    if "$@"; then
      return 0
    fi
    rc=$?
    if ((attempt < max_attempts)); then
      printf '\033[0;33m[retry] attempt %d/%d failed (rc=%d), retrying in %ss...\033[0m\n' \
        "${attempt}" "${max_attempts}" "${rc}" "${delay}" >&2
      sleep "${delay}"
    fi
    attempt=$((attempt + 1))
  done

  ab::error::throw "${AB_ERR_GENERIC}" "Command failed after ${max_attempts} attempts: $*"
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Timeout wrapper
# Usage: ab::error::timeout SECONDS COMMAND [ARGS...]
# Returns AB_ERR_TIMEOUT if the command exceeds the time limit.
# ---------------------------------------------------------------------------
ab::error::timeout() {
  local seconds="$1"
  shift
  local rc=0

  if command -v timeout &>/dev/null; then
    timeout "${seconds}" "$@"
    rc=$?
    if [[ "${rc}" == "124" ]]; then
      ab::error::throw "${AB_ERR_TIMEOUT}" "Command timed out after ${seconds}s: $*"
      return 1
    fi
    return "${rc}"
  else
    # POSIX fallback using background job + kill
    "$@" &
    local pid=$!
    (
      sleep "${seconds}"
      kill "${pid}" 2>/dev/null
    ) &
    local watcher_pid=$!
    wait "${pid}" 2>/dev/null
    rc=$?
    kill "${watcher_pid}" 2>/dev/null
    wait "${watcher_pid}" 2>/dev/null
    if [[ "${rc}" -gt 128 ]]; then
      ab::error::throw "${AB_ERR_TIMEOUT}" "Command timed out after ${seconds}s: $*"
      return 1
    fi
    return "${rc}"
  fi
}

# ---------------------------------------------------------------------------
# Assertion helpers
# ---------------------------------------------------------------------------

ab::error::assert() {
  local condition="$1" msg="${2:-Assertion failed}"
  if ! eval "${condition}" 2>/dev/null; then
    ab::error::throw "${AB_ERR_ASSERTION}" "${msg}: ${condition}"
    return 1
  fi
}

ab::error::assert_eq() {
  local a="$1" b="$2" msg="${3:-Values not equal}"
  if [[ "${a}" != "${b}" ]]; then
    ab::error::throw "${AB_ERR_ASSERTION}" "${msg}: '${a}' != '${b}'"
    return 1
  fi
}

ab::error::assert_ne() {
  local a="$1" b="$2" msg="${3:-Values should not be equal}"
  if [[ "${a}" == "${b}" ]]; then
    ab::error::throw "${AB_ERR_ASSERTION}" "${msg}: '${a}' == '${b}'"
    return 1
  fi
}

ab::error::assert_file() {
  local path="$1"
  ab::error::require_file "${path}"
}

# ---------------------------------------------------------------------------
# Global ERR trap integration (optional — activated by kernel)
# ---------------------------------------------------------------------------
_ab_error_trap_handler() {
  local rc=$? cmd="${BASH_COMMAND:-?}" line="${BASH_LINENO[0]:-?}"
  # Avoid recursion
  [[ "${cmd}" == *"_ab_error_trap_handler"* ]] && return
  [[ "${cmd}" == *"ab::error"* ]] && return
  _AB_LAST_ERROR_CODE="${AB_ERR_GENERIC}"
  _AB_LAST_ERROR_MSG="Command failed [rc=${rc}] at line ${line}: ${cmd}"
  _AB_LAST_ERROR_STACK="$(ab::error::_capture_stack 1)"
  if [[ "${AB_RUNTIME_STRICT:-0}" == "1" ]]; then
    printf '\033[0;31m[ERR TRAP] rc=%d line=%s cmd=%s\033[0m\n' "${rc}" "${line}" "${cmd}" >&2
    if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
      printf '\033[0;90m%s\033[0m\n' "${_AB_LAST_ERROR_STACK}" >&2
    fi
  fi
}

ab::error::install_trap() {
  trap '_ab_error_trap_handler' ERR
  set -o errtrace
  set -o pipefail
}

ab::error::remove_trap() {
  trap - ERR
}
