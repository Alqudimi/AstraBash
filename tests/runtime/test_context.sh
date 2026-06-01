#!/usr/bin/env bash
# =============================================================================
# Tests: runtime/context module
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_PASS=0
_FAIL=0
_ok() {
  printf "\033[0;32m  ✔ %s\033[0m\n" "$*"
  _PASS=$((_PASS + 1))
}
_fail() {
  printf "\033[0;31m  ✖ %s\033[0m\n" "$*"
  _FAIL=$((_FAIL + 1))
}
_sect() { printf "\n\033[1;36m── %s ──\033[0m\n" "$*"; }

AB_BOOT_MODE=minimal source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/runtime/context.sh"

_sect "context: initial state"
depth="$(ab::context::depth)"
[[ "${depth}" -eq 0 ]] && _ok "initial depth = 0" || _fail "initial depth wrong: ${depth}"

frame="$(ab::context::frame_name)"
[[ "${frame}" == "(empty)" ]] && _ok "empty stack frame name = (empty)" || _fail "empty frame name wrong: ${frame}"

_sect "context: push / pop"
ab::context::push "request"
depth="$(ab::context::depth)"
[[ "${depth}" -eq 1 ]] && _ok "depth = 1 after push" || _fail "depth wrong: ${depth}"

frame="$(ab::context::frame_name)"
[[ "${frame}" == "request" ]] && _ok "frame name = request" || _fail "frame name wrong: ${frame}"

ab::context::pop
depth="$(ab::context::depth)"
[[ "${depth}" -eq 0 ]] && _ok "depth = 0 after pop" || _fail "depth after pop wrong: ${depth}"

_sect "context: set / get"
ab::context::push "test-frame" "trace_id" "abc123" "user_id" "42"
val="$(ab::context::get "trace_id")"
[[ "${val}" == "abc123" ]] && _ok "get trace_id = abc123 (from push init)" || _fail "get trace_id wrong: ${val}"

val="$(ab::context::get "user_id")"
[[ "${val}" == "42" ]] && _ok "get user_id = 42 (from push init)" || _fail "get user_id wrong: ${val}"

ab::context::set "extra" "hello"
val="$(ab::context::get "extra")"
[[ "${val}" == "hello" ]] && _ok "set + get extra = hello" || _fail "set+get failed: ${val}"

ab::context::pop

_sect "context: has"
ab::context::push "has-test" "present" "yes"
ab::context::has "present" && _ok "has returns true for existing key" || _fail "has false for existing key"
ab::context::has "nonexistent_key_xyz" && _fail "has should return false for missing" || _ok "has correctly false for missing"
ab::context::pop

_sect "context: unset"
ab::context::push "unset-test"
ab::context::set "to_remove" "value"
ab::context::unset "to_remove"
ab::context::has "to_remove" && _fail "key should not exist after unset" || _ok "key gone after unset"
ab::context::pop

_sect "context: lexical scoping (stack walk)"
ab::context::push "outer" "scope_key" "outer_val"
ab::context::push "inner"
# Should find outer_val by walking the stack
val="$(ab::context::get "scope_key")"
[[ "${val}" == "outer_val" ]] && _ok "inner frame sees outer frame's key (lexical scope)" || _fail "lexical scope failed: ${val}"
# Inner set should shadow outer
ab::context::set "scope_key" "inner_val"
val="$(ab::context::get "scope_key")"
[[ "${val}" == "inner_val" ]] && _ok "inner frame shadows outer key" || _fail "shadowing failed: ${val}"
ab::context::pop
# After pop, outer value should be visible again
val="$(ab::context::get "scope_key")"
[[ "${val}" == "outer_val" ]] && _ok "after pop, outer value restored" || _fail "restore failed: ${val}"
ab::context::pop

_sect "context: with scoped execution"
_test_fn_ok() {
  ab::context::set "in_with" "yes"
  local v
  v="$(ab::context::get "in_with")"
  [[ "${v}" == "yes" ]]
}
ab::context::with "scoped" _test_fn_ok
[[ "$(ab::context::depth)" -eq 0 ]] && _ok "with: depth returns to 0 after execution" || _fail "with: depth wrong"
ab::context::has "in_with" && _fail "with: context should be cleaned up" || _ok "with: context cleaned up after execution"

_sect "context: with propagates exit code"
_always_fail_fn() { return 7; }
ab::context::with "fail-test" _always_fail_fn 2>/dev/null && _fail "with: should propagate failure" || rc=$?
[[ "${rc:-0}" -eq 7 ]] && _ok "with: propagates exit code 7" || _fail "with: exit code wrong: ${rc:-?}"
[[ "$(ab::context::depth)" -eq 0 ]] && _ok "with: depth = 0 even after failure" || _fail "with: depth wrong after failure"

_sect "context: nested frames"
ab::context::push "level1" "k1" "v1"
ab::context::push "level2" "k2" "v2"
ab::context::push "level3" "k3" "v3"
[[ "$(ab::context::depth)" -eq 3 ]] && _ok "3 frames deep" || _fail "depth wrong"
[[ "$(ab::context::get "k1")" == "v1" ]] && _ok "can see level1 from level3" || _fail "cross-frame lookup failed"
ab::context::pop
ab::context::pop
ab::context::pop

_sect "context: clear"
ab::context::push "a"
ab::context::push "b"
ab::context::push "c"
ab::context::clear
[[ "$(ab::context::depth)" -eq 0 ]] && _ok "clear resets depth to 0" || _fail "clear failed: depth=$(ab::context::depth)"

_sect "context: dump (no crash)"
ab::context::push "dump-test" "key" "value"
ab::context::dump 2>/dev/null
_ok "dump executes without error"
ab::context::pop

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
