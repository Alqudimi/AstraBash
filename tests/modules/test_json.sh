#!/usr/bin/env bash
# =============================================================================
# Test Suite: json module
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
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import json

_JSON_OBJ='{"name":"Alice","age":30,"active":true,"score":9.5}'
_JSON_ARR='["apple","banana","cherry"]'
_JSON_NESTED='{"user":{"name":"Bob","role":"admin"},"count":5}'

BACKEND="$(ab::capability::get json 2>/dev/null || echo none)"

# ---------------------------------------------------------------------------
_t_hdr "validate"

_t_true "validate: valid object" ab::json::validate "${_JSON_OBJ}"
_t_true "validate: valid array" ab::json::validate "${_JSON_ARR}"
_t_false "validate: invalid json" ab::json::validate "{bad json}"

# ---------------------------------------------------------------------------
_t_hdr "get"

NAME="$(ab::json::get "${_JSON_OBJ}" "name" 2>/dev/null)"
_t_eq "get: string value" "Alice" "${NAME}"

AGE="$(ab::json::get "${_JSON_OBJ}" "age" 2>/dev/null)"
_t_eq "get: number value" "30" "${AGE}"

ROLE="$(ab::json::get "${_JSON_NESTED}" "user.name" 2>/dev/null)"
if [[ -n "${ROLE}" ]]; then
  _t_eq "get: nested key" "Bob" "${ROLE}"
else
  _t_skip "get: nested key (backend may not support dot notation)"
fi

# ---------------------------------------------------------------------------
_t_hdr "has"

_t_true "has: existing key" ab::json::has "${_JSON_OBJ}" "name"
_t_false "has: missing key" ab::json::has "${_JSON_OBJ}" "nonexistent_key_xyz"

# ---------------------------------------------------------------------------
_t_hdr "keys / length"

LEN="$(ab::json::length "${_JSON_OBJ}" 2>/dev/null)"
_t_true "length: object has keys" test "${LEN:-0}" -ge 1

ARR_LEN="$(ab::json::length "${_JSON_ARR}" 2>/dev/null)"
_t_eq "length: array of 3" "3" "${ARR_LEN}"

KEYS="$(ab::json::keys "${_JSON_OBJ}" 2>/dev/null)"
_t_true "keys: returns results" test -n "${KEYS}"
[[ "${KEYS}" == *"name"* ]] && _t_ok "keys: contains 'name'" || _t_fail "keys: contains 'name'" "contains 'name'" "not found in: ${KEYS:0:60}"

# ---------------------------------------------------------------------------
_t_hdr "pretty / compact"

PRETTY="$(ab::json::pretty "${_JSON_OBJ}" 2 2>/dev/null)"
_t_true "pretty: non-empty output" test -n "${PRETTY}"

COMPACT="$(ab::json::compact "${_JSON_OBJ}" 2>/dev/null)"
_t_true "compact: non-empty" test -n "${COMPACT}"
# Compact should not have newlines
COMPACT_LINES="$(printf '%s' "${COMPACT}" | wc -l | tr -d ' ')"
_t_eq "compact: single line" "0" "${COMPACT_LINES}"

# ---------------------------------------------------------------------------
_t_hdr "encode_string"

ENC="$(ab::json::encode_string 'say "hello"')"
_t_eq "encode_string: wraps in quotes" '"say \"hello\""' "${ENC}"
ENC2="$(ab::json::encode_string 'simple')"
_t_eq "encode_string: simple value" '"simple"' "${ENC2}"

# ---------------------------------------------------------------------------
_t_hdr "set / delete (backend-dependent)"

if [[ "${BACKEND}" == "none" ]]; then
  _t_skip "set/delete: no JSON backend available"
else
  UPDATED="$(ab::json::set "${_JSON_OBJ}" "name" "Charlie" 2>/dev/null)"
  NEW_NAME="$(ab::json::get "${UPDATED}" "name" 2>/dev/null)"
  _t_eq "set: updates value" "Charlie" "${NEW_NAME}"

  DELETED="$(ab::json::delete "${_JSON_OBJ}" "age" 2>/dev/null)"
  _t_false "delete: key removed" ab::json::has "${DELETED}" "age"
fi

# ---------------------------------------------------------------------------
_t_hdr "array operations (backend-dependent)"

if [[ "${BACKEND}" == "none" ]]; then
  _t_skip "array_push/get: no JSON backend available"
else
  PUSHED="$(ab::json::array_push "${_JSON_ARR}" "durian" 2>/dev/null)"
  NEW_LEN="$(ab::json::length "${PUSHED}" 2>/dev/null)"
  _t_eq "array_push: length increases to 4" "4" "${NEW_LEN}"

  ELEM="$(ab::json::array_get "${_JSON_ARR}" 1 2>/dev/null)"
  _t_eq "array_get: index 1" "banana" "${ELEM}"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
