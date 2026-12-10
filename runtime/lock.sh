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
# Lock directory layout:
#   ${AB_LOCK_DIR:-/tmp/astrabash.locks}/<lock_name>/
#     pid    — owning PID
#     host   — hostname
#     ts     — acquisition timestamp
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

# Track locks acquired by this process for cleanup
ab::compat::declare_array _AB_LOCK_OWNED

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
# ab::lock::acquire LOCK_NAME [TIMEOUT_S]
# Blocks until lock is acquired or timeout expires.
# Returns 0 on success, 1 on timeout.
# ---------------------------------------------------------------------------
ab::lock::acquire() {
  local name="$1" timeout="${2:-${AB_LOCK_DEFAULT_TIMEOUT}}"
  local lock_dir
  lock_dir="$(_ab_lock_dir "${name}")"

  mkdir -p "${AB_LOCK_DIR}" 2>/dev/null || true

  # Use integer centiseconds to avoid awk/float — poll=0.05s → 5 cs
  local _poll_cs=5
  local elapsed_cs=0
  local poll="${AB_LOCK_POLL_INTERVAL}"

  while true; do
    # Atomic mkdir — succeeds only if directory doesn't exist
    if mkdir "${lock_dir}" 2>/dev/null; then
      # Write lock metadata
      printf '%s' "${BASHPID:-${$}}" >"${lock_dir}/pid" 2>/dev/null
      printf '%s' "${HOSTNAME:-$(hostname 2>/dev/null)}" >"${lock_dir}/host" 2>/dev/null
      printf '%d' "$(ab::compat::hrtime_ms 2>/dev/null || date +%s%3N)" \
        >"${lock_dir}/ts" 2>/dev/null

      # Track for cleanup
      _AB_LOCK_OWNED+=("${name}")

      if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
        printf '[lock] acquired: %s (pid=%s)\n' "${name}" "${BASHPID:-${$}}" >&2
      fi
      return 0
    fi

    # Check if owner is still alive (stale lock recovery).
    # The pid must be a valid number: a partial/garbage read must never be
    # mistaken for a dead owner, otherwise we could delete a live lock.
    # `cat || printf ''` keeps the assignment's exit status 0 even when the
    # pid file does not exist yet (transient window right after mkdir) —
    # otherwise `set -e` callers would abort inside acquire.
    local owner_pid
    owner_pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
    if [[ "${owner_pid}" =~ ^[0-9]+$ ]] && ! kill -0 "${owner_pid}" 2>/dev/null; then
      # Stale lock — owner process is dead, remove it
      rm -rf "${lock_dir}" 2>/dev/null
      continue
    fi

    # Timeout check — pure-bash integer arithmetic (elapsed tracked in centiseconds)
    if ((timeout > 0 && elapsed_cs >= timeout * 100)); then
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
# Releases a named lock. Safe to call even if not held.
# ---------------------------------------------------------------------------
ab::lock::release() {
  local name="$1"
  local lock_dir
  lock_dir="$(_ab_lock_dir "${name}")"

  # Verify we own it before releasing: the pid file must exist AND match this
  # process. An empty/missing pid file means either (a) another process just
  # created the lock dir and is about to write its pid (transient window), or
  # (b) a corrupted lock — in both cases removing the directory would break
  # mutual exclusion, so we refuse to release what we cannot prove we own.
  local owner_pid
  owner_pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
  if [[ -z "${owner_pid}" || "${owner_pid}" != "${BASHPID:-${$}}" ]]; then
    printf '[lock] WARN: release refused, lock not owned by this process: %s (owner=%s, us=%s)\n' \
      "${name}" "${owner_pid:-<none>}" "${BASHPID:-${$}}" >&2
    return 1
  fi

  rm -rf "${lock_dir}" 2>/dev/null

  # Remove from owned list
  local new_owned=()
  local n
  for n in "${_AB_LOCK_OWNED[@]:-}"; do
    [[ "${n}" != "${name}" ]] && new_owned+=("${n}")
  done
  _AB_LOCK_OWNED=("${new_owned[@]:-}")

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
  [[ -f "${lock_dir}/pid" ]] && cat "${lock_dir}/pid" 2>/dev/null || printf ''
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
  ab::lock::release "${name}"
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
  ab::lock::release "${name}"
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::lock::try LOCK_NAME CMD [ARGS...]
# Attempt to acquire lock immediately (no wait). Returns 1 if not available.
# ---------------------------------------------------------------------------
ab::lock::try() {
  local name="$1"
  shift
  ab::lock::acquire "${name}" 0 2>/dev/null || return 1
  local rc=0
  "$@" || rc=$?
  ab::lock::release "${name}"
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
  # Clean up empty lock base dir if we created it
  rmdir "${AB_LOCK_DIR}" 2>/dev/null || true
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
