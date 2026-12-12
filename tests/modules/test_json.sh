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
_t_hdr "security: python/node backends — data via argv, never interpolated (2.3.8)"

# Pre-fix, a VALUE like `x'; import os; os.system(...); 'y` escaped the
# python string in ab::json::set / delete / array_push / merge, and a KEY
# escaped it in ab::json::get — arbitrary code execution (verified with a
# canary file on 2026-12-13). The runners now pass data via sys.argv.
if command -v python3 >/dev/null 2>&1; then
  # Force the python backend for this section only.
  _ab_json_backend() { printf 'python3'; }

  _JSON_CANARY="${TMPDIR:-/tmp}/ab_json_canary_$$"

  rm -f "${_JSON_CANARY}"
  ab::json::set '{"a":1}' "k" "x'; import os; os.system('touch ${_JSON_CANARY}'); 'y" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "set: adversarial value executes no code" || _t_fail "set: adversarial value executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  ab::json::get '{"a":1}' "a']; import os; os.system('touch ${_JSON_CANARY}'); #" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "get: adversarial key executes no code" || _t_fail "get: adversarial key executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  ab::json::delete '{"a":1}' "a', None); import os; os.system('touch ${_JSON_CANARY}'); #" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "delete: adversarial key executes no code" || _t_fail "delete: adversarial key executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  ab::json::array_push '["a"]' "x'; import os; os.system('touch ${_JSON_CANARY}'); 'y" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "array_push: adversarial value executes no code" || _t_fail "array_push: adversarial value executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  ab::json::merge '{}' "'''); import os; os.system('touch ${_JSON_CANARY}'); #" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "merge: adversarial json executes no code" || _t_fail "merge: adversarial json executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  # Data integrity with adversarial keys/values: stored and read back verbatim.
  _SET_OUT="$(_ab_json_run_set_python '{"a":1}' k "quote'semi:colon" python3)"
  _t_eq "set: adversarial value round-trips verbatim" "quote'semi:colon" \
    "$(ab::json::get "${_SET_OUT}" k 2>/dev/null || true)"
  _SET_OUT="$(_ab_json_run_set_python '{"a":1}' "key'with'quotes" v python3)"
  _t_eq "set: adversarial key round-trips verbatim" "v" \
    "$(ab::json::get "${_SET_OUT}" "key'with'quotes" 2>/dev/null || true)"

  # Path-runner semantics preserved (string key / [N] index / nested).
  _t_eq "py-path: string key" "Alice" "$(_ab_json_run_python_path '{"name":"Alice"}' python3 name)"
  _t_eq "py-path: [N] index" "b" "$(_ab_json_run_python_path '{"items":["a","b"]}' python3 items "[1]")"
  _t_eq "py-path: nested" "v" "$(_ab_json_run_python_path '{"nested":{"deep":"v"}}' python3 nested deep)"

  # has() must answer "not found" instead of aborting under set -e.
  _has_rc=0
  ab::json::has '{"a":1}' "definitely_missing_key_$$" || _has_rc=$?
  _t_eq "has: python backend missing key -> rc 1 (no abort)" "1" "${_has_rc}"

  # to_env with an invalid identifier warns+skips instead of aborting.
  ab::json::to_env '{"bad-key": "v", "GOOD_KEY": "w"}' "TE_"
  _t_eq "to_env: invalid identifier skipped, valid exported" "w" "${TE_GOOD_KEY:-}"

  # Restore the real backend selector (the module's original definition).
  _ab_json_backend() {
    ab::capability::get "json" 2>/dev/null || printf 'none'
  }
else
  _t_skip "python-backend injection canaries (python3 not installed)"
fi

if command -v node >/dev/null 2>&1; then
  _t_eq "node-path: string key" "Alice" "$(_ab_json_run_node_path '{"name":"Alice"}' name)"
  _t_eq "node-path: string index" "b" "$(_ab_json_run_node_path '{"items":["a","b"]}' items 1)"
  _t_eq "node-path: nested" "v" "$(_ab_json_run_node_path '{"nested":{"deep":"v"}}' nested deep)"
else
  _t_skip "node-path runners (node not installed)"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
