#!/usr/bin/env bash
# =============================================================================
# AstraBash Module — mutex v1.0.0
# Named mutex / semaphore system
# Uses atomic mkdir(2) for lock creation — same POSIX guarantee as lock.sh
# but provides a higher-level module API: timeout, stale-lock recovery,
# owner tracking, scoped execution, and list support.
# =============================================================================

[[ -n "${_AB_MOD_MUTEX_LOADED:-}" ]] && return 0
readonly _AB_MOD_MUTEX_LOADED=1

# Lock directory root (configurable via AB_MUTEX_DIR)
_AB_MUTEX_DIR="${AB_MUTEX_DIR:-${AB_CACHE_DIR:-/tmp/astrabash}/mutex}"

# Registry of mutexes acquired by this process: name → "PID:acquired_at"
ab::compat::declare_assoc _AB_MUTEX_REGISTRY
# Ownership tokens per name (2.3.17): the release proof minted at acquire
# time, mirroring the v3 protocol of runtime/lock.sh 2.3.15/2.3.16.
ab::compat::declare_assoc _AB_MUTEX_TOKENS

# Orphaned-tombstone housekeeping (2.3.17): same rationale as runtime/lock.sh
# — a process that dies between the mv-claim and the rm -rf leaves its
# `.dead.*` tombstone in AB_MUTEX_DIR forever. Swept at acquire time (the
# only entry point that runs repeatedly), throttled per process.
AB_MUTEX_TOMBSTONE_TTL_S="${AB_MUTEX_TOMBSTONE_TTL_S:-3600}"
AB_MUTEX_SWEEP_INTERVAL_S="${AB_MUTEX_SWEEP_INTERVAL_S:-60}"
_AB_MUTEX_LAST_SWEEP_S=0

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------
_ab_mutex_lock_dir() { printf '%s/%s.lock' "${_AB_MUTEX_DIR}" "$1"; }
_ab_mutex_pid_file() { printf '%s/%s.lock/pid' "${_AB_MUTEX_DIR}" "$1"; }

_ab_mutex_now() {
  if [[ "${AB_SHELL:-bash}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf '%d' "${EPOCHSECONDS}"
  else
    date +%s 2>/dev/null || printf '0'
  fi
}

# Recycle-proof liveness fingerprint (2.3.18, same protocol as
# runtime/lock.sh / modules/task): kill -0 alone says "some process with
# this pid number exists" — on loaded machines pids are recycled so fast
# that a recycled-alive pid would block stale recovery indefinitely.
# Records are "PID" (legacy) or "PID:STARTTIME"; a zombie counts as dead.
_ab_mutex_own_starttime() {
  # Sets _AB_MUTEX_OWN_STARTTIME to THIS process's /proc starttime (field 22
  # of /proc/<pid>/stat, in clock ticks), or "" when /proc is unavailable
  # (e.g. non-Linux).
  #
  # 2.3.26 fix — the old implementation PRINTED the value and was consumed
  # through a command substitution at both acquire sites:
  #   printf '%s:%s' "${BASHPID}" "$( _ab_mutex_own_starttime )"
  # That $() forks a subshell, and "/proc/self" inside it is the SUBSHELL,
  # not the caller — the recorded fingerprint was a foreign process's
  # starttime. When the fork crosses a 10 ms scheduler tick boundary from
  # the caller (routine under load), contenders compare the record against
  # the live holder's real /proc/<pid>/stat and judge a LIVE holder DEAD,
  # so stale recovery steals (mv) a live holder's lock. Same false-dead
  # class as the task-counter duplicate-ids bug (proved with
  # scripts/diag_starttime_fingerprint.sh: 398/400 mismatches before the
  # fix). Reading through a plain redirection ("read < /proc/self/stat")
  # runs in THIS process — no fork — and the result lands in the global
  # below so the call sites need no substitution either.
  _AB_MUTEX_OWN_STARTTIME=""
  local raw=""
  read -r raw < "/proc/self/stat" 2>/dev/null || return 0
  raw="${raw##*) }"                       # strip "PID (comm) " — comm may contain spaces
  local -a _f=()
  read -r -a _f <<<"${raw}"
  (( ${#_f[@]} >= 20 )) && _AB_MUTEX_OWN_STARTTIME="${_f[19]}"
  return 0
}

_ab_mutex_record_is_holder() {
  local rec="$1" pid start
  pid="${rec%%:*}"
  [[ "${pid}" =~ ^[0-9]+$ ]] || return 1
  start="${rec#*:}"
  if [[ "${start}" =~ ^[0-9]+$ ]]; then
    local raw state now_start
    raw="$(cat "/proc/${pid}/stat" 2>/dev/null || printf '')"
    [[ -n "${raw}" ]] || return 1          # process gone
    raw="${raw##*) }"
    state="${raw%% *}"
    now_start="$(printf '%s' "${raw}" | awk '{print $20}')"
    [[ "${state}" != "Z" && -n "${now_start}" && "${now_start}" == "${start}" ]]
  else
    kill -0 "${pid}" 2>/dev/null           # legacy pid-only record
  fi
}

# Ownership token minted by THIS process — the release proof. Unguessable
# across cooperating processes; the threat model is accidental cross-release,
# not adversaries (same trade-off as runtime/lock.sh).
_ab_mutex_mint_token() {
  printf '%s.%s.%s%s' "${BASHPID:-${$}}" "$(_ab_mutex_now)" "${RANDOM}" "${RANDOM}"
}

# ---------------------------------------------------------------------------
# Internal: stale recovery under the 2.3.17 claim protocol (ported from
# runtime/lock.sh 2.3.15/2.3.16). Three gates, each closing one observed
# race:
#   (1) the pid file must name a DEAD process — a live holder is NEVER
#       touched (this is also what protects a dir observed during the
#       transient no-pid write window);
#   (2) the dir is claimed by ATOMIC RENAME to a private tombstone before
#       any removal — two contenders that both saw the same dead lock cannot
#       both remove it (one rename wins, the loser gets ENOENT and retries
#       mkdir). The pre-2.3.17 bare rm -rf on the path could delete a FRESH
#       foreign directory re-created in the check→act window, leaving its
#       new owner holding a phantom lock — two writers inside the critical
#       section;
#   (3) the claim is RE-VERIFIED INSIDE the tomb: if it turns out to hold a
#       live holder's dir that slipped through the window, it is restored so
#       the owner can release normally.
# Returns 0 if the path is now free (caller retries mkdir), 1 otherwise.
# ---------------------------------------------------------------------------
_ab_mutex_recover_stale() {
  local lock_dir="$1" pid_file="$2"
  local owner_pid tomb tomb_pid
  owner_pid="$(cat "${pid_file}" 2>/dev/null || printf '')"
  if [[ ! "${owner_pid}" =~ ^[0-9]+(:[0-9]+)?$ ]]; then
    return 1          # no readable pid yet — transient window, wait it out
  fi
  if _ab_mutex_record_is_holder "${owner_pid}"; then
    return 1          # live holder (same process) — never touch
  fi
  tomb="${lock_dir}.dead.${BASHPID:-${$}}.${RANDOM}${RANDOM}"
  if ! mv "${lock_dir}" "${tomb}" 2>/dev/null; then
    return 1          # another contender claimed it first — retry mkdir
  fi
  tomb_pid="$(cat "${tomb}/pid" 2>/dev/null || printf '')"
  if [[ "${tomb_pid}" =~ ^[0-9]+$ ]] && ! kill -0 "${tomb_pid}" 2>/dev/null; then
    rm -rf "${tomb}" 2>/dev/null || true
    return 0
  fi
  # A live holder's dir slipped through the claim window — restore it.
  mv "${tomb}" "${lock_dir}" 2>/dev/null || rm -rf "${tomb}" 2>/dev/null || true
  return 1
}

# ---------------------------------------------------------------------------
# Internal: delete orphaned .dead.* tombstones older than the TTL.
# Best-effort and throttled — housekeeping must never break acquire() under
# set -e, and fresh tombstones (a claim mid-recovery) are never touched.
# ---------------------------------------------------------------------------
_ab_mutex_sweep_tombstones() {
  local now_s mtime_s entry age
  now_s="$(_ab_mutex_now)"
  if [[ ! "${now_s}" =~ ^[0-9]+$ ]] || (( now_s == 0 )); then
    return 0
  fi
  if (( now_s - _AB_MUTEX_LAST_SWEEP_S < AB_MUTEX_SWEEP_INTERVAL_S )); then
    return 0
  fi
  _AB_MUTEX_LAST_SWEEP_S="${now_s}"
  for entry in "${_AB_MUTEX_DIR}"/.dead.*; do
    [[ -d "${entry}" ]] || continue
    mtime_s="$(stat -c %Y "${entry}" 2>/dev/null || stat -f %m "${entry}" 2>/dev/null || printf '0')"
    if [[ ! "${mtime_s}" =~ ^[0-9]+$ ]] || (( mtime_s == 0 )); then
      continue
    fi
    age=$(( now_s - mtime_s ))
    if (( age >= AB_MUTEX_TOMBSTONE_TTL_S )); then
      rm -rf "${entry}" 2>/dev/null || true
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::acquire NAME [TIMEOUT_S=30]
# Block until the named mutex is acquired or timeout expires.
# Returns 0 on success, 1 on timeout.
# TIMEOUT_S=0 means "single attempt, never block" — consistent with
# ab::lock::acquire (2.3.17; the old `timeout > 0` guard made a zero timeout
# spin forever, the same latent bug ab::lock::try had).
# ---------------------------------------------------------------------------
ab::mutex::acquire() {
  local name="${1:?mutex name required}" timeout="${2:-30}"
  mkdir -p "${_AB_MUTEX_DIR}" 2>/dev/null || return 1

  # Periodic housekeeping (throttled, best-effort — never aborts acquire).
  _ab_mutex_sweep_tombstones 2>/dev/null || true

  local lock_dir pid_file my_token start_ts elapsed=0
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"
  my_token="$(_ab_mutex_mint_token)"
  start_ts="$(_ab_mutex_now)"

  while ! mkdir "${lock_dir}" 2>/dev/null; do
    # Stale recovery — claim protocol: only provably-dead owners, atomic
    # rename claim, re-verified inside the tomb (see _ab_mutex_recover_stale).
    _ab_mutex_recover_stale "${lock_dir}" "${pid_file}" 2>/dev/null || true

    elapsed=$(($(_ab_mutex_now) - start_ts))
    # The check must fire on the FIRST failed attempt even when timeout=0
    # (0 >= 0) — otherwise a zero timeout spins forever (fixed 2.3.17).
    if ((elapsed >= timeout)); then
      printf '[mutex] timeout acquiring "%s" (waited %ds)\n' "${name}" "${elapsed}" >&2
      return 1
    fi

    sleep 0.05 2>/dev/null || sleep 1
  done

  # Record ownership: the token FIRST (release proof, best-effort — a
  # contender seeing the transient no-token window simply waits, it never
  # acts on it), then the recycle-proof pid fingerprint.
  printf '%s' "${my_token}" >"${lock_dir}/.token" 2>/dev/null || true
  # _ab_mutex_own_starttime sets its global IN THIS PROCESS (a command
  # substitution would fork and fingerprint the fork's /proc/self — see
  # the function for the 2.3.26 false-dead fix).
  _ab_mutex_own_starttime
  printf '%s:%s' "${BASHPID:-${$}}" "${_AB_MUTEX_OWN_STARTTIME}" >"${pid_file}" 2>/dev/null || true
  ab::compat::assoc_set _AB_MUTEX_REGISTRY "${name}" "${BASHPID:-${$}}:$(_ab_mutex_now)"
  ab::compat::assoc_set _AB_MUTEX_TOKENS "${name}" "${my_token}"
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::try_acquire NAME — non-blocking acquire; returns 1 if busy
# ---------------------------------------------------------------------------
ab::mutex::try_acquire() {
  local name="${1:?mutex name required}"
  mkdir -p "${_AB_MUTEX_DIR}" 2>/dev/null || return 1

  local lock_dir pid_file my_token
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"
  my_token="$(_ab_mutex_mint_token)"

  if ! mkdir "${lock_dir}" 2>/dev/null; then
    # Non-blocking: exactly one stale-recovery attempt (claim + re-verify —
    # never a bare rm -rf based on a stale observation; see
    # _ab_mutex_recover_stale), then give up if a contender re-won the race.
    if ! _ab_mutex_recover_stale "${lock_dir}" "${pid_file}" 2>/dev/null; then
      return 1
    fi
    if ! mkdir "${lock_dir}" 2>/dev/null; then
      return 1
    fi
  fi

  printf '%s' "${my_token}" >"${lock_dir}/.token" 2>/dev/null || true
  # See ab::mutex::acquire: the starttime must be fingerprinted IN THIS
  # PROCESS (2.3.26 false-dead fix — a $() fork would read the subshell's
  # /proc/self).
  _ab_mutex_own_starttime
  printf '%s:%s' "${BASHPID:-${$}}" "${_AB_MUTEX_OWN_STARTTIME}" >"${pid_file}" 2>/dev/null || true
  ab::compat::assoc_set _AB_MUTEX_REGISTRY "${name}" "${BASHPID:-${$}}:$(_ab_mutex_now)"
  ab::compat::assoc_set _AB_MUTEX_TOKENS "${name}" "${my_token}"
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::release NAME
# Release a mutex. TWO ownership proofs are required, mirroring the
# runtime/lock.sh protocol (2.3.15/2.3.17):
#   1. TOKEN match — the .token this process minted at acquire time. Closes
#      the verify-then-delete race: between a bare pid check and the rm -rf,
#      the directory could be released and re-created by another process,
#      and the stale check would delete a FRESH FOREIGN directory, leaving
#      its new owner holding a phantom lock.
#   2. PID match — the recorded owner pid equals THIS BASHPID. Closes
#      cross-process release through subshell token inheritance: a subshell
#      inherits its parent's token store, so token match alone would let a
#      child release a lock minted by the parent. (Ownership is recorded
#      with BASHPID at acquire time, so acquire+release within the SAME
#      subshell still succeeds.)
# Refuses (rc=1 + WARN) anything that fails either proof.
# ---------------------------------------------------------------------------
ab::mutex::release() {
  local name="${1:?mutex name required}"
  local lock_dir pid_file
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"

  if [[ ! -d "${lock_dir}" ]]; then
    ab::compat::assoc_unset _AB_MUTEX_TOKENS "${name}" 2>/dev/null || true
    ab::compat::assoc_unset _AB_MUTEX_REGISTRY "${name}" 2>/dev/null || true
    return 0
  fi

  local my_token dir_token owner_pid pid_part
  my_token="$(ab::compat::assoc_get _AB_MUTEX_TOKENS "${name}" 2>/dev/null || printf '')"
  dir_token="$(cat "${lock_dir}/.token" 2>/dev/null || printf '')"
  owner_pid="$(cat "${pid_file}" 2>/dev/null || printf '')"
  pid_part="${owner_pid%%:*}"   # records are "PID" or "PID:STARTTIME" since 2.3.18

  if [[ -z "${my_token}" || "${dir_token}" != "${my_token}" \
    || "${pid_part}" != "${BASHPID:-${$}}" ]]; then
    printf '[mutex] WARN: release refused, "%s" not owned by this process (owner=%s, us=%s, token=%s)\n' \
      "${name}" "${pid_part:-<none>}" "${BASHPID:-${$}}" \
      "$( [[ -n "${my_token}" && "${dir_token}" == "${my_token}" ]] && printf match || printf mismatch )" >&2
    return 1
  fi

  rm -rf "${lock_dir}" 2>/dev/null || true
  ab::compat::assoc_unset _AB_MUTEX_TOKENS "${name}" 2>/dev/null || true
  ab::compat::assoc_unset _AB_MUTEX_REGISTRY "${name}" 2>/dev/null || true
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::with NAME [TIMEOUT_S] FUNC [ARGS...]
# Acquire mutex, run FUNC, release — guaranteed release on exit/error.
# ---------------------------------------------------------------------------
ab::mutex::with() {
  local name="${1:?mutex name required}"
  local timeout=30
  # If second arg looks like a number, treat it as timeout
  if [[ "$2" =~ ^[0-9]+$ ]]; then
    timeout="$2"
    shift 2
  else
    shift 1
  fi
  local func="${1:?function name required}"
  shift

  ab::mutex::acquire "${name}" "${timeout}" || return 1
  local rc=0
  "${func}" "$@" || rc=$?
  ab::mutex::release "${name}" || true
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::mutex::wait NAME [TIMEOUT_S=30]
# Wait until a mutex is free (without acquiring it).
# TIMEOUT_S=0 performs a single check and returns 1 if still held —
# consistent with acquire's zero-timeout semantics (2.3.17).
# ---------------------------------------------------------------------------
ab::mutex::wait() {
  local name="${1:?mutex name required}" timeout="${2:-30}"
  local start_ts elapsed=0
  start_ts="$(_ab_mutex_now)"

  while ab::mutex::is_held "${name}"; do
    elapsed=$(($(_ab_mutex_now) - start_ts))
    if ((elapsed >= timeout)); then
      return 1
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::is_held NAME — returns 0 if locked (by anyone)
# ---------------------------------------------------------------------------
ab::mutex::is_held() {
  [[ -d "$(_ab_mutex_lock_dir "${1:?}")" ]]
}

# ---------------------------------------------------------------------------
# ab::mutex::owner NAME — print PID of owner, or 0 if free
# ---------------------------------------------------------------------------
ab::mutex::owner() {
  local pid_file _rec
  pid_file="$(_ab_mutex_pid_file "${1:?}")"
  if [[ -f "${pid_file}" ]]; then
    # The pid file records "PID:STARTTIME" since 2.3.18; owner() returns
    # the bare PID per its documented contract.
    _rec="$(cat "${pid_file}" 2>/dev/null || printf '0')"
    printf '%s' "${_rec%%:*}"
  else
    printf '0'
  fi
}

# ---------------------------------------------------------------------------
# ab::mutex::list — list all active mutexes
# ---------------------------------------------------------------------------
ab::mutex::list() {
  [[ ! -d "${_AB_MUTEX_DIR}" ]] && return 0
  local d mname owner_pid alive
  for d in "${_AB_MUTEX_DIR}"/*.lock; do
    [[ -d "${d}" ]] || continue
    mname="${d%.lock}"
    mname="${mname##*/}"
    owner_pid="$(ab::mutex::owner "${mname}")"
    # A pid of 0 means "free/unknown" — kill -0 0 probes the whole process
    # group and would wrongly report every free mutex as alive.
    alive="no"
    if [[ "${owner_pid}" =~ ^[1-9][0-9]*$ ]] && kill -0 "${owner_pid}" 2>/dev/null; then
      alive="yes"
    fi
    printf '%-30s  pid=%-8s  alive=%s\n' "${mname}" "${owner_pid}" "${alive}"
  done
}

# ---------------------------------------------------------------------------
# ab::mutex::release_all — release all mutexes acquired by this process
# ---------------------------------------------------------------------------
ab::mutex::release_all() {
  local name
  for name in $(ab::compat::assoc_keys _AB_MUTEX_REGISTRY 2>/dev/null); do
    ab::mutex::release "${name}" 2>/dev/null || true
  done
  # Successful releases drop their token; clear any residue (refused
  # releases keep their token entry — they never held the dir).
  for name in $(ab::compat::assoc_keys _AB_MUTEX_TOKENS 2>/dev/null); do
    ab::compat::assoc_unset _AB_MUTEX_TOKENS "${name}" 2>/dev/null || true
  done
}
