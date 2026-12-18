#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — File-Based Mutex / Lock Subsystem
# =============================================================================
# Provides process-safe mutual exclusion using mkdir(2) atomicity.
# mkdir is atomic on POSIX-compliant filesystems — it either creates the
# directory or fails; there is no TOCTOU race.
#
# Lock types:
#   Named lock  — ab::lock::acquire LOCK_NAME [TIMEOUT_S]
#   File lock   — ab::lock::acquire_file LOCK_FILE [TIMEOUT_S]
#   Scope lock  — ab::lock::with LOCK_NAME CMD [ARGS...]
#
# Public API:
#   ab::lock::acquire    LOCK_NAME [TIMEOUT_S]   → 0=acquired 1=timeout
#   ab::lock::release    LOCK_NAME
#   ab::lock::is_locked  LOCK_NAME               → 0=locked 1=free
#   ab::lock::owner      LOCK_NAME               → prints PID or empty
#   ab::lock::with       LOCK_NAME CMD [ARGS...]
#   ab::lock::with_timeout TIMEOUT_S LOCK_NAME CMD [ARGS...]
#   ab::lock::cleanup                             → release all owned locks
#   ab::lock::list                                → list all active locks
#
# Lock directory layout (v3, since 2.3.15):
#   ${AB_LOCK_DIR:-/tmp/astrabash.locks}/<lock_name>/
#     .token — owner's random token: THE ownership proof
#     pid    — owning PID (for stale recovery)
#     host   — hostname
#     ts     — acquisition timestamp
#
# Release protocol (2.3.15): one directory per name, exclusivity by
# mkdir(2) atomicity, ownership by TOKEN comparison. The pre-2.3.15
# release (verify pid file, then rm -rf the PATH) had a structural
# race observed on a loaded CI runner (lost counter updates +
# "release refused" warnings): between the pid-file verification and
# the rm -rf, the lock could be released and re-created by another
# process, and the stale verification-then-delete would remove the
# FRESH FOREIGN directory, leaving its new "owner" holding a lock
# that no longer existed — two writers inside the critical section.
# The token closes this by construction: a release only ever deletes
# a directory whose .token matches the token THIS process minted at
# acquire time; a freshly-created foreign directory carries a
# different token and can never be deleted by someone else's release.
# The token is written immediately after mkdir (best-effort, || true):
# a contender observing the transient no-token window simply waits —
# it can never act on it.
# =============================================================================

[[ -n "${_AB_LOCK_LOADED:-}" ]] && return 0
readonly _AB_LOCK_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/error.sh"

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
AB_LOCK_DIR="${AB_LOCK_DIR:-/tmp/astrabash.locks}"
AB_LOCK_POLL_INTERVAL="${AB_LOCK_POLL_INTERVAL:-0.05}"
AB_LOCK_DEFAULT_TIMEOUT="${AB_LOCK_DEFAULT_TIMEOUT:-10}"

# Orphaned-tombstone housekeeping (2.3.17): a process that dies between the
# mv-claim and the rm -rf leaves its `.dead.*` tombstone in AB_LOCK_DIR
# forever. Tombstones are harmless to correctness (they never sit on a lock
# path), but they accumulate in a shared /tmp. `_ab_lock_sweep_tombstones`
# deletes tombstones older than AB_LOCK_TOMBSTONE_TTL_S (default 1h) and is
# throttled to at most one sweep per process per AB_LOCK_SWEEP_INTERVAL_S
# (default 60s) so the hot acquire() path pays nothing in steady state.
AB_LOCK_TOMBSTONE_TTL_S="${AB_LOCK_TOMBSTONE_TTL_S:-3600}"
AB_LOCK_SWEEP_INTERVAL_S="${AB_LOCK_SWEEP_INTERVAL_S:-60}"
_AB_LOCK_LAST_SWEEP_S=0

# Track locks acquired by this process for cleanup
ab::compat::declare_array _AB_LOCK_OWNED
# Ownership tokens per lock name (v3): the release proof minted at
# acquire time. Portable assoc via compat for bash/zsh parity.
ab::compat::declare_assoc _AB_LOCK_TOKENS

# ---------------------------------------------------------------------------
# Internal: resolve lock directory path for a named lock
# ---------------------------------------------------------------------------
_ab_lock_dir() {
  local name="$1"
  # Sanitize name: keep only safe chars
  local safe="${name//[^a-zA-Z0-9._-]/_}"
  printf '%s/%s' "${AB_LOCK_DIR}" "${safe}"
}

# ---------------------------------------------------------------------------
# Ownership identity note: the REAL process id is `BASHPID` — it equals $$
# in the main shell but, unlike $$, it is the subshell's OWN pid inside
# bash subshells (and command substitutions). It must ALWAYS be read as a
# direct variable expansion (`${BASHPID:-${$}}`), never through
# `$( … )` — a command substitution would return the transient pid of
# the substitution process instead of the caller's pid.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Internal: this process's /proc starttime (field 22 of /proc/self/stat,
# in clock ticks), empty when /proc is unavailable (e.g. non-Linux).
# Together with the pid this forms a RECYCLE-PROOF liveness fingerprint:
# pids are reused aggressively on loaded machines (CI runners fork
# thousands of processes), so `kill -0 <pid>` alone says "some process
# with this number exists" — not "THE holder is alive". CI-observed
# (2.3.18, test_lock): a recycled-alive pid in the pid file blocked stale
# recovery for the whole 10 s timeout → a writer timed out → a lost
# counter increment; the same blindspot degraded the task-counter mint
# to duplicate ids under load.
# ---------------------------------------------------------------------------
_ab_lock_own_starttime() {
  # Sets _AB_LOCK_OWN_STARTTIME to THIS process's /proc starttime (field 22
  # of /proc/<pid>/stat, in clock ticks), or "" when /proc is unavailable
  # (e.g. non-Linux).
  #
  # 2.3.26 fix — the old implementation PRINTED the value and was consumed
  # through a command substitution at the acquire site:
  #   printf '%s:%s' "${BASHPID}" "$( _ab_lock_own_starttime )"
  # That $() forks a subshell, and "/proc/self" inside it is the SUBSHELL,
  # not the caller — the recorded fingerprint was a foreign process's
  # starttime. The fork lands in the same 10 ms scheduler tick as the
  # caller only by luck; under load it crosses the boundary and contenders
  # then judge a LIVE holder DEAD and steal (mv) its lock dir — the same
  # false-dead class that degraded the task counter to duplicate ids
  # (proved with scripts/diag_starttime_fingerprint.sh: 398/400
  # mismatches before the fix). Reading through a plain redirection
  # ("read < /proc/self/stat") runs in THIS process — no fork — and the
  # result lands in the global below so the call site needs no
  # substitution either.
  _AB_LOCK_OWN_STARTTIME=""
  local raw=""
  read -r raw < "/proc/self/stat" 2>/dev/null || return 0
  raw="${raw##*) }"                       # strip "PID (comm) " — comm may contain spaces
  local -a _f=()
  read -r -a _f <<<"${raw}"
  (( ${#_f[@]} >= 20 )) && _AB_LOCK_OWN_STARTTIME="${_f[19]}"
  return 0
}

# ---------------------------------------------------------------------------
# Internal: /proc/<pid> fingerprint → "STARTTIME STATE" (either may be
# empty; state empty means the process is gone).
# ---------------------------------------------------------------------------
_ab_lock_proc_fingerprint() {
  local raw
  raw="$(cat "/proc/${1}/stat" 2>/dev/null || printf '')"
  [[ -n "${raw}" ]] || { printf ' '; return 0; }
  raw="${raw##*) }"
  local state="${raw%% *}"
  local start
  start="$(printf '%s' "${raw}" | awk '{print $20}')"
  printf '%s %s' "${start:-}" "${state}"
}

# ---------------------------------------------------------------------------
# Internal: does the pid-file RECORD still name its original live holder?
#   "PID:STARTTIME" → recycle-proof: alive iff /proc agrees on starttime
#                     AND the process is not a zombie (an exited-but
#                     unreaped holder must not block recovery).
#   "PID" (legacy records from ≤2.3.17) → best-effort kill -0.
#   malformed        → 1 (not a holder).
# 0 = holder alive; 1 = dead, recycled, or unidentifiable → recovery may
# proceed (the grace period and the claim protocol still apply).
# ---------------------------------------------------------------------------
_ab_lock_record_is_holder() {
  local rec="$1" pid start
  pid="${rec%%:*}"
  [[ "${pid}" =~ ^[0-9]+$ ]] || return 1
  start="${rec#*:}"
  if [[ "${start}" =~ ^[0-9]+$ ]]; then
    local fp state now_start
    fp="$(_ab_lock_proc_fingerprint "${pid}")"
    now_start="${fp%% *}"
    state="${fp#* }"
    [[ "${state}" != "Z" && -n "${now_start}" && "${now_start}" == "${start}" ]]
  else
    kill -0 "${pid}" 2>/dev/null
  fi
}

# ---------------------------------------------------------------------------
# Internal: filesystem mtime of a lock dir in epoch seconds (0 = unknown).
# GNU stat first, BSD stat second — both failures mean "skip this entry".
# Used by the tombstone sweep, whose 1-hour TTL is fine at second grain.
# ---------------------------------------------------------------------------
_ab_lock_dir_mtime_s() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || printf '0'
}

# ---------------------------------------------------------------------------
# Internal: filesystem mtime of a lock dir in epoch MILLISECONDS
# (0 = unknown). Millisecond grain matters for the 2-second recovery grace:
# at whole-second grain a dir only 1.0–1.9 s old can present an age of 2
# (`now - mtime` truncates both sides), which let recovery fire inside the
# grace window (observed: flaky regression probe, recovered at ~1.1 s).
# GNU date -r first (true ms), stat seconds ×1000 second, 0 = skip.
# ---------------------------------------------------------------------------
_ab_lock_dir_mtime_ms() {
  local ms
  ms="$(date -r "$1" +%s%3N 2>/dev/null || printf '')"
  if [[ "${ms}" =~ ^[0-9]{13}$ ]]; then
    printf '%s' "${ms}"
    return 0
  fi
  local secs
  secs="$(_ab_lock_dir_mtime_s "$1")"
  if [[ "${secs}" =~ ^[0-9]+$ ]] && (( secs > 0 )); then
    printf '%d' "$(( secs * 1000 ))"
    return 0
  fi
  printf '0'
}

# ---------------------------------------------------------------------------
# Internal: delete orphaned .dead.* tombstones older than the TTL.
# Best-effort by contract: any failure is non-fatal and silent — sweeping is
# housekeeping and must never break an acquire() under set -e. Fresh
# tombstones (age < TTL) are never touched, so a claim that is mid-recovery
# (mv done, rm pending) cannot be pulled out from under its claimer.
# ---------------------------------------------------------------------------
_ab_lock_sweep_tombstones() {
  local now_s mtime_s entry age
  now_s="$(date +%s 2>/dev/null || printf '0')"
  if [[ ! "${now_s}" =~ ^[0-9]+$ ]] || (( now_s == 0 )); then
    return 0
  fi
  if (( now_s - _AB_LOCK_LAST_SWEEP_S < AB_LOCK_SWEEP_INTERVAL_S )); then
    return 0
  fi
  _AB_LOCK_LAST_SWEEP_S="${now_s}"
  for entry in "${AB_LOCK_DIR}"/.dead.*; do
    [[ -d "${entry}" ]] || continue
    mtime_s="$(_ab_lock_dir_mtime_s "${entry}")"
    if [[ ! "${mtime_s}" =~ ^[0-9]+$ ]] || (( mtime_s == 0 )); then
      continue
    fi
    age=$(( now_s - mtime_s ))
    if (( age >= AB_LOCK_TOMBSTONE_TTL_S )); then
      rm -rf "${entry}" 2>/dev/null || true
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::lock::acquire LOCK_NAME [TIMEOUT_S]
# Blocks until lock is acquired or timeout expires.
# Returns 0 on success, 1 on timeout.
# TIMEOUT_S=0 means "single attempt, never block" (flock -n semantics): the
# first failed mkdir goes straight to the timeout branch. That is what makes
# ab::lock::try non-blocking; see the timeout-check comment below.
# ---------------------------------------------------------------------------
ab::lock::acquire() {
  local name="$1" timeout="${2:-${AB_LOCK_DEFAULT_TIMEOUT}}"
  local lock_dir
  lock_dir="$(_ab_lock_dir "${name}")"

  mkdir -p "${AB_LOCK_DIR}" 2>/dev/null || true

  # Periodic housekeeping: sweep orphaned tombstones (throttled — see the
  # config block). Best-effort: a sweep failure must never abort acquire().
  _ab_lock_sweep_tombstones 2>/dev/null || true

  # Ownership token minted by THIS process — the release proof. It must
  # be unguessable across processes: date + pid + $RANDOM is enough
  # here because the threat model is accidental cross-release between
  # cooperating processes, not adversaries on the machine.
  # SC2155 hygiene: declare and assign separately — the || printf '0'
  # rescue makes the inner date probe safe either way.
  local my_token
  my_token="${BASHPID:-${$}}.$(date +%s%N 2>/dev/null || printf '0').${RANDOM}${RANDOM}"

  # Use integer centiseconds to avoid awk/float — poll=0.05s → 5 cs
  local _poll_cs=5
  local elapsed_cs=0
  local poll="${AB_LOCK_POLL_INTERVAL}"

  while true; do
    # Atomic mkdir — succeeds only if directory doesn't exist. The parent
    # AB_LOCK_DIR is re-asserted on EVERY attempt: another process's EXIT
    # trap may rmdir the (transiently empty) shared base dir between our
    # polls — without this, every subsequent mkdir fails with ENOENT for
    # the whole timeout and the caller wrongly times out (CI-observed:
    # 5 concurrent writers lost 4 increments that way; fixed 2.3.17).
    mkdir -p "${AB_LOCK_DIR}" 2>/dev/null || true
    if mkdir "${lock_dir}" 2>/dev/null; then
      # Ownership token FIRST (best-effort: a metadata write failure
      # must never abort a set -e caller inside acquire), then the
      # observability metadata. A contender that sees this dir before
      # the token lands simply waits — it never acts on that window.
      printf '%s' "${my_token}" >"${lock_dir}/.token" 2>/dev/null || true
      # _ab_lock_own_starttime sets its global IN THIS PROCESS (a command
      # substitution would fork and fingerprint the fork's /proc/self —
      # see the function for the 2.3.26 false-dead fix).
      _ab_lock_own_starttime
      printf '%s:%s' "${BASHPID:-${$}}" "${_AB_LOCK_OWN_STARTTIME}" >"${lock_dir}/pid" 2>/dev/null || true
      printf '%s' "${HOSTNAME:-$(hostname 2>/dev/null || printf '?')}" \
        >"${lock_dir}/host" 2>/dev/null || true
      printf '%d' "$(ab::compat::hrtime_ms 2>/dev/null || date +%s%3N)" \
        >"${lock_dir}/ts" 2>/dev/null || true

      # Track for cleanup
      _AB_LOCK_OWNED+=("${name}")
      ab::compat::assoc_set _AB_LOCK_TOKENS "${name}" "${my_token}"

      if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
        printf '[lock] acquired: %s (pid=%s)\n' "${name}" "${BASHPID:-${$}}" >&2
      fi
      return 0
    fi

    # Stale lock recovery. Three gates, each closing one observed race:
    #   (1) the pid file must name a DEAD process (a live holder is
    #       never touched);
    #   (2) the dir must be at least 2s old (grace period) — measured by
    #       the DIR's mtime at MILLISECOND grain, not the ts file: during
    #       the owner's own rm -rf teardown the ts file can vanish before
    #       the dir does, and a ts-based grace (`ts_now - 0 >= 2000` when
    #       the file is unreadable) was ALWAYS true — the grace never
    #       protected anything in exactly the windows it exists for
    #       (CI-observed: recovery claimed a dir whose holder was
    #       mid-release). Second grain additionally truncated a 1.1 s old
    #       dir to an age of 2 — hence milliseconds. An unreadable mtime
    #       (0) skips recovery this poll — conservative.
    #   (3) removal happens by ATOMIC RENAME to a private tombstone, then
    #       re-verification INSIDE the claimed tomb: two contenders that
    #       both saw the same dead lock can no longer double-recover —
    #       one rename wins, the loser gets ENOENT. Without the claim, a
    #       second contender's rm -rf (based on its older stale view)
    #       deleted a FRESH directory created in between, leaving that
    #       new owner holding a lock that no longer existed (observed on
    #       a loaded CI runner: lost counter updates + release-refused
    #       warnings). If the claimed tomb turns out to hold a live
    #       holder's dir that slipped through the window, it is restored
    #       to the original path so the holder can release normally.
    local owner_pid tomb tomb_pid
    owner_pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
    # Recovery gate: the recorded holder must NOT be its original live
    # self (gone, zombie, or pid recycled to a different process — see
    # _ab_lock_record_is_holder).
    if [[ "${owner_pid}" =~ ^[0-9]+(:[0-9]+)?$ ]] \
      && ! _ab_lock_record_is_holder "${owner_pid}"; then
      local now_ms mtime_ms dir_age_ms
      now_ms="$(ab::compat::hrtime_ms 2>/dev/null || date +%s%3N)"
      mtime_ms="$(_ab_lock_dir_mtime_ms "${lock_dir}")"
      if [[ "${now_ms}" =~ ^[0-9]+$ ]] && (( now_ms > 0 )) \
        && [[ "${mtime_ms}" =~ ^[0-9]+$ ]] && (( mtime_ms > 0 )); then
        dir_age_ms=$(( now_ms - mtime_ms ))
        if (( dir_age_ms >= 2000 )); then
          tomb="${lock_dir}.dead.$$.$RANDOM$RANDOM"
          if mv "${lock_dir}" "${tomb}" 2>/dev/null; then
            tomb_pid="$(cat "${tomb}/pid" 2>/dev/null || printf '')"
            if [[ "${tomb_pid}" =~ ^[0-9]+(:[0-9]+)?$ ]] \
              && ! _ab_lock_record_is_holder "${tomb_pid}"; then
              rm -rf "${tomb}" 2>/dev/null || true
            else
              # A live holder's dir slipped through the claim window —
              # restore it so its owner can release normally.
              mv "${tomb}" "${lock_dir}" 2>/dev/null || rm -rf "${tomb}" 2>/dev/null || true
            fi
          fi
          continue
        fi
      fi
    fi
    # Timeout check — pure-bash integer arithmetic (elapsed tracked in
    # centiseconds). The `timeout > 0` guard MUST NOT gate this branch:
    # with TIMEOUT_S=0 the very first failed attempt must time out
    # (0 >= 0*100), because ab::lock::try is documented as "attempt
    # immediately, return 1 if not available". Gating on timeout > 0 made
    # try() spin forever while a live holder owned the lock (observed:
    # probe killed by an external 3s timeout instead of returning 1 in
    # milliseconds) — fixed 2.3.17.
    if ((elapsed_cs >= timeout * 100)); then
      if ab::compat::function_exists "ab::error::throw"; then
        ab::error::throw "${AB_ERR_TIMEOUT:-ERR_TIMEOUT}" \
          "Failed to acquire lock '${name}' after ${timeout}s"
      fi
      return 1
    fi

    sleep "${poll}" 2>/dev/null || sleep 1
    elapsed_cs=$((elapsed_cs + _poll_cs))
  done
}

# ---------------------------------------------------------------------------
# ab::lock::release LOCK_NAME
# Releases a named lock. TWO proofs are required, each closing a
# different observed/hazardous race:
#   1. TOKEN match — the .token this process minted at acquire time.
#      Closes the release-steal race (lost counter updates on a loaded
#      CI runner): between a bare pid-file check and the rm -rf, the
#      directory could be released and re-created by another process,
#      and the stale check would delete the FRESH FOREIGN directory,
#      leaving its new owner holding a lock that no longer existed.
#      A fresh foreign directory carries a different token and is never
#      deleted by someone else's release.
#   2. PID match — the recorded owner pid equals THIS BASHPID.
#      Closes cross-process release through subshell inheritance: a
#      subshell inherits its parent's token store, so token match alone
#      would let a child release a lock minted by the parent.
# Refuses (rc=1 + WARN) anything that fails either proof.
# ---------------------------------------------------------------------------
ab::lock::release() {
  local name="$1"
  local lock_dir
  lock_dir="$(_ab_lock_dir "${name}")"

  local my_token
  my_token="$(ab::compat::assoc_get _AB_LOCK_TOKENS "${name}" 2>/dev/null || printf '')"
  local dir_token
  dir_token="$(cat "${lock_dir}/.token" 2>/dev/null || printf '')"
  local owner_pid pid_part
  owner_pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
  pid_part="${owner_pid%%:*}"   # records are "PID" or "PID:STARTTIME" since 2.3.18

  if [[ -z "${my_token}" || "${dir_token}" != "${my_token}" \
    || "${pid_part}" != "${BASHPID:-${$}}" ]]; then
    printf '[lock] WARN: release refused, lock not owned by this process: %s (owner=%s, us=%s, token=%s)\n' \
      "${name}" "${pid_part:-<none>}" "${BASHPID:-${$}}" \
      "$( [[ -n "${my_token}" && "${dir_token}" == "${my_token}" ]] && printf match || printf mismatch )" >&2
    return 1
  fi

  # The token match proves the directory at this path is OURS: it can
  # only have been replaced after we remove it, and we remove it now.
  rm -rf "${lock_dir}" 2>/dev/null

  # Remove from owned list and token store
  local new_owned=()
  local n
  for n in "${_AB_LOCK_OWNED[@]:-}"; do
    [[ "${n}" != "${name}" ]] && new_owned+=("${n}")
  done
  _AB_LOCK_OWNED=("${new_owned[@]:-}")
  ab::compat::assoc_unset _AB_LOCK_TOKENS "${name}" 2>/dev/null || true

  if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
    printf '[lock] released: %s\n' "${name}" >&2
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::lock::is_locked LOCK_NAME
# Returns 0 if locked (by anyone), 1 if free.
# ---------------------------------------------------------------------------
ab::lock::is_locked() {
  local lock_dir
  lock_dir="$(_ab_lock_dir "$1")"
  [[ -d "${lock_dir}" ]]
}

# ---------------------------------------------------------------------------
# ab::lock::owner LOCK_NAME
# Prints the PID of the lock owner, empty string if free.
# ---------------------------------------------------------------------------
ab::lock::owner() {
  local lock_dir
  lock_dir="$(_ab_lock_dir "$1")"
  # The pid file records "PID:STARTTIME" since 2.3.18 (recycle-proof
  # fingerprint); the documented owner() contract is the bare PID.
  [[ -f "${lock_dir}/pid" ]] && {
    local _rec
    _rec="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
    printf '%s' "${_rec%%:*}"
  } || printf ''
}

# ---------------------------------------------------------------------------
# ab::lock::with LOCK_NAME CMD [ARGS...]
# Run CMD under a named lock. Lock is released on exit/error.
# Uses default timeout.
# ---------------------------------------------------------------------------
ab::lock::with() {
  local name="$1"
  shift
  ab::lock::acquire "${name}" "${AB_LOCK_DEFAULT_TIMEOUT}" || return $?
  local rc=0
  "$@" || rc=$?
  # || true: release only refuses when ownership proofs fail, which cannot
  # happen for a lock we just acquired — but if it ever does, the caller's
  # set -e must not be killed mid-wrapper and CMD's exit code must survive.
  ab::lock::release "${name}" || true
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::lock::with_timeout TIMEOUT_S LOCK_NAME CMD [ARGS...]
# Like ab::lock::with but with an explicit timeout.
# ---------------------------------------------------------------------------
ab::lock::with_timeout() {
  local timeout="$1" name="$2"
  shift 2
  ab::lock::acquire "${name}" "${timeout}" || return $?
  local rc=0
  "$@" || rc=$?
  ab::lock::release "${name}" || true
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::lock::try LOCK_NAME CMD [ARGS...]
# Attempt to acquire lock immediately (no wait). Returns 1 if not available.
# ---------------------------------------------------------------------------
ab::lock::try() {
  local name="$1"
  shift
  # timeout=0 → single mkdir attempt, immediate rc=1 when held (see the
  # timeout-check comment in acquire for the 2.3.17 regression note).
  ab::lock::acquire "${name}" 0 2>/dev/null || return 1
  local rc=0
  "$@" || rc=$?
  ab::lock::release "${name}" || true
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::lock::cleanup
# Release all locks owned by this process. Call in EXIT trap.
# ---------------------------------------------------------------------------
ab::lock::cleanup() {
  local n
  for n in "${_AB_LOCK_OWNED[@]:-}"; do
    [[ -n "${n}" ]] && ab::lock::release "${n}" 2>/dev/null || true
  done
  # Clean up empty lock base dir if we created it — REMOVED (2.3.17).
  # rmdir-ing the shared AB_LOCK_DIR races every OTHER process's acquire:
  # the dir is transiently empty between one holder's release and the next
  # contender's mkdir, and the exiting process pulled it out from under
  # them — their subsequent mkdirs fail ENOENT for the whole timeout
  # (CI-observed mass timeouts + lost counter updates). The base dir is a
  # shared resource with no safe owner; mkdir -p on acquire re-creates it
  # cheaply, and /tmp cleaners handle it when nobody uses it.
  :
}

# ---------------------------------------------------------------------------
# ab::lock::list
# Print all currently held locks.
# ---------------------------------------------------------------------------
ab::lock::list() {
  [[ ! -d "${AB_LOCK_DIR}" ]] && {
    printf '(no locks)\n'
    return 0
  }

  printf '\n\033[1;36m── Active Locks ──\033[0m\n'
  local count=0
  local lock_dir
  for lock_dir in "${AB_LOCK_DIR}"/*/; do
    [[ -d "${lock_dir}" ]] || continue
    local name
    name="$(basename "${lock_dir}")"
    local pid host ts owned_flag=""
    pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '?')"
    host="$(cat "${lock_dir}/host" 2>/dev/null || printf '?')"
    ts="$(cat "${lock_dir}/ts" 2>/dev/null || printf '?')"
    [[ "${pid}" == "${BASHPID:-${$}}" ]] && owned_flag=" \033[0;32m[ours]\033[0m"

    # Check for stale locks
    local stale_flag=""
    [[ -n "${pid}" ]] && ! kill -0 "${pid}" 2>/dev/null && stale_flag=" \033[0;31m[STALE]\033[0m"

    printf "  \033[1;33m%-30s\033[0m  pid=%-7s  host=%s%b%b\n" \
      "${name}" "${pid}" "${host}" "${owned_flag}" "${stale_flag}"
    count=$((count + 1))
  done
  [[ "${count}" -eq 0 ]] && printf '  (no active locks)\n'
  printf '\n'
}

# ---------------------------------------------------------------------------
# Install EXIT trap to auto-release locks on process exit
# ---------------------------------------------------------------------------
_ab_lock_exit_handler() {
  ab::lock::cleanup 2>/dev/null || true
}

if [[ "${AB_LOCK_AUTO_CLEANUP:-1}" == "1" ]]; then
  trap '_ab_lock_exit_handler' EXIT
fi
