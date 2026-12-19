#!/usr/bin/env bash
# =============================================================================
# Test Suite: lock subsystem  (runtime/lock.sh)
# runner-timeout: 240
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
  # 2.3.29 hardening: never increment without HOLDING the lock. One acquire
  # timeout under heavy load (a starved holder can exceed the nominal 10 s
  # budget in wall time — the loop's elapsed accounting is nominal, not
  # wall-clock) used to send this writer into an UNLOCKED increment — the
  # CI "release refused ... token=mismatch" warnings + "no lost updates"
  # flake. Retrying until acquired keeps this a pure mutual-exclusion
  # check: if the lock were broken, retried writers still desync the
  # counter and the assertion still fails. Starvation fails loudly (97).
  local acquired=0 try=0
  while (( try < 6 )); do
    if ab::lock::acquire counter_lock 10; then
      acquired=1
      break
    fi
    try=$((try + 1))
  done
  if (( ! acquired )); then
    printf '[test_lock] FATAL: writer starved: no lock after %d tries\n' "${try}" >&2
    exit 97
  fi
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
_t_hdr "try: non-blocking contract (2.3.17 regression)"

# try() is documented as "Attempt to acquire lock immediately (no wait).
# Returns 1 if not available." Regression: the acquire timeout check was
# gated on `timeout > 0`, so with timeout=0 try() spun forever while a live
# holder owned the lock. Bounded by a watchdog poll — if try() hangs, the
# test fails instead of stalling the whole runner.
ab::lock::acquire try_held_lock 5
(
  _rc=0
  ab::lock::try try_held_lock true >"${AB_LOCK_DIR}/try.out" 2>/dev/null || _rc=$?
  printf '%d' "${_rc}" >"${AB_LOCK_DIR}/try.rc"
) &
_watchdog=$!
_tried_rc=""
for _i in 1 2 3 4 5 6 7 8 9 10; do
  if [[ -f "${AB_LOCK_DIR}/try.rc" ]]; then
    _tried_rc="$(cat "${AB_LOCK_DIR}/try.rc")"
    break
  fi
  sleep 0.3 2>/dev/null || sleep 1
done
wait "${_watchdog}" 2>/dev/null || true
_t_eq "try: returns 1 promptly while held (non-blocking)" "1" "${_tried_rc:-<hung>}"
_t_true "try: refused attempt left the holder's dir intact" test -d "${AB_LOCK_DIR}/try_held_lock"
ab::lock::release try_held_lock

# try() must run CMD and propagate its exit code when the lock is free.
_try_out="$(ab::lock::try try_free_lock echo tried-ok 2>/dev/null)" && _try_rc=0 || _try_rc=$?
_t_eq "try: runs CMD when lock is free" "tried-ok" "${_try_out}"
_t_eq "try: successful CMD rc propagated" "0" "${_try_rc}"
ab::lock::try try_free_lock2 false >/dev/null 2>&1 && _try_rc=0 || _try_rc=$?
_t_eq "try: failing CMD rc propagated" "1" "${_try_rc}"
_t_false "try: released the lock after CMD ran" ab::lock::is_locked try_free_lock2

# ---------------------------------------------------------------------------
_t_hdr "Orphaned tombstone sweep (2.3.17)"

# A process that dies between the mv-claim and the rm -rf leaves its
# .dead.* tombstone behind. The throttled sweep at acquire time removes
# tombstones older than AB_LOCK_TOMBSTONE_TTL_S and must never touch fresh
# ones (a claim mid-recovery).
_tomb_old="${AB_LOCK_DIR}/.dead.old.example"
_tomb_new="${AB_LOCK_DIR}/.dead.fresh.example"
mkdir -p "${_tomb_old}" "${_tomb_new}"
touch -d "2 hours ago" "${_tomb_old}" 2>/dev/null || true
_AB_LOCK_LAST_SWEEP_S=0
ab::lock::acquire sweep_probe 5 >/dev/null 2>&1
ab::lock::release sweep_probe
_t_false "sweep: tombstone older than TTL removed" test -d "${_tomb_old}"
_t_true "sweep: fresh tombstone preserved" test -d "${_tomb_new}"
rm -rf "${_tomb_new}" 2>/dev/null || true

# ---------------------------------------------------------------------------
_t_hdr "Cleanup never removes the shared base dir (2.3.18 regression)"

# Regression: ab::lock::cleanup used to `rmdir "${AB_LOCK_DIR}"` on exit.
# Between one holder's release and the next contender's mkdir the shared
# base dir is transiently EMPTY, so an exiting writer pulled it out from
# under every concurrent poller — their mkdirs then failed ENOENT for the
# whole timeout (CI-observed: 5 concurrent writers, 4 ERR_TIMEOUTs, one
# lost increment). The base dir is a shared resource with no safe owner:
# cleanup must leave it in place.
ab::lock::acquire cleanup_base_probe 5
ab::lock::release cleanup_base_probe
ab::lock::cleanup 2>/dev/null || true
_t_true "cleanup: shared AB_LOCK_DIR still exists" test -d "${AB_LOCK_DIR}"

# A contender whose parent dir vanishes mid-poll must self-heal: acquire
# re-asserts `mkdir -p "${AB_LOCK_DIR}"` on EVERY attempt. The contender
# polls the SAME lock name (real contention); the rc file lives OUTSIDE
# AB_LOCK_DIR because the rm -rf wipes that whole tree.
ab::lock::acquire selfheal_probe 10
_heal_rc_file="$(mktemp)"
(
  _heal_rc=0
  ab::lock::acquire selfheal_probe 8 2>/dev/null || _heal_rc=$?
  printf '%d' "${_heal_rc}" >"${_heal_rc_file}"
) &
_heal_pid=$!
sleep 0.5   # contender is now inside its poll loop (holder alive)
rm -rf "${AB_LOCK_DIR}"   # parent + holder dir vanish mid-poll
ab::lock::release selfheal_probe 2>/dev/null || true   # holder: no-op now
_heal_rc=""
for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18; do
  if [[ -s "${_heal_rc_file}" ]]; then
    _heal_rc="$(cat "${_heal_rc_file}")"
    break
  fi
  sleep 0.5 2>/dev/null || sleep 1
done
wait "${_heal_pid}" 2>/dev/null || true
_t_eq "self-heal: contender acquires after parent dir vanished mid-poll" "0" "${_heal_rc:-<timeout>}"
rm -f "${_heal_rc_file}"
ab::lock::release selfheal_probe 2>/dev/null || true

# ---------------------------------------------------------------------------
_t_hdr "Grace period is mtime-based and never bypassed (2.3.18 regression)"

# Regression: the grace gate used the ts FILE (`ts_now - ts_own >= 2000`);
# when the ts file was unreadable, ts_own=0 made the comparison ALWAYS
# true — a dir whose holder was mid-release (ts already unlinked by the
# owner's own rm -rf) could be claimed instantly. The grace now uses the
# DIR mtime, and an unreadable mtime skips recovery conservatively.
_stale_fresh="${AB_LOCK_DIR}/grace_probe"
mkdir -p "${_stale_fresh}"
printf '%s' "999999" >"${_stale_fresh}/pid"   # dead pid, NO ts file, FRESH mtime
# timeout=0 = ONE immediate attempt (documented: first failed attempt with
# TIMEOUT_S=0 returns 1 instantly). Zero wall-clock stretch, unlike budget
# 1 — under heavy load a 1 s nominal budget could stretch past the 2 s
# grace in wall time and the probe would "recover" a fresh dir, flipping
# this assertion (observed under 3-spinner load, 2.3.29).
_grace_rc=0
ab::lock::acquire grace_probe 0 2>/dev/null || _grace_rc=$?
_t_eq "grace: fresh dir with dead pid NOT recovered (single immediate attempt)" "1" "${_grace_rc}"
_t_true "grace: fresh dir survived the grace window" test -d "${_stale_fresh}"
# After the dir ages past the grace window, recovery proceeds normally:
# acquire claims it, the recovered dir is OURS (releasable), and the old
# stale content (pid=999999) is gone.
sleep 2.2 2>/dev/null || sleep 3
ab::lock::acquire grace_probe 5 2>/dev/null || true
ab::lock::release grace_probe 2>/dev/null || true
_t_false "grace: aged dir recovered, acquired and releasable" test -d "${_stale_fresh}"

# ---------------------------------------------------------------------------
_t_hdr "Recycle-proof holder fingerprint (2.3.18 regression)"

# Regression: recovery used `kill -0 <pid>` as its only liveness proof.
# On loaded machines pids are recycled aggressively, so a RECYCLED-alive
# pid in the pid file blocked recovery for the whole timeout — CI-observed
# as a writer timing out (lost increment) and the task counter degrading
# to duplicate ids. The record is now "PID:STARTTIME": a pid whose /proc
# starttime differs from the recorded one is treated as RECYCLED (the
# original holder is gone) and recovery proceeds.
_rec_dir="${AB_LOCK_DIR}/recycled_probe"
mkdir -p "${_rec_dir}"
sleep 60 & _innocent_pid=$!
printf '%s:%s' "${_innocent_pid}" "999999999" >"${_rec_dir}/pid"   # live pid, wrong starttime → recycled
_rec_rc=0
ab::lock::acquire recycled_probe 5 2>/dev/null || _rec_rc=$?
_t_eq "fingerprint: recycled-alive pid does NOT block recovery" "0" "${_rec_rc}"
ab::lock::release recycled_probe 2>/dev/null || true
_t_false "fingerprint: stale dir replaced by our own (released clean)" test -d "${_rec_dir}"
kill "${_innocent_pid}" 2>/dev/null || true
wait "${_innocent_pid}" 2>/dev/null || true

# A record whose starttime MATCHES the live process must still be
# respected: the holder is genuinely alive, recovery must not touch it.
_live_dir="${AB_LOCK_DIR}/alive_probe"
mkdir -p "${_live_dir}"
sleep 60 & _live_pid=$!
_live_fp="$(_ab_lock_proc_fingerprint "${_live_pid}")"
printf '%s:%s' "${_live_pid}" "${_live_fp%% *}" >"${_live_dir}/pid"   # live pid, TRUE starttime
_alv_rc=0
ab::lock::acquire alive_probe 2 2>/dev/null || _alv_rc=$?
_t_eq "fingerprint: matching starttime keeps the live holder protected" "1" "${_alv_rc}"
_t_true "fingerprint: live holder's dir survived" test -d "${_live_dir}"
kill "${_live_pid}" 2>/dev/null || true
wait "${_live_pid}" 2>/dev/null || true
rm -rf "${_live_dir}"

# ---------------------------------------------------------------------------
_t_hdr "fingerprint: own starttime is genuinely ours (2.3.26)"

# Same false-dead class as the task counter: the acquire-time fingerprint
# was consumed through a command substitution whose fork read ITS OWN
# /proc/self — a foreign starttime. Contenders comparing that record
# against the live holder's real /proc/<pid>/stat judged a LIVE holder
# dead and the claim protocol stole a live lock. Regression pins:
# 1) the fingerprint equals the TRUE starttime, read independently by
#    addressing /proc/<pid> explicitly (substitution-safe):
_ab_lock_own_starttime
_fp="${_AB_LOCK_OWN_STARTTIME}"
# Ground truth: pid captured OUTSIDE any command substitution — ${BASHPID}
# expanded inside "$( … )" is the transient fork's own pid.
_ab_fp_pid="${BASHPID:-${$}}"
_true_raw="$(cat "/proc/${_ab_fp_pid}/stat" 2>/dev/null || printf '')"
_true_start="$(printf '%s' "${_true_raw##*) }" | awk '{print $20}')"
_t_eq "fingerprint: recorded starttime == true /proc/<pid> starttime" \
  "${_true_start}" "${_fp}"
_t_eq "fingerprint: ground-truth pid is this shell" \
  "${_ab_fp_pid}" "$(printf '%s' "${_true_raw%% *}")"
# 2) a LIVE holder carrying that record is never judged dead:
_t_true "fingerprint: live self recognized as holder" \
  _ab_lock_record_is_holder "${BASHPID}:${_fp}"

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
