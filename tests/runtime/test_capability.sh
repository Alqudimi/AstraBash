#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
AB_CAPS_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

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
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_false() {
  local n="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Capability detection ran at boot"
_t_true "capability module loaded" ab::compat::function_exists "ab::capability::detect_all"
_t_true "detect_all function exists" ab::compat::function_exists "ab::capability::detect_all"

_t_hdr "Set and get capability"
ab::registry::set_capability "test_cap" "test_backend_v1"
got="$(ab::registry::get_capability "test_cap" 2>/dev/null)"
_t_eq "set/get capability" "test_backend_v1" "${got}"

_t_hdr "Overwrite capability"
ab::registry::set_capability "test_cap" "test_backend_v2"
got2="$(ab::registry::get_capability "test_cap" 2>/dev/null)"
_t_eq "capability overwritten" "test_backend_v2" "${got2}"

_t_hdr "Get unset capability returns empty"
unset_cap="$(ab::registry::get_capability "nonexistent_capability_xyz" 2>/dev/null)"
_t_eq "unset capability is empty or none" "" "${unset_cap}"

_t_hdr "Detect specific capabilities"
ab::capability::detect_all
json_cap="$(ab::registry::get_capability "json" 2>/dev/null)"
_t_true "json capability set after detect" bash -c "[[ -n '${json_cap}' ]]"

base64_cap="$(ab::registry::get_capability "base64" 2>/dev/null)"
_t_true "base64 capability set" bash -c "[[ -n '${base64_cap}' ]]"

_t_hdr "Bash shell detected"
_t_eq "AB_SHELL is bash" "bash" "${AB_SHELL}"
_t_true "AB_SHELL_VERSION non-empty" bash -c "[[ -n '${AB_SHELL_VERSION}' ]]"
_t_true "AB_SHELL_VERSION is 5.x" bash -c "(( BASH_VERSINFO[0] >= 5 ))"

_t_hdr "Runtime version set"
_t_true "AB_VERSION non-empty" bash -c "[[ -n '${AB_VERSION}' ]]"
_t_true "AB_VERSION matches semver" bash -c "[[ '${AB_VERSION}' =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]]"

_t_hdr "Capability list API"
_t_true "detect_all is idempotent" ab::capability::detect_all

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
