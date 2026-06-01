#!/usr/bin/env bash
# =============================================================================
# Test Suite: os module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import os

TESTS_PASSED=0
TESTS_FAILED=0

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
  local n="$1"
  shift
  ("$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ---------------------------------------------------------------------------
_t_hdr "OS name and family"

NAME="$(ab::os::name)"
[[ -n "${NAME}" ]] && _t_ok "name is non-empty: ${NAME}" || _t_fail "name is non-empty"

FAMILY="$(ab::os::family)"
[[ "${FAMILY}" == "linux" || "${FAMILY}" == "darwin" || "${FAMILY}" == "windows" || "${FAMILY}" == "unknown" ]] &&
  _t_ok "family is valid: ${FAMILY}" || _t_fail "family is valid" "linux|darwin|windows" "${FAMILY}"

ARCH="$(ab::os::arch)"
[[ -n "${ARCH}" ]] && _t_ok "arch is non-empty: ${ARCH}" || _t_fail "arch is non-empty"

# ---------------------------------------------------------------------------
_t_hdr "OS type predicates"

# These should be mutually exclusive (at most one true)
IS_LINUX=0 IS_MACOS=0 IS_WIN=0
ab::os::is_linux && IS_LINUX=1 || true
ab::os::is_macos && IS_MACOS=1 || true
ab::os::is_windows && IS_WIN=1 || true

_t_ok "OS predicate determined (linux=${IS_LINUX} macos=${IS_MACOS} win=${IS_WIN})"

# Sanity: at most one should be true
TOTAL=$((IS_LINUX + IS_MACOS + IS_WIN))
[[ "${TOTAL}" -le 1 ]] && _t_ok "at most one OS type is true" ||
  _t_fail "at most one OS type" "1" "${TOTAL}"

# ---------------------------------------------------------------------------
_t_hdr "CI detection"

ENV_TYPE="$(ab::os::env_type)"
[[ -n "${ENV_TYPE}" ]] && _t_ok "env_type returned: ${ENV_TYPE}" || _t_fail "env_type non-empty"

CI_NAME="$(ab::os::ci_name)"
if ab::os::is_ci; then
  _t_ok "is_ci: true — CI name: ${CI_NAME}"
else
  _t_eq "ci_name: none when not CI" "none" "${CI_NAME}"
fi

# ---------------------------------------------------------------------------
_t_hdr "Package manager"

PM="$(ab::os::package_manager)"
[[ -n "${PM}" ]] && _t_ok "package_manager returned: ${PM}" || _t_fail "package_manager non-empty"

# ---------------------------------------------------------------------------
_t_hdr "System resources"

CORES="$(ab::os::cpu_cores)"
[[ "${CORES}" =~ ^[0-9]+$ ]] && ((CORES >= 1)) &&
  _t_ok "cpu_cores: ${CORES}" || _t_fail "cpu_cores >= 1" ">=1" "${CORES}"

MEM="$(ab::os::total_memory)"
[[ "${MEM}" =~ ^[0-9]+$ ]] &&
  _t_ok "total_memory: ${MEM} bytes" || _t_fail "total_memory is numeric"

# ---------------------------------------------------------------------------
_t_hdr "User and environment"

USER_NAME="$(ab::os::user)"
[[ -n "${USER_NAME}" ]] && _t_ok "user: ${USER_NAME}" || _t_fail "user non-empty"

HOME_DIR="$(ab::os::home)"
[[ -n "${HOME_DIR}" ]] && _t_ok "home: ${HOME_DIR}" || _t_fail "home non-empty"

SHELL_PATH="$(ab::os::shell)"
[[ -n "${SHELL_PATH}" ]] && _t_ok "shell: ${SHELL_PATH}" || _t_fail "shell non-empty"

# ---------------------------------------------------------------------------
_t_hdr "Init system"

INIT="$(ab::os::init_system)"
[[ -n "${INIT}" ]] && _t_ok "init_system: ${INIT}" || _t_fail "init_system non-empty"

# ---------------------------------------------------------------------------
_t_hdr "Container detection"

IS_CONTAINER="$(ab::os::is_container && printf 'true' || printf 'false')"
_t_ok "is_container check ran: ${IS_CONTAINER}"
IS_DOCKER="$(ab::os::is_docker && printf 'true' || printf 'false')"
_t_ok "is_docker check ran: ${IS_DOCKER}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
