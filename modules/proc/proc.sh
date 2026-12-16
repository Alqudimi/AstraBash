#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: proc — Process Management
# =============================================================================

[[ -n "${_AB_MOD_PROC_LOADED:-}" ]] && return 0
readonly _AB_MOD_PROC_LOADED=1

declare -gA _AB_PROC_BG_JOBS=() # name → pid
_AB_PROC_LAST_RC=0
_AB_PROC_LAST_OUTPUT=""

# ---------------------------------------------------------------------------
# Basic execution
# ---------------------------------------------------------------------------

# Run a command, capture output and exit code
ab::proc::run() {
  local output rc
  output="$("$@" 2>&1)"
  rc=$?
  _AB_PROC_LAST_RC="${rc}"
  _AB_PROC_LAST_OUTPUT="${output}"
  printf '%s' "${output}"
  return "${rc}"
}

ab::proc::capture() {
  "$@" 2>/dev/null
}

ab::proc::capture_stderr() {
  # shellcheck disable=SC2069
  "$@" 2>&1 >/dev/null
}

ab::proc::exit_code() {
  printf '%d' "${_AB_PROC_LAST_RC}"
}

# Run in background, register with name
ab::proc::run_bg() {
  local name="$1"
  shift
  "$@" &
  local pid=$!
  ab::compat::assoc_set _AB_PROC_BG_JOBS "${name}" "${pid}"
  printf '%d' "${pid}"
}

# Run commands in parallel, wait for all
ab::proc::run_parallel() {
  local pids=()
  local cmd
  for cmd in "$@"; do
    eval "${cmd}" &
    pids+=($!)
  done
  local rc=0 pid
  for pid in "${pids[@]}"; do
    wait "${pid}" || rc=$?
  done
  return "${rc}"
}

# Run a pipeline of commands (cmd1 | cmd2 | cmd3)
ab::proc::run_pipeline() {
  eval "$*"
}

# Run with timeout
ab::proc::run_with_timeout() {
  local timeout="$1"
  shift
  ab::error::timeout "${timeout}" "$@"
}

# Run with retry
ab::proc::run_retry() {
  local max_attempts="$1" delay="${2:-1}"
  shift 2
  ab::error::retry "${max_attempts}" "${delay}" "$@"
}

# ---------------------------------------------------------------------------
# Process control
# ---------------------------------------------------------------------------

ab::proc::kill() {
  local pid="${1}" sig="${2:-TERM}"
  kill -"${sig}" "${pid}" 2>/dev/null
}

ab::proc::kill_tree() {
  local pid="$1" sig="${2:-TERM}"
  local children
  children="$(ab::proc::children "${pid}")"
  local child
  for child in ${children}; do
    ab::proc::kill_tree "${child}" "${sig}" || true
  done
  kill -"${sig}" "${pid}" 2>/dev/null || true
}

ab::proc::signal() {
  local pid="$1" sig="$2"
  kill -"${sig}" "${pid}" 2>/dev/null
}

ab::proc::pid_of() {
  local name="$1"
  pgrep -x "${name}" 2>/dev/null ||
    ps aux 2>/dev/null | awk -v n="${name}" '$11~n {print $2}' | head -1
}

ab::proc::is_running() {
  local pid="$1"
  if [[ "${pid}" =~ ^[0-9]+$ ]]; then
    kill -0 "${pid}" 2>/dev/null
  else
    pgrep -x "${pid}" &>/dev/null
  fi
}

ab::proc::wait_for() {
  local pid="$1" timeout="${2:-30}" elapsed=0
  while kill -0 "${pid}" 2>/dev/null; do
    sleep 1
    elapsed=$((elapsed + 1))
    if ((elapsed >= timeout)); then
      ab::error::throw "${AB_ERR_TIMEOUT}" "Process ${pid} did not exit within ${timeout}s"
      return 1
    fi
  done
}

ab::proc::wait_all() {
  wait
}

# ---------------------------------------------------------------------------
# Process info
# ---------------------------------------------------------------------------

ab::proc::list() {
  ps aux 2>/dev/null | tail -n +2
}

ab::proc::children() {
  local ppid="$1"
  ps -o pid= --ppid "${ppid}" 2>/dev/null ||
    ps aux 2>/dev/null | awk -v p="${ppid}" '$3==p {print $2}'
}

ab::proc::parent() {
  # Default to the real current process (BASHPID), not the originating shell.
  local pid="${1:-${BASHPID:-${$}}}"
  ps -o ppid= -p "${pid}" 2>/dev/null | tr -d ' '
}

ab::proc::cpu_pct() {
  local pid="${1:-${BASHPID:-${$}}}"
  ps -o %cpu= -p "${pid}" 2>/dev/null | tr -d ' '
}

ab::proc::mem_pct() {
  local pid="${1:-${BASHPID:-${$}}}"
  ps -o %mem= -p "${pid}" 2>/dev/null | tr -d ' '
}

# ---------------------------------------------------------------------------
# Daemon
# ---------------------------------------------------------------------------

ab::proc::daemonize() {
  local cmd="$1" pidfile="${2:-}"
  (
    # Double-fork to detach from terminal
    setsid "$@" &>/dev/null &
    local pid=$!
    [[ -n "${pidfile}" ]] && printf '%d' "${pid}" >"${pidfile}"
    disown "${pid}" 2>/dev/null
  ) &
  disown $! 2>/dev/null || true
}

# PID file locking (singleton process guard)
ab::proc::lock_pid() {
  local pidfile="$1"
  if [[ -f "${pidfile}" ]]; then
    local existing_pid
    # "|| printf ''" (2.3.22 set -e hardening): TOCTOU-safe — the pid file
    # can vanish between the test and the read; an empty value then falls
    # through to the dead-pid path (kill -0 "" fails) and a clean re-lock.
    existing_pid="$(cat "${pidfile}" 2>/dev/null || printf '')"
    if kill -0 "${existing_pid}" 2>/dev/null; then
      ab::error::throw "${AB_ERR_GENERIC}" "Process already running (pid=${existing_pid})"
      return 1
    fi
    rm -f "${pidfile}"
  fi
  # Record the real current-process PID (BASHPID). '$$' inside subshells or
  # command substitutions would point at the parent shell, breaking the
  # singleton guard for the actual process holding the lock.
  printf '%d' "${BASHPID:-${$}}" >"${pidfile}"
}

ab::proc::release_pid() {
  local pidfile="$1"
  rm -f "${pidfile}" 2>/dev/null
}
