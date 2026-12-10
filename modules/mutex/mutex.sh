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

# ---------------------------------------------------------------------------
# ab::mutex::acquire NAME [TIMEOUT_S=30]
# Block until the named mutex is acquired or timeout expires.
# Returns 0 on success, 1 on timeout.
# ---------------------------------------------------------------------------
ab::mutex::acquire() {
  local name="${1:?mutex name required}" timeout="${2:-30}"
  mkdir -p "${_AB_MUTEX_DIR}" 2>/dev/null || return 1

  local lock_dir pid_file start_ts elapsed=0
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"
  start_ts="$(_ab_mutex_now)"

  while ! mkdir "${lock_dir}" 2>/dev/null; do
    # Stale lock recovery: owner PID no longer alive
    if [[ -f "${pid_file}" ]]; then
      local owner_pid
      owner_pid="$(cat "${pid_file}" 2>/dev/null || printf '0')"
      if [[ "${owner_pid}" != "0" ]] && ! kill -0 "${owner_pid}" 2>/dev/null; then
        rm -rf "${lock_dir}" 2>/dev/null || true
        continue
      fi
    fi

    elapsed=$(($(_ab_mutex_now) - start_ts))
    if ((timeout > 0 && elapsed >= timeout)); then
      printf '[mutex] timeout acquiring "%s" (waited %ds)\n' "${name}" "${elapsed}" >&2
      return 1
    fi

    sleep 0.05 2>/dev/null || sleep 1
  done

  # Record ownership
  printf '%s' "${BASHPID:-${$}}" >"${pid_file}" 2>/dev/null || true
  ab::compat::assoc_set _AB_MUTEX_REGISTRY "${name}" "${BASHPID:-${$}}:$(_ab_mutex_now)"
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::try_acquire NAME — non-blocking acquire; returns 1 if busy
# ---------------------------------------------------------------------------
ab::mutex::try_acquire() {
  local name="${1:?mutex name required}"
  mkdir -p "${_AB_MUTEX_DIR}" 2>/dev/null || return 1

  local lock_dir pid_file
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"

  if ! mkdir "${lock_dir}" 2>/dev/null; then
    # Attempt stale recovery once
    if [[ -f "${pid_file}" ]]; then
      local owner_pid
      owner_pid="$(cat "${pid_file}" 2>/dev/null || printf '0')"
      if [[ "${owner_pid}" != "0" ]] && ! kill -0 "${owner_pid}" 2>/dev/null; then
        rm -rf "${lock_dir}" 2>/dev/null || true
        mkdir "${lock_dir}" 2>/dev/null || return 1
      else
        return 1
      fi
    else
      return 1
    fi
  fi

  printf '%s' "${BASHPID:-${$}}" >"${pid_file}" 2>/dev/null || true
  ab::compat::assoc_set _AB_MUTEX_REGISTRY "${name}" "${BASHPID:-${$}}:$(_ab_mutex_now)"
  return 0
}

# ---------------------------------------------------------------------------
# ab::mutex::release NAME
# Release a mutex. Only the owner (same PID) may release it.
# ---------------------------------------------------------------------------
ab::mutex::release() {
  local name="${1:?mutex name required}"
  local lock_dir pid_file
  lock_dir="$(_ab_mutex_lock_dir "${name}")"
  pid_file="$(_ab_mutex_pid_file "${name}")"

  if [[ ! -d "${lock_dir}" ]]; then
    return 0
  fi

  if [[ -f "${pid_file}" ]]; then
    local owner_pid
    owner_pid="$(cat "${pid_file}" 2>/dev/null || printf '0')"
    # Ownership is recorded with BASHPID at acquire time (see acquire/try_acquire),
    # so the release check MUST use the same value. '$$' stays the parent shell's
    # PID inside subshells/command substitutions, which would wrongly reject a
    # legitimate release from the very subshell that acquired the lock.
    if [[ "${owner_pid}" != "${BASHPID:-${$}}" ]]; then
      printf '[mutex] WARN: "%s" owned by PID %s, not us (%s)\n' \
        "${name}" "${owner_pid}" "${BASHPID:-${$}}" >&2
      return 1
    fi
  fi

  rm -rf "${lock_dir}" 2>/dev/null || true
  ab::compat::assoc_unset _AB_MUTEX_REGISTRY "${name}"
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
# ---------------------------------------------------------------------------
ab::mutex::wait() {
  local name="${1:?mutex name required}" timeout="${2:-30}"
  local start_ts elapsed=0
  start_ts="$(_ab_mutex_now)"

  while ab::mutex::is_held "${name}"; do
    elapsed=$(($(_ab_mutex_now) - start_ts))
    ((timeout > 0 && elapsed >= timeout)) && return 1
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
  local pid_file
  pid_file="$(_ab_mutex_pid_file "${1:?}")"
  if [[ -f "${pid_file}" ]]; then
    cat "${pid_file}" 2>/dev/null || printf '0'
  else
    printf '0'
  fi
}

# ---------------------------------------------------------------------------
# ab::mutex::list — list all active mutexes
# ---------------------------------------------------------------------------
ab::mutex::list() {
  [[ ! -d "${_AB_MUTEX_DIR}" ]] && return 0
  local d mname owner_pid
  for d in "${_AB_MUTEX_DIR}"/*.lock; do
    [[ -d "${d}" ]] || continue
    mname="${d%.lock}"
    mname="${mname##*/}"
    owner_pid="$(ab::mutex::owner "${mname}")"
    printf '%-30s  pid=%-8s  alive=%s\n' \
      "${mname}" "${owner_pid}" \
      "$(kill -0 "${owner_pid}" 2>/dev/null && printf 'yes' || printf 'no')"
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
}
