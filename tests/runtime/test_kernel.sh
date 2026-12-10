#!/usr/bin/env bash
# =============================================================================
# Test Suite: Runtime Kernel
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

# Find project root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Load the test framework helpers
_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔ PASS\033[0m  %s\n' "$1"
}

_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖ FAIL\033[0m  %s\n' "$1"
  [[ -n "${2:-}" ]] && printf '         Expected: %s\n' "${2}"
  [[ -n "${3:-}" ]] && printf '         Got:      %s\n' "${3}"
}

_t_skip() {
  TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
  printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"
}

_t_assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "${expected}" "${actual}"
  fi
}

_t_assert_true() {
  local name="$1"
  shift
  if "$@" 2>/dev/null; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "command to succeed" "command failed: $*"
  fi
}

_t_assert_false() {
  local name="$1"
  shift
  if ! "$@" 2>/dev/null; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "command to fail" "command succeeded: $*"
  fi
}

# Helper predicates (callable as commands, unlike [[ ]])
_t_matches_integer() { [[ "$1" =~ ^[0-9]+$ ]]; }
_t_gt() { [[ "$1" -gt "$2" ]]; }

_t_header() {
  printf '\n\033[1;36m══ %s ══\033[0m\n' "$1"
}

# ---------------------------------------------------------------------------
# Load the runtime
# ---------------------------------------------------------------------------
printf '\033[1;36mLoading AstraBash runtime...\033[0m\n'

AB_BOOT_MODE="scan"
AB_RUNTIME_DEBUG=0
AB_PROFILER_ENABLED=0
AB_PLUGINS_ENABLED=0 # Disable plugins for isolated unit tests

# shellcheck source=../../astrabash.sh
source "${AB_ROOT_DIR}/astrabash.sh" || {
  printf '\033[0;31mFATAL: Could not load astrabash.sh\033[0m\n'
  exit 1
}

printf '\033[0;32mRuntime loaded successfully\033[0m\n'

# ---------------------------------------------------------------------------
# Test: Compat Layer
# ---------------------------------------------------------------------------
_t_header "Compat Layer"

_t_assert_true "AB_SHELL is set" test -n "${AB_SHELL}"
_t_assert_true "AB_SHELL_VERSION is set" test -n "${AB_SHELL_VERSION}"
_t_assert_true "AB_SHELL is bash or zsh" test "${AB_SHELL}" = "bash" -o "${AB_SHELL}" = "zsh"

# Test hrtime functions
TS="$(ab::compat::hrtime_ms)"
_t_assert_true "hrtime_ms returns integer" _t_matches_integer "${TS}"

NS="$(ab::compat::hrtime_ns)"
_t_assert_true "hrtime_ns returns integer" _t_matches_integer "${NS}"
_t_assert_true "hrtime_ns > hrtime_ms" _t_gt "${NS}" "${TS}"

# Test assoc array portability
ab::compat::declare_assoc _TEST_ASSOC
ab::compat::assoc_set _TEST_ASSOC "key1" "value1"
_t_assert_eq "assoc_set/get" "value1" "$(ab::compat::assoc_get _TEST_ASSOC "key1")"
_t_assert_true "assoc_has returns true for existing key" ab::compat::assoc_has _TEST_ASSOC "key1"
_t_assert_false "assoc_has returns false for missing key" ab::compat::assoc_has _TEST_ASSOC "missing_key"
ab::compat::assoc_unset _TEST_ASSOC "key1"
_t_assert_false "assoc_has after unset" ab::compat::assoc_has _TEST_ASSOC "key1"

# Test function_exists
_t_assert_true "function_exists: known function" ab::compat::function_exists "ab::compat::hrtime_ms"
_t_assert_false "function_exists: unknown function" ab::compat::function_exists "_ab_nonexistent_fn_12345"

# ---------------------------------------------------------------------------
# Test: Registry
# ---------------------------------------------------------------------------
_t_header "Registry"

ab::registry::register_module "test_mod_a" "/tmp/test_a"
_t_assert_true "register_module: is_registered" ab::registry::is_registered "test_mod_a"
_t_assert_false "is_registered false for unknown" ab::registry::is_registered "nonexistent_mod_xyz"

_t_assert_eq "module_path after register" "/tmp/test_a" "$(ab::registry::module_path "test_mod_a")"
_t_assert_false "is_loaded before mark" ab::registry::is_loaded "test_mod_a"

ab::registry::mark_loaded "test_mod_a"
_t_assert_true "is_loaded after mark" ab::registry::is_loaded "test_mod_a"

ab::registry::set_deps "test_mod_a" "dep1" "dep2"
_t_assert_eq "get_deps" "dep1 dep2" "$(ab::registry::get_deps "test_mod_a")"

ab::registry::set_exports "test_mod_a" "fn_a" "fn_b"
_t_assert_eq "get_exports" "fn_a fn_b" "$(ab::registry::get_exports "test_mod_a")"
_t_assert_eq "func_owner" "test_mod_a" "$(ab::registry::func_owner "fn_a")"

ab::registry::set_meta "test_mod_a" "version" "1.2.3"
_t_assert_eq "set/get_meta" "1.2.3" "$(ab::registry::get_meta "test_mod_a" "version")"

# Cache
ab::registry::cache_set "testkey" "testval"
_t_assert_true "cache_has" ab::registry::cache_has "testkey"
_t_assert_eq "cache_get" "testval" "$(ab::registry::cache_get "testkey")"
ab::registry::cache_delete "testkey"
_t_assert_false "cache_delete" ab::registry::cache_has "testkey"

# Events
ab::registry::event_subscribe "TEST_EVENT" "handler_fn_1"
ab::registry::event_subscribe "TEST_EVENT" "handler_fn_2"
HANDLERS="$(ab::registry::event_handlers "TEST_EVENT")"
[[ "${HANDLERS}" == *"handler_fn_1"* ]] && _t_ok "event_subscribe handler1" || _t_fail "event_subscribe handler1" "contains 'handler_fn_1'" "not found in: ${HANDLERS:0:60}"
[[ "${HANDLERS}" == *"handler_fn_2"* ]] && _t_ok "event_subscribe handler2" || _t_fail "event_subscribe handler2" "contains 'handler_fn_2'" "not found in: ${HANDLERS:0:60}"

# ---------------------------------------------------------------------------
# Test: Error System
# ---------------------------------------------------------------------------
_t_header "Error System"

ab::error::clear
_t_assert_eq "error cleared: code" "" "$(ab::error::last_code)"
_t_assert_eq "error cleared: msg" "" "$(ab::error::last_msg)"

ab::error::throw "TEST_ERROR" "test message" 2>/dev/null || true
_t_assert_eq "throw sets last_code" "TEST_ERROR" "$(ab::error::last_code)"
_t_assert_eq "throw sets last_msg" "test message" "$(ab::error::last_msg)"
_t_assert_true "is: correct code" ab::error::is "TEST_ERROR"
_t_assert_false "is: wrong code" ab::error::is "WRONG_CODE"

# require_cmd: existing command
_t_assert_true "require_cmd: bash exists" ab::error::require_cmd "bash"
_t_assert_false "require_cmd: fake cmd" ab::error::require_cmd "_ab_fake_cmd_xyz" 2>/dev/null

# assert_eq
_t_assert_true "assert_eq: equal values" ab::error::assert_eq "hello" "hello"
_t_assert_false "assert_eq: unequal values" ab::error::assert_eq "a" "b" 2>/dev/null

# retry
RETRY_ATTEMPTS=0
_retry_test_fn() {
  ((RETRY_ATTEMPTS++))
  ((RETRY_ATTEMPTS >= 3))
}
ab::error::retry 5 0 _retry_test_fn
_t_assert_eq "retry succeeds on 3rd attempt" "3" "${RETRY_ATTEMPTS}"

# ---------------------------------------------------------------------------
# Test: Cache Layer
# ---------------------------------------------------------------------------
_t_header "Cache Layer"

ab::cache::l1::set "l1key" "l1val" 0
_t_assert_true "L1 cache set/has" ab::cache::l1::has "l1key"
_t_assert_eq "L1 cache get" "l1val" "$(ab::cache::l1::get "l1key")"
ab::cache::l1::delete "l1key"
_t_assert_false "L1 cache delete" ab::cache::l1::has "l1key"

ab::cache::set "unified_key" "unified_val" 0
_t_assert_true "Unified cache set/has" ab::cache::has "unified_key"
_t_assert_eq "Unified cache get" "unified_val" "$(ab::cache::get "unified_key")"
ab::cache::delete "unified_key"
_t_assert_false "Unified cache delete" ab::cache::has "unified_key"

# Memoize
_memo_test_fn() { printf 'memoized_result'; }
MEMO_R1="$(ab::cache::memoize "memo_test_key" 60 _memo_test_fn)"
MEMO_R2="$(ab::cache::memoize "memo_test_key" 60 _memo_test_fn)"
_t_assert_eq "memoize: returns same result twice" "${MEMO_R1}" "${MEMO_R2}"
_t_assert_eq "memoize: result is correct" "memoized_result" "${MEMO_R1}"

# ---------------------------------------------------------------------------
# Test: Event System
# ---------------------------------------------------------------------------
_t_header "Event System"

_EVT_FIRED=0
_evt_test_handler() { _EVT_FIRED=1; }

ab::events::on "TEST_EVT_A" "_evt_test_handler"
ab::events::emit "TEST_EVT_A"
_t_assert_eq "event fires handler" "1" "${_EVT_FIRED}"

_EVT_ONCE_COUNT=0
_evt_once_handler() { ((_EVT_ONCE_COUNT++)); }
ab::events::once "TEST_EVT_ONCE" "_evt_once_handler"
ab::events::emit "TEST_EVT_ONCE"
ab::events::emit "TEST_EVT_ONCE"
_t_assert_eq "once handler fires exactly once" "1" "${_EVT_ONCE_COUNT}"

ab::events::off "TEST_EVT_A" "_evt_test_handler"
_EVT_FIRED=0
ab::events::emit "TEST_EVT_A"
_t_assert_eq "unsubscribed handler does not fire" "0" "${_EVT_FIRED}"

HANDLERS_COUNT="$(ab::events::handler_count "TEST_EVT_ONCE")"
_t_assert_eq "handler count is 0 after once fires" "0" "${HANDLERS_COUNT}"

# ---------------------------------------------------------------------------
# Test: Profiler
# ---------------------------------------------------------------------------
_t_header "Profiler"

ab::profiler::enable
ab::profiler::start "test_timer"
sleep 0.01 2>/dev/null || true
ab::profiler::stop "test_timer"

PROF_DURATION="$(ab::compat::assoc_get _AB_PROF_DURATIONS "test_timer" 2>/dev/null || echo 0)"
_t_assert_true "profiler records non-zero duration" _t_gt "${PROF_DURATION}" "0"

PROF_COUNT="$(ab::compat::assoc_get _AB_PROF_COUNTS "test_timer" 2>/dev/null || echo 0)"
_t_assert_eq "profiler records 1 invocation" "1" "${PROF_COUNT}"

ab::profiler::disable

# ---------------------------------------------------------------------------
# Test: Module Manifests (scan mode)
# ---------------------------------------------------------------------------
_t_header "Module Manifests"

# Verify key modules are registered after scan boot
for mod in str file log json http sys crypto arr math time proc net ui cli; do
  if ab::registry::is_registered "${mod}"; then
    _t_ok "Module registered: ${mod}"
  else
    _t_fail "Module not registered: ${mod}"
  fi
done

# Verify exports are registered
_t_assert_true "ab::str::trim registered" ab::registry::func_registered "ab::str::trim"
_t_assert_true "ab::log::info registered" ab::registry::func_registered "ab::log::info"
_t_assert_true "ab::math::add registered" ab::registry::func_registered "ab::math::add"

# ---------------------------------------------------------------------------
# Test: Autoload Engine
# ---------------------------------------------------------------------------
_t_header "Autoload Engine"

# ab::str::trim should be a stub initially (module not yet loaded)
# Loading via ab::import should work
ab::import str

_t_assert_true "str module loaded after ab::import" ab::registry::is_loaded "str"
_t_assert_true "ab::str::trim is a real function" ab::compat::function_exists "ab::str::trim"

# Test actual function behavior
TRIM_RESULT="$(ab::str::trim "  hello world  ")"
_t_assert_eq "ab::str::trim works after autoload" "hello world" "${TRIM_RESULT}"

# Math module
ab::import math
SUM="$(ab::math::add 40 2)"
_t_assert_eq "ab::math::add works after autoload" "42" "${SUM}"

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
printf '\n\033[1;36m══ Test Results ══\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '  \033[0;33mSkipped: %d\033[0m\n' "${TESTS_SKIPPED}"
printf '\n'

if [[ "${TESTS_FAILED}" -gt 0 ]]; then
  exit 1
fi
exit 0
