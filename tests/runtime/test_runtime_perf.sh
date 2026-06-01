#!/usr/bin/env bash
# =============================================================================
# Tests: runtime performance improvements — assoc_count, _AB_REG_LOADED_COUNT,
#        stats() fork-free paths, l1::count fix, events::on dedup fix
# =============================================================================
set -euo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
AB_RUNTIME_DIR="${AB_ROOT_DIR}/runtime"
AB_MODULES_DIR="${AB_ROOT_DIR}/modules"
AB_PLUGINS_DIR="${AB_ROOT_DIR}/plugins"
AB_CACHE_DIR="${TMPDIR:-/tmp}/ab_perf_test_$$"
AB_LOG_DIR="${AB_CACHE_DIR}/log"
AB_RUNTIME_DEBUG=0
AB_BOOT_MODE=fast
export AB_ROOT_DIR AB_RUNTIME_DIR AB_MODULES_DIR AB_PLUGINS_DIR
export AB_CACHE_DIR AB_LOG_DIR AB_RUNTIME_DEBUG AB_BOOT_MODE
mkdir -p "${AB_CACHE_DIR}" "${AB_LOG_DIR}"

# shellcheck source=../../runtime/compat.sh
source "${AB_ROOT_DIR}/runtime/compat.sh"
# shellcheck source=../../runtime/error.sh
source "${AB_ROOT_DIR}/runtime/error.sh"
# shellcheck source=../../runtime/registry.sh
source "${AB_ROOT_DIR}/runtime/registry.sh"
# shellcheck source=../../runtime/cache.sh
source "${AB_ROOT_DIR}/runtime/cache.sh"
# shellcheck source=../../runtime/events.sh
source "${AB_ROOT_DIR}/runtime/events.sh"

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

printf '\n\033[1;34m── runtime perf / bug-fix tests ──\033[0m\n\n'

# ── ab::compat::assoc_count ────────────────────────────────────────────────
declare -A _TEST_ASSOC_A=()
declare -A _TEST_ASSOC_B=([x]=1 [y]=2 [z]=3)

assert_eq "assoc_count: empty prints 0" "0" "$(ab::compat::assoc_count _TEST_ASSOC_A)"
assert_eq "assoc_count: 3 entries" "3" "$(ab::compat::assoc_count _TEST_ASSOC_B)"

# Variable output form (no subshell)
ab::compat::assoc_count _TEST_ASSOC_B count_out
# shellcheck disable=SC2154
assert_eq "assoc_count: var output" "3" "${count_out}"

# ── registry: _AB_REG_LOADED_COUNT increments ──────────────────────────────
ab::registry::register_module "perf.test.a" "/tmp/moda"
assert_eq "loaded_count: 0 before mark" "0" "${_AB_REG_LOADED_COUNT}"

ab::registry::mark_loaded "perf.test.a"
assert_eq "loaded_count: 1 after 1 mark" "1" "${_AB_REG_LOADED_COUNT}"

# Double-mark should NOT increment again
ab::registry::mark_loaded "perf.test.a"
assert_eq "loaded_count: still 1 (no double-count)" "1" "${_AB_REG_LOADED_COUNT}"

ab::registry::register_module "perf.test.b" "/tmp/modb"
ab::registry::mark_loaded "perf.test.b"
assert_eq "loaded_count: 2 after 2nd mark" "2" "${_AB_REG_LOADED_COUNT}"

# ── registry stats() output (fork-free) ────────────────────────────────────
stats_out="$(ab::registry::stats)"
[[ "${stats_out}" == *"loaded=2"* ]] &&
  {
    printf '  \033[0;32mPASS\033[0m  stats: loaded=2 present\n'
    ((_PASS++)) || true
  } ||
  {
    printf '  \033[0;31mFAIL\033[0m  stats: wrong output: %q\n' "${stats_out}"
    ((_FAIL++)) || true
  }
[[ "${stats_out}" == *"modules="* && "${stats_out}" == *"functions="* ]] &&
  {
    printf '  \033[0;32mPASS\033[0m  stats: all fields present\n'
    ((_PASS++)) || true
  } ||
  {
    printf '  \033[0;31mFAIL\033[0m  stats: missing fields in: %q\n' "${stats_out}"
    ((_FAIL++)) || true
  }

# ── cache l1::count (fork-free) ────────────────────────────────────────────
# Arrays are declared at source time; flush to reset to empty for a clean test
ab::cache::l1::flush
assert_eq "l1::count: empty" "0" "$(ab::cache::l1::count)"

ab::cache::l1::set "k1" "v1"
ab::cache::l1::set "k2" "v2"
assert_eq "l1::count: 2 entries" "2" "$(ab::cache::l1::count)"

ab::cache::l1::delete "k1"
assert_eq "l1::count: 1 after delete" "1" "$(ab::cache::l1::count)"

# ── events::on duplicate detection (pure-shell, no grep subshell) ───────────
# events.sh declares its state at source-time — no init call needed

_TEST_EV_CALLED=0
_test_ev_handler() { _TEST_EV_CALLED=$((_TEST_EV_CALLED + 1)); }

# Register handler once
ab::events::on "perf.test.event" "_test_ev_handler"
# Register same handler again — should be deduplicated
ab::events::on "perf.test.event" "_test_ev_handler"

# Emit event once
ab::events::emit "perf.test.event"
assert_eq "events::on dedup: called exactly once" "1" "${_TEST_EV_CALLED}"

# Register a second distinct handler — should be added
_TEST_EV2_CALLED=0
_test_ev2_handler() { _TEST_EV2_CALLED=$((_TEST_EV2_CALLED + 1)); }
ab::events::on "perf.test.event" "_test_ev2_handler"
ab::events::emit "perf.test.event"
assert_eq "events: first handler called twice total" "2" "${_TEST_EV_CALLED}"
assert_eq "events: second handler called once" "1" "${_TEST_EV2_CALLED}"

rm -rf "${AB_CACHE_DIR}"

printf '\n  Tests: \033[0;32m%d passed\033[0m, \033[0;31m%d failed\033[0m\n\n' "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
