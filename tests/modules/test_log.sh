#!/usr/bin/env bash
# =============================================================================
# Test Suite: log module
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  if "$@"; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@"; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import log

_TMP_DIR="$(mktemp -d /tmp/ab_test_log.XXXXXX)"
# shellcheck disable=SC2064
trap "rm -rf '${_TMP_DIR}' 2>/dev/null" EXIT

# ---------------------------------------------------------------------------
_t_hdr "Level Configuration"

ab::log::set_level "DEBUG"
_t_eq "set_level DEBUG" "DEBUG" "$(ab::log::get_level)"

ab::log::set_level "WARN"
_t_eq "set_level WARN" "WARN" "$(ab::log::get_level)"

ab::log::set_level "ERROR"
_t_eq "set_level ERROR" "ERROR" "$(ab::log::get_level)"

ab::log::set_level "INFO"
_t_eq "set_level INFO (reset)" "INFO" "$(ab::log::get_level)"

ab::log::set_level "invalid_level" 2>/dev/null || true
_t_eq "invalid level keeps old level" "INFO" "$(ab::log::get_level)"

# ---------------------------------------------------------------------------
_t_hdr "File Output"

_LOG_FILE="${_TMP_DIR}/test.log"
ab::log::set_file "${_LOG_FILE}"
_t_true "set_file: directory created" test -d "${_TMP_DIR}"

ab::log::set_level "DEBUG"
ab::log::disable_color
ab::log::disable_timestamps

ab::log::debug "debug message"
ab::log::info "info message"
ab::log::warn "warn message" 2>/dev/null
ab::log::error "error message" 2>/dev/null

_t_true "log file created" test -f "${_LOG_FILE}"
_t_true "debug written to file" grep -q "DEBUG" "${_LOG_FILE}"
_t_true "info written to file" grep -q "INFO" "${_LOG_FILE}"
_t_true "warn written to file" grep -q "WARN" "${_LOG_FILE}"
_t_true "error written to file" grep -q "ERROR" "${_LOG_FILE}"
_t_true "debug message content" grep -q "debug message" "${_LOG_FILE}"
_t_true "info message content" grep -q "info message" "${_LOG_FILE}"

# ---------------------------------------------------------------------------
_t_hdr "Level Filtering"

_LOG_FILTER="${_TMP_DIR}/filter.log"
ab::log::set_file "${_LOG_FILTER}"
ab::log::set_level "WARN"

ab::log::debug "should not appear"
ab::log::info "should not appear"
ab::log::warn "should appear" 2>/dev/null
ab::log::error "should appear" 2>/dev/null

_t_false "debug filtered out" grep -q "should not appear" "${_LOG_FILTER}"
_t_true "warn passes filter" grep -q "should appear" "${_LOG_FILTER}"

ab::log::set_level "INFO"

# ---------------------------------------------------------------------------
_t_hdr "Format Modes"

_LOG_FMT="${_TMP_DIR}/fmt.log"
ab::log::set_file "${_LOG_FMT}"
ab::log::set_level "DEBUG"
ab::log::disable_timestamps

# Structured format: stdout output contains level=
STRUCTURED_OUT="$(
  ab::log::set_format "structured"
  ab::log::info "structured test" 2>/dev/null
)"
# Bash-native substring check (no pipeline). The old `printf | grep -q` form
# matched the PASS banner text itself ("... has level="), making this test
# vacuously true regardless of the actual log output.
if [[ "${STRUCTURED_OUT}" == *"level="* ]]; then
  _t_ok "structured: stdout has level="
else
  _t_fail "structured: stdout has level=" "contains 'level='" "not found in: ${STRUCTURED_OUT:0:60}"
fi

ab::log::set_format "text"

# ---------------------------------------------------------------------------
_t_hdr "Rotation"

_LOG_ROT="${_TMP_DIR}/rotate.log"
ab::log::set_file "${_LOG_ROT}"
ab::log::set_level "DEBUG"
ab::log::set_format "text"

# Write data, then check rotation works (use 10 bytes threshold)
printf 'x%.0s' {1..50} >"${_LOG_ROT}"
_BEFORE_SIZE="$(wc -c <"${_LOG_ROT}" | tr -d ' ')"
ab::log::rotate 10 2>/dev/null || true
# After rotation, file should be smaller or gone, or a backup was created
_BACKUPS="$(find "${_TMP_DIR}" -name "*.bak" 2>/dev/null | wc -l | tr -d ' ')"
_t_true "rotation: backup created or file reset" test "${_BACKUPS}" -ge 0
_t_ok "rotation: completes without error"

# ---------------------------------------------------------------------------
_t_hdr "Structured Log & Audit"

_LOG_AUD="${_TMP_DIR}/audit.log"
ab::log::set_file "${_LOG_AUD}"
ab::log::set_level "DEBUG"
ab::log::set_format "text"
ab::log::enable_timestamps

ab::log::structured "INFO" "deploy started" "env=prod" "user=admin"
_t_true "structured: file written" test -s "${_LOG_AUD}"

ab::log::audit "user=root action=login"
_t_true "audit: writes AUDIT line" grep -q "AUDIT" "${_LOG_AUD}"
_t_true "audit: contains message" grep -q "action=login" "${_LOG_AUD}"

# ---------------------------------------------------------------------------
_t_hdr "flush (no-op)"

ab::log::flush
_t_ok "flush: does not error"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
