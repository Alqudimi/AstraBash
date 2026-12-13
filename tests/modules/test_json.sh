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
_t_hdr "security: jq filter injection (2.3.9) — keys travel via --args, never into filter text"

# Pre-fix the jq branch built ".${key}" / "del(.${key})" directly: a key
# like `zzz // $ENV.HOME` executed as an arbitrary jq expression (an
# environment-exfiltration canary printed $HOME on 2026-12-14), and any
# jq build shipping the system() builtin turned the same vector into
# command execution. set/delete were equally corruptible.
if command -v jq >/dev/null 2>&1; then
  _JSON_CANARY="${TMPDIR:-/tmp}/ab_json_canary_jq_$$"

  _GET_OUT="$(ab::json::get '{"a":1}' 'zzz // $ENV.HOME' 2>/dev/null || true)"
  _t_eq "get: jq-expression key degrades to a literal key lookup" "null" "${_GET_OUT}"
  _t_eq "get: environment is not exfiltrated" "null" "${_GET_OUT//$HOME/LEAKED}"

  rm -f "${_JSON_CANARY}"
  ab::json::get '{"a":1}' "a, system(\"touch ${_JSON_CANARY}\")" >/dev/null 2>&1 || true
  [[ ! -e "${_JSON_CANARY}" ]] && _t_ok "get: system() payload executes no code" || _t_fail "get: system() payload executes no code" "no canary" "canary exists"
  rm -f "${_JSON_CANARY}"

  _SET_OUT="$(ab::json::set '{"a":9}' 'zzz, .injected' 'X' 2>/dev/null || true)"
  _SET_FLAT="$(printf '%s' "${_SET_OUT}" | tr -d ' \n')"
  if [[ "${_SET_OUT}" == *'"zzz, "'* && "${_SET_FLAT}" == *'"injected":"X"'* ]]; then
    _t_ok "set: expression key stored as a literal key"
  else
    _t_fail "set: expression key stored as a literal key" 'flat JSON contains "zzz, " and "injected":"X"' "${_SET_FLAT}"
  fi
  _SET_FIRST="$(printf '%s' "${_SET_OUT}" | head -1)"
  _t_eq "set: output is pure JSON (no stray filter output)" "{" "${_SET_FIRST}"

  _DEL_OUT="$(ab::json::delete '{"a":9,"keep":1}' 'keep, .a' 2>/dev/null || true)"
  _DEL_FLAT="$(printf '%s' "${_DEL_OUT}" | tr -d ' \n')"
  if [[ "${_DEL_FLAT}" == *'"a":9'* && "${_DEL_FLAT}" == *'"keep":1'* ]]; then
    _t_ok "delete: expression key deletes nothing unexpected"
  else
    _t_fail "delete: expression key deletes nothing unexpected" 'flat JSON keeps "a":9 and "keep":1' "${_DEL_FLAT}"
  fi

  # Path semantics preserved on the jq backend (dots split, [N] index).
  _t_eq "jq-path: nested dotted key" "Bob" "$(ab::json::get '{"user":{"name":"Bob"}}' 'user.name' 2>/dev/null)"
  _t_eq "jq-path: documented bracket form" "y" "$(ab::json::get '{"items":["x","y"]}' 'items.[1]' 2>/dev/null)"
  _t_eq "jq-path: dash field" "Doe" "$(ab::json::get '{"last-name":"Doe"}' 'last-name' 2>/dev/null)"
  _SETPATH_OUT="$(ab::json::set '{}' 'a.b.c' 1 2>/dev/null)"
  _t_eq "jq-set: intermediate objects created" "1" "$(ab::json::get "${_SETPATH_OUT}" 'a.b.c' 2>/dev/null)"
  _DELNEST_OUT="$(ab::json::delete '{"a":{"b":1,"c":2}}' 'a.b' 2>/dev/null)"
  _t_eq "jq-delete: nested path removed" "2" "$(ab::json::get "${_DELNEST_OUT}" 'a.c' 2>/dev/null)"
  _t_false "jq-delete: sibling untouched" ab::json::has "${_DELNEST_OUT}" 'a.b'
else
  _t_skip "jq filter injection canaries (jq not installed)"
fi

# ---------------------------------------------------------------------------
_t_hdr "security: array_get index and pretty indent (2.3.9) — integer guards"

# The index used to be interpolated into the jq filter and the python
# source; `0 or __import__("os").system("touch canary")` executed code
# on the python backend (canary verified 2026-12-14). The indent was
# interpolated into python/node source the same way. Both now must be
# plain integers, checked before any backend dispatch.
_JSON_CANARY="${TMPDIR:-/tmp}/ab_json_canary_idx_$$"

rm -f "${_JSON_CANARY}"
_array_get_rc=0
ab::json::array_get '["a"]' "0 or __import__(\"os\").system('touch ${_JSON_CANARY}')" >/dev/null 2>&1 || _array_get_rc=$?
[[ ! -e "${_JSON_CANARY}" ]] && _t_ok "array_get: python payload executes no code" || _t_fail "array_get: python payload executes no code" "no canary" "canary exists"
_t_eq "array_get: non-integer index rejected" "1" "${_array_get_rc}"
rm -f "${_JSON_CANARY}"

rm -f "${_JSON_CANARY}"
_pretty_rc=0
ab::json::pretty '{"a":1}' "(1 if False else __import__('os').system('touch ${_JSON_CANARY}'))" >/dev/null 2>&1 || _pretty_rc=$?
[[ ! -e "${_JSON_CANARY}" ]] && _t_ok "pretty: python payload executes no code" || _t_fail "pretty: python payload executes no code" "no canary" "canary exists"
_t_eq "pretty: non-integer indent rejected" "1" "${_pretty_rc}"
rm -f "${_JSON_CANARY}"

rm -f "${_JSON_CANARY}"
_node_pretty_rc=0
ab::json::pretty '{"a":1}' "2) && require(\"child_process\").execSync('touch ${_JSON_CANARY}')" >/dev/null 2>&1 || _node_pretty_rc=$?
[[ ! -e "${_JSON_CANARY}" ]] && _t_ok "pretty: node payload executes no code" || _t_fail "pretty: node payload executes no code" "no canary" "canary exists"
_t_eq "pretty: node-style indent rejected" "1" "${_node_pretty_rc}"
rm -f "${_JSON_CANARY}"

# Valid integers still work on every backend.
if command -v python3 >/dev/null 2>&1; then
  _ab_json_backend() { printf 'python3'; }
  _t_eq "pretty: python backend indent 4" '{"a":1}' "$(ab::json::pretty '{"a":1}' 4 2>/dev/null | tr -d ' \n')"
  _t_eq "array_get: python backend negative index" "c" "$(ab::json::array_get '["a","b","c"]' -1 2>/dev/null)"
  _ab_json_backend() {
    ab::capability::get "json" 2>/dev/null || printf 'none'
  }
else
  _t_skip "pretty/array_get python-backend checks (python3 not installed)"
fi

if command -v node >/dev/null 2>&1; then
  _ab_json_backend() { printf 'node'; }
  _t_eq "pretty: node backend indent 4" '{"a":1}' "$(ab::json::pretty '{"a":1}' 4 2>/dev/null | tr -d ' \n')"
  _ab_json_backend() {
    ab::capability::get "json" 2>/dev/null || printf 'none'
  }
else
  _t_skip "pretty node-backend checks (node not installed)"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
