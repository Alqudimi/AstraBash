#!/usr/bin/env bash
# =============================================================================
# Tests: modules/mutex — named mutex system
# =============================================================================
set -euo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
AB_CACHE_DIR="${TMPDIR:-/tmp}/ab_test_mutex_$$"
AB_MUTEX_DIR="${AB_CACHE_DIR}/mutex"
export AB_CACHE_DIR AB_MUTEX_DIR
# shellcheck source=../../runtime/compat.sh
source "${AB_ROOT_DIR}/runtime/compat.sh"
# shellcheck source=../../modules/mutex/mutex.sh
source "${AB_ROOT_DIR}/modules/mutex/mutex.sh"

_PASS=0 _FAIL=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    printf '  \033[0;32mPASS\033[0m  %s\n' "${desc}"
    ((_PASS++)) || true
  else
    printf '  \033[0;31mFAIL\033[0m  %s\n        expected: %q\n        actual:   %q\n' \
      "${desc}" "${expected}" "${actual}"
    ((_FAIL++)) || true
  fi
}

assert_true() {
  local desc="$1"
  shift
  if "$@"; then
    printf '  \033[0;32mPASS\033[0m  %s\n' "${desc}"
    ((_PASS++)) || true
  else
    printf '  \033[0;31mFAIL\033[0m  %s\n' "${desc}"
    ((_FAIL++)) || true
  fi
}

assert_false() {
  local desc="$1"
  shift
  if ! "$@"; then
    printf '  \033[0;32mPASS\033[0m  %s\n' "${desc}"
    ((_PASS++)) || true
  else
    printf '  \033[0;31mFAIL\033[0m  %s\n' "${desc}"
    ((_FAIL++)) || true
  fi
}

printf '\n\033[1;34m── mutex module tests ──\033[0m\n\n'
mkdir -p "${AB_MUTEX_DIR}"

# Test: acquire and release
ab::mutex::acquire "test_lock" 5
assert_true "is_held after acquire" ab::mutex::is_held "test_lock"
ab::mutex::release "test_lock"
assert_false "not held after release" ab::mutex::is_held "test_lock"

# Test: try_acquire
ab::mutex::try_acquire "try_lock"
assert_true "try_acquire succeeds on free lock" ab::mutex::is_held "try_lock"
assert_false "try_acquire fails on held lock" ab::mutex::try_acquire "try_lock"
ab::mutex::release "try_lock"

# Test: owner returns our PID
ab::mutex::acquire "owner_lock" 5
assert_eq "owner: our pid" "$$" "$(ab::mutex::owner 'owner_lock')"
ab::mutex::release "owner_lock"
assert_eq "owner: 0 when free" "0" "$(ab::mutex::owner 'owner_lock')"

# Test: with — scoped execution
_test_with_ran=0
_test_with_fn() { _test_with_ran=1; }
ab::mutex::with "with_lock" 5 _test_with_fn
assert_eq "with: function ran" "1" "${_test_with_ran}"
assert_false "with: lock released after" ab::mutex::is_held "with_lock"

# Test: with — error propagation
_test_with_err() { return 42; }
ab::mutex::with "err_lock" 5 _test_with_err || rc=$?
assert_eq "with: propagates exit code" "42" "${rc:-0}"
assert_false "with: lock released on error" ab::mutex::is_held "err_lock"

# Test: release_all
ab::mutex::acquire "rl_1" 5
ab::mutex::acquire "rl_2" 5
ab::mutex::release_all
assert_false "release_all: rl_1 freed" ab::mutex::is_held "rl_1"
assert_false "release_all: rl_2 freed" ab::mutex::is_held "rl_2"

# Test: timeout
ab::mutex::acquire "timeout_lock" 5
rc=0
ab::mutex::acquire "timeout_lock" 1 2>/dev/null || rc=$?
assert_eq "acquire: timeout returns non-zero" "1" "${rc}"
ab::mutex::release "timeout_lock"

# Test: stderr message prefix is the full "[mutex]" tag (2.3.22 regression).
# Both user-facing messages (timeout on acquire, refused release) shipped
# with a truncated "utex]" prefix from the initial commit until 2.3.22;
# every other module prints "[name] ...", so the exact bytes matter here.
# Scenarios are the documented refusal path: a subshell acquires and exits
# without releasing, then the parent's release is refused (no registry
# token); and a contested acquire that hits the timeout.
ab::mutex::acquire "prefix_lock" 5
( ab::mutex::acquire "prefix_orphan" 5 ) >/dev/null 2>&1
release_err="$(ab::mutex::release "prefix_orphan" 2>&1 >/dev/null || true)"
timeout_err="$(ab::mutex::acquire "prefix_lock" 1 2>&1 >/dev/null || true)"
ab::mutex::release "prefix_lock"
check_prefix() {  # check_prefix <description> <captured-stderr>
  if [[ "${2}" == "[mutex]"* ]]; then
    printf '  PASS  %s\n' "${1}"
    ((_PASS++)) || true
  else
    printf '  FAIL  %s (got: %q)\n' "${1}" "${2}"
    ((_FAIL++)) || true
  fi
}
check_prefix "stderr prefix: release refusal starts with [mutex]" "${release_err}"
check_prefix "stderr prefix: acquire timeout starts with [mutex]" "${timeout_err}"

# Test: list output (at least doesn't crash)
ab::mutex::acquire "list_lock" 5
list_out="$(ab::mutex::list)"
[[ "${list_out}" == *"list_lock"* ]] &&
  {
    printf '  \033[0;32mPASS\033[0m  list: shows active mutex\n'
    ((_PASS++)) || true
  } ||
  {
    printf '  \033[0;31mFAIL\033[0m  list: unexpected output: %q\n' "${list_out}"
    ((_FAIL++)) || true
  }
ab::mutex::release "list_lock"

# Cleanup temp dir
rm -rf "${AB_CACHE_DIR}"

printf '\n  Tests: \033[0;32m%d passed\033[0m, \033[0;31m%d failed\033[0m\n\n' "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
