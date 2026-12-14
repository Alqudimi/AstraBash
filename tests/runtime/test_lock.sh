#!/usr/bin/env bash
# =============================================================================
# Test Suite: lock subsystem  (runtime/lock.sh)
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

# Use a per-test-run lock directory so parallel CI runs don't interfere
export AB_LOCK_DIR
AB_LOCK_DIR="$(mktemp -d)"
# shellcheck source=../../runtime/lock.sh
source "${AB_ROOT_DIR}/runtime/lock.sh"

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

# ---------------------------------------------------------------------------
_t_hdr "Basic acquire / release"

ab::lock::acquire mylock
_t_true "acquire returns 0" ab::lock::is_locked mylock
OWNER="$(ab::lock::owner mylock)"
_t_eq "owner is current PID" "$$" "${OWNER}"

ab::lock::release mylock
_t_false "released: is_locked false" ab::lock::is_locked mylock

# ---------------------------------------------------------------------------
_t_hdr "Different locks: both can be held simultaneously"

ab::lock::acquire lock_a
ab::lock::acquire lock_b
_t_true "two locks: lock_a held" ab::lock::is_locked lock_a
_t_true "two locks: lock_b held" ab::lock::is_locked lock_b
_t_eq "owner of lock_a is current PID" "$$" "$(ab::lock::owner lock_a)"
_t_eq "owner of lock_b is current PID" "$$" "$(ab::lock::owner lock_b)"
ab::lock::release lock_a
ab::lock::release lock_b
_t_false "two locks: lock_a released" ab::lock::is_locked lock_a
_t_false "two locks: lock_b released" ab::lock::is_locked lock_b

# ---------------------------------------------------------------------------
_t_hdr "Timeout: lock held by current process, subshell times out"

# Parent holds the lock; a subshell tries to acquire with 1 s timeout
ab::lock::acquire timeout_lock

RC=0
(
  export AB_LOCK_DIR
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::acquire timeout_lock 1 2>/dev/null
) || RC=$?

[[ "${RC}" -ne 0 ]] && _t_ok "timeout: subshell timed out as expected" ||
  _t_fail "timeout: subshell timed out as expected"

ab::lock::release timeout_lock

# ---------------------------------------------------------------------------
_t_hdr "Stale lock recovery"

# Create a fake lock whose owner PID no longer exists
mkdir -p "${AB_LOCK_DIR}/stale_lock"
printf '%d' 999999999 >"${AB_LOCK_DIR}/stale_lock/pid" # Unlikely real PID
printf '%s' "$(hostname)" >"${AB_LOCK_DIR}/stale_lock/host"
printf '%s' "$(date +%s)" >"${AB_LOCK_DIR}/stale_lock/ts"

# acquire should detect stale lock and recover
RC=0
ab::lock::acquire stale_lock 2 2>/dev/null || RC=$?
[[ "${RC}" -eq 0 ]] && _t_ok "stale lock: recovered and acquired" ||
  _t_fail "stale lock: recovered and acquired"

ab::lock::release stale_lock

# ---------------------------------------------------------------------------
_t_hdr "ab::lock::with helper"

SIDE_EFFECT=0
_increment_side_effect() { SIDE_EFFECT=$((SIDE_EFFECT + 1)); }

ab::lock::with with_lock _increment_side_effect
_t_eq "with: command ran" "1" "${SIDE_EFFECT}"
_t_false "with: lock released after" ab::lock::is_locked with_lock

# ab::lock::with on a failing command still releases the lock
_always_fail() { return 1; }
RC=0
ab::lock::with with_lock _always_fail 2>/dev/null || RC=$?
[[ "${RC}" -ne 0 ]] && _t_ok "with: propagates non-zero exit" ||
  _t_fail "with: propagates non-zero exit"
_t_false "with: lock released after failure" ab::lock::is_locked with_lock

# ---------------------------------------------------------------------------
_t_hdr "ab::lock::with_timeout"

# Parent holds the lock; a subshell calls with_timeout using 1 s → should fail
ab::lock::acquire wt_lock
RC=0
(
  export AB_LOCK_DIR
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::with_timeout 1 wt_lock true 2>/dev/null
) || RC=$?
[[ "${RC}" -ne 0 ]] && _t_ok "with_timeout: fails when held" ||
  _t_fail "with_timeout: fails when held"
ab::lock::release wt_lock

# ---------------------------------------------------------------------------
_t_hdr "ab::lock::list"

ab::lock::acquire list_lock_a
ab::lock::acquire list_lock_b
LIST="$(ab::lock::list)"
[[ "${LIST}" == *"list_lock_a"* ]] && _t_ok "list: contains lock_a" ||
  _t_fail "list: contains lock_a"
[[ "${LIST}" == *"list_lock_b"* ]] && _t_ok "list: contains lock_b" ||
  _t_fail "list: contains lock_b"
ab::lock::release list_lock_a
ab::lock::release list_lock_b

# ---------------------------------------------------------------------------
_t_hdr "ab::lock::cleanup"

ab::lock::acquire cleanup_lock_1
ab::lock::acquire cleanup_lock_2
ab::lock::cleanup
_t_false "cleanup: lock_1 released" ab::lock::is_locked cleanup_lock_1
_t_false "cleanup: lock_2 released" ab::lock::is_locked cleanup_lock_2

# ---------------------------------------------------------------------------
_t_hdr "Concurrent mutual exclusion"

COUNTER_FILE="$(mktemp)"
printf '0' >"${COUNTER_FILE}"

_increment_with_lock() {
  AB_LOCK_DIR="${AB_LOCK_DIR}"
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::acquire counter_lock 10
  local v
  v="$(cat "${COUNTER_FILE}")"
  v=$((v + 1))
  printf '%d' "${v}" >"${COUNTER_FILE}"
  ab::lock::release counter_lock
}

PIDS=()
for _ in 1 2 3 4 5; do
  (_increment_with_lock) &
  PIDS+=("$!")
done

for p in "${PIDS[@]}"; do
  wait "${p}" 2>/dev/null || true
done

FINAL="$(cat "${COUNTER_FILE}")"
_t_eq "concurrent: no lost updates (5 increments)" "5" "${FINAL}"
rm -f "${COUNTER_FILE}"

# ---------------------------------------------------------------------------
_t_hdr "Ownership: a foreign process cannot release our lock"

# v3 contract: release removes exactly <name>.<own pid> — a child
# subshell (different BASHPID) cannot remove the parent's lock, and the
# lock survives the refused attempt. This structurally prevents the
# release-steal race that lost counter updates on a loaded CI runner.
ab::lock::acquire own_lock
FR=0
(
  export AB_LOCK_DIR
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::release own_lock 2>/dev/null
) || FR=$?
_t_true "foreign release is refused" test "${FR}" -ne 0
_t_true "lock survives foreign release attempt" ab::lock::is_locked own_lock
ab::lock::release own_lock
_t_false "owner can release afterwards" ab::lock::is_locked own_lock

# ---------------------------------------------------------------------------
_t_hdr "Prefix collisions do not cross names"

ab::lock::acquire coll.sub
_t_false "is_locked('coll') ignores coll.sub entries" ab::lock::is_locked coll
_t_true "is_locked('coll.sub') sees the real entry" ab::lock::is_locked coll.sub
ab::lock::release coll.sub
_t_false "coll.sub released" ab::lock::is_locked coll.sub

# ---------------------------------------------------------------------------
_t_hdr "Cleanup test directory"

ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}"
_t_ok "test lock directory removed"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
