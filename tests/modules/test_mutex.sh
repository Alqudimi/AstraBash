#!/usr/bin/env bash
# =============================================================================
# Test Suite: mutex module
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
  if "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Use a temp dir so tests don't interfere with each other
export AB_MUTEX_DIR="${TMPDIR:-/tmp}/ab_test_mutex_$$"
mkdir -p "${AB_MUTEX_DIR}"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import mutex

# ---------------------------------------------------------------------------
_t_hdr "Acquire / Release"

ab::mutex::acquire "t1" 5
_t_true "acquire: is_held after acquire" ab::mutex::is_held "t1"
ab::mutex::release "t1"
_t_false "release: not held after release" ab::mutex::is_held "t1"

# ---------------------------------------------------------------------------
_t_hdr "try_acquire"

ab::mutex::try_acquire "ta1"
_t_true "try_acquire: held after success" ab::mutex::is_held "ta1"
_t_false "try_acquire: fails on held lock" ab::mutex::try_acquire "ta1"
ab::mutex::release "ta1"
_t_true "try_acquire: succeeds after free" ab::mutex::try_acquire "ta1"
ab::mutex::release "ta1"

# ---------------------------------------------------------------------------
_t_hdr "Owner Tracking"

ab::mutex::acquire "own1" 5
_t_eq "owner: our PID" "$$" "$(ab::mutex::owner 'own1')"
ab::mutex::release "own1"
_t_eq "owner: 0 when free" "0" "$(ab::mutex::owner 'own1')"

# ---------------------------------------------------------------------------
_t_hdr "Scoped Execution (with)"

_with_ran=0
_run_with() { _with_ran=1; }
ab::mutex::with "w1" 5 _run_with
_t_eq "with: function ran" "1" "${_with_ran}"
_t_false "with: lock released after" ab::mutex::is_held "w1"

# Error propagation
_run_err() { return 42; }
_rc=0
ab::mutex::with "werr" 5 _run_err 2>/dev/null || _rc=$?
_t_eq "with: exit code propagated" "42" "${_rc}"
_t_false "with: lock freed on error" ab::mutex::is_held "werr"

# ---------------------------------------------------------------------------
_t_hdr "Timeout"

ab::mutex::acquire "to1" 5
_t_true "pre-timeout: lock is held" ab::mutex::is_held "to1"
_timeout_rc=0
ab::mutex::acquire "to1" 1 2>/dev/null || _timeout_rc=$?
_t_eq "timeout: non-zero exit" "1" "${_timeout_rc}"
ab::mutex::release "to1"

# ---------------------------------------------------------------------------
_t_hdr "Release All"

ab::mutex::acquire "ra1" 5
ab::mutex::acquire "ra2" 5
ab::mutex::acquire "ra3" 5
ab::mutex::release_all
_t_false "release_all: ra1 freed" ab::mutex::is_held "ra1"
_t_false "release_all: ra2 freed" ab::mutex::is_held "ra2"
_t_false "release_all: ra3 freed" ab::mutex::is_held "ra3"

# ---------------------------------------------------------------------------
_t_hdr "List"

ab::mutex::acquire "list1" 5
ab::mutex::acquire "list2" 5
list_out="$(ab::mutex::list)"
[[ "${list_out}" == *"list1"* ]] && _t_ok "list: list1 shown" || _t_fail "list: list1" "present" "absent"
[[ "${list_out}" == *"list2"* ]] && _t_ok "list: list2 shown" || _t_fail "list: list2" "present" "absent"
ab::mutex::release "list1"
ab::mutex::release "list2"

# ---------------------------------------------------------------------------
_t_hdr "Wait"

# Wait on a free lock — should return immediately
ab::mutex::wait "nowait1" 3
_t_ok "wait: immediate return on free lock"

# Wait with a lock that gets released by its rightful owner: a background
# subshell ACQUIRES the lock itself (so its BASHPID matches the ownership
# record) and releases it. A foreign process must not be able to release
# someone else's lock — that is exactly what the BASHPID ownership check
# enforces.
(
  ab::mutex::acquire "wt2" 5
  sleep 0.2
  ab::mutex::release "wt2"
) &
_bg=$!
sleep 0.1 2>/dev/null || true
ab::mutex::wait "wt2" 5
_t_ok "wait: returns after lock released"
wait "${_bg}" 2>/dev/null || true

# ---------------------------------------------------------------------------
_t_hdr "Subshell Ownership (BASHPID)"

# A command substitution runs in a subshell where BASHPID != $$. acquire
# records BASHPID, so acquire+release within the SAME subshell must succeed.
# Regression: release used to compare '$$', wrongly rejecting the very
# subshell that acquired the lock.

_sub_cycle_out="$(
  _ab_sub_acq=0
  ab::mutex::acquire "sub1" 5 2>/dev/null || _ab_sub_acq=$?
  _ab_sub_rel=0
  ab::mutex::release "sub1" 2>/dev/null || _ab_sub_rel=$?
  printf '%d|%d' "${_ab_sub_acq}" "${_ab_sub_rel}"
)"
_t_eq "subshell: acquire|release both succeed" "0|0" "${_sub_cycle_out}"
_t_false "subshell: lock freed for parent" ab::mutex::is_held "sub1"

# with() inside a command substitution must free the lock for the parent.
_with_sub_rc=0
_with_sub_out="$(ab::mutex::with "sub2" 5 printf 'ran' 2>/dev/null)" || _with_sub_rc=$?
_t_eq "subshell: with() exit code" "0" "${_with_sub_rc}"
_t_false "subshell: with() freed lock for parent" ab::mutex::is_held "sub2"

# Ownership is still enforced across processes: a subshell must NOT be able
# to release a lock owned by the parent.
ab::mutex::acquire "guard1" 5
_sub_steal_rc=0
( ab::mutex::release "guard1" 2>/dev/null ) || _sub_steal_rc=$?
_t_eq "subshell: foreign release rejected" "1" "${_sub_steal_rc}"
_t_true "subshell: lock still held by owner" ab::mutex::is_held "guard1"
ab::mutex::release "guard1"

# ---------------------------------------------------------------------------
_t_hdr "Zero-timeout acquire is non-blocking (2.3.17 regression)"

# Regression: the timeout check was gated on `timeout > 0`, so a zero
# timeout spun forever while the lock was held by a live process (the same
# latent bug ab::lock::try had). Bounded by a watchdog poll.
ab::mutex::acquire "zto" 5
(
  _rc=0
  ab::mutex::acquire "zto" 0 2>/dev/null || _rc=$?
  printf '%d' "${_rc}" >"${AB_MUTEX_DIR}/zto.rc"
) &
_watchdog=$!
_zto_rc=""
for _i in 1 2 3 4 5 6 7 8 9 10; do
  if [[ -f "${AB_MUTEX_DIR}/zto.rc" ]]; then
    _zto_rc="$(cat "${AB_MUTEX_DIR}/zto.rc")"
    break
  fi
  sleep 0.3 2>/dev/null || sleep 1
done
wait "${_watchdog}" 2>/dev/null || true
_t_eq "acquire timeout=0: returns 1 promptly while held" "1" "${_zto_rc:-<hung>}"
ab::mutex::release "zto"

# wait() with timeout=0 performs a single check: 1 when held, 0 when free.
ab::mutex::acquire "wt0" 5
_wait0_rc=0
ab::mutex::wait "wt0" 0 2>/dev/null || _wait0_rc=$?
_t_eq "wait timeout=0: held returns 1" "1" "${_wait0_rc}"
ab::mutex::release "wt0"
_wait0_rc=0
ab::mutex::wait "wt0" 0 2>/dev/null || _wait0_rc=$?
_t_eq "wait timeout=0: free returns 0" "0" "${_wait0_rc}"

# ---------------------------------------------------------------------------
_t_hdr "Claim protocol: live holder never stolen, dead holder recovered"

# A dir whose pid file names a LIVE process must never be touched by stale
# recovery: try_acquire returns 1 and the dir survives.
_holder_dir="${AB_MUTEX_DIR}/liveholder.lock"
mkdir -p "${_holder_dir}"
sleep 30 & _live_pid=$!
printf '%s' "${_live_pid}" >"${_holder_dir}/pid"
printf 'tok-foreign' >"${_holder_dir}/.token"
_try_live_rc=0
ab::mutex::try_acquire "liveholder" 2>/dev/null || _try_live_rc=$?
_t_eq "try_acquire: live holder not stolen (rc=1)" "1" "${_try_live_rc}"
_t_true "try_acquire: live holder's dir survived" test -d "${_holder_dir}"
kill "${_live_pid}" 2>/dev/null || true
wait "${_live_pid}" 2>/dev/null || true
rm -rf "${_holder_dir}"

# A dir whose pid file names a DEAD process is recovered via the claim
# protocol (atomic rename → re-verify inside the tomb → remove), and the
# recovered lock is fully owned: releasable by the recoverer.
_stale_dir="${AB_MUTEX_DIR}/staleholder.lock"
mkdir -p "${_stale_dir}"
printf '%s' "999999" >"${_stale_dir}/pid"
printf 'tok-stale' >"${_stale_dir}/.token"
_t_true "try_acquire: dead holder recovered" ab::mutex::try_acquire "staleholder"
_t_true "try_acquire: recovered lock releasable" ab::mutex::release "staleholder"
_t_false "try_acquire: recovered lock freed" ab::mutex::is_held "staleholder"

# ---------------------------------------------------------------------------
_t_hdr "Orphaned tombstone sweep (2.3.17)"

_tomb_old="${AB_MUTEX_DIR}/.dead.old.example"
_tomb_new="${AB_MUTEX_DIR}/.dead.fresh.example"
mkdir -p "${_tomb_old}" "${_tomb_new}"
touch -d "2 hours ago" "${_tomb_old}" 2>/dev/null || true
_AB_MUTEX_LAST_SWEEP_S=0
ab::mutex::acquire "sweep_probe" 5 2>/dev/null || true
ab::mutex::release "sweep_probe"
_t_false "sweep: tombstone older than TTL removed" test -d "${_tomb_old}"
_t_true "sweep: fresh tombstone preserved" test -d "${_tomb_new}"
rm -rf "${_tomb_new}" 2>/dev/null || true

# ---------------------------------------------------------------------------
# fingerprint: own starttime is genuinely ours (2.3.26)
# Same false-dead class as the task counter / runtime lock: the acquire
# fingerprint was consumed through a command substitution whose fork read
# ITS OWN /proc/self — a foreign starttime — so contenders could judge a
# LIVE holder dead and steal its mutex via stale recovery. Regression pins:
_ab_mutex_own_starttime
_fp="${_AB_MUTEX_OWN_STARTTIME}"
# Ground truth: pid captured OUTSIDE any command substitution — ${BASHPID}
# expanded inside "$( … )" is the transient fork's own pid.
_ab_fp_pid="${BASHPID:-${$}}"
_true_raw="$(cat "/proc/${_ab_fp_pid}/stat" 2>/dev/null || printf '')"
_true_start="$(printf '%s' "${_true_raw##*) }" | awk '{print $20}')"
_t_eq "fingerprint: recorded starttime == true /proc/<pid> starttime" \
  "${_true_start}" "${_fp}"
_t_eq "fingerprint: ground-truth pid is this shell" \
  "${_ab_fp_pid}" "$(printf '%s' "${_true_raw%% *}")"
_t_true "fingerprint: live self recognized as holder" \
  _ab_mutex_record_is_holder "${BASHPID}:${_fp}"

# ---------------------------------------------------------------------------
# Cleanup
rm -rf "${AB_MUTEX_DIR}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
