#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: task — Background Task Manager & Job Queue
# =============================================================================
# Manages background shell jobs with:
#   - Named tasks with status tracking
#   - Parallel execution with configurable concurrency
#   - Wait/cancel/status operations
#   - Captured stdout/stderr per task
#   - Callbacks on completion/failure
#   - Pipeline and pool modes
# =============================================================================

[[ -n "${_AB_MOD_TASK_LOADED:-}" ]] && return 0
readonly _AB_MOD_TASK_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
_AB_TASK_MAX_JOBS=4
_AB_TASK_COUNTER=0
_AB_TASK_TMPDIR="${TMPDIR:-/tmp}/astrabash.tasks.$$"
# Last task ID created by run_async — read this instead of using TID=$(run_async ...)
# because $() waits for background jobs before returning (bash behaviour).
_AB_TASK_LAST_ID=""

ab::compat::declare_assoc _AB_TASK_PIDS      # task_id → PID
ab::compat::declare_assoc _AB_TASK_STATUS    # task_id → running|done|failed|cancelled
ab::compat::declare_assoc _AB_TASK_EXIT_CODE # task_id → exit code
ab::compat::declare_assoc _AB_TASK_LABELS    # task_id → human label
ab::compat::declare_assoc _AB_TASK_ON_DONE   # task_id → completion callback fn
ab::compat::declare_assoc _AB_TASK_ON_FAIL   # task_id → failure callback fn

mkdir -p "${_AB_TASK_TMPDIR}" 2>/dev/null || true

# Cleanup on exit
_ab_task_cleanup_handler() {
  ab::task::cancel_all 2>/dev/null || true
  rm -rf "${_AB_TASK_TMPDIR}" 2>/dev/null || true
}
trap '_ab_task_cleanup_handler' EXIT

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ab::task::set_max_jobs() { _AB_TASK_MAX_JOBS="${1:-4}"; }
ab::task::get_max_jobs() { printf '%d' "${_AB_TASK_MAX_JOBS}"; }

# ---------------------------------------------------------------------------
# Internal: generate unique task ID
# ---------------------------------------------------------------------------
_ab_task_new_id() {
  # NOTE: the counter MUST live in a file. The documented usage
  #   TID="$(ab::task::run_async ...)"
  # executes this function inside a command-substitution subshell, so any
  # in-memory counter increment is lost and every task would collide on
  # the same id "task_1" (status/rc/output files would overwrite each
  # other). The per-shell _AB_TASK_TMPDIR makes the file counter private
  # to this shell instance.
  #
  # The read-increment-write cycle is guarded by an atomic mkdir lock.
  # The documented parallel pattern
  #   ab::task::run_async ... &
  # mints ids from several subshells of the same shell simultaneously;
  # mkdir(2) is atomic, so exactly one contender wins and ids stay
  # unique. Since 2.3.15 the winner writes its pid inside the lock dir
  # and a contender that finds the holder DEAD steals the directory
  # instead of degrading. The wait budget is 500 x 10ms (5s) — 20x the
  # old 250ms, which a loaded CI runner could legitimately exceed while
  # the holder was alive and slow, minting duplicate ids (observed:
  # 10 parallel spawns -> 9 unique ids). Degradation now requires the
  # holder to stay ALIVE for the whole 5s window — pathological, not
  # merely slow. The shell-level EXIT trap removes the whole tmpdir
  # (lock included) on normal termination.
  local cfile="${_AB_TASK_TMPDIR}/.counter"
  local lock_dir="${_AB_TASK_TMPDIR}/.counter.lock.d"
  mkdir -p "${_AB_TASK_TMPDIR}" 2>/dev/null || true

  local locked=0 tries=0 holder_pid="" tomb tomb_pid
  local n=0
  while :; do
    if mkdir "${lock_dir}" 2>/dev/null; then
      # Identity for contender-side liveness checks (best-effort).
      # PID:STARTTIME — see _ab_task_record_is_holder.
      # _ab_task_own_starttime sets its global IN THIS PROCESS (a command
      # substitution here would fork, and the fork's /proc/self starttime
      # is a foreign process's — see the function for the 2.3.26 fix).
      _ab_task_own_starttime
      printf '%s:%s' "${BASHPID:-${$}}" "${_AB_TASK_OWN_STARTTIME}" >"${lock_dir}/pid" 2>/dev/null || true
      locked=1
    else
      holder_pid="$(cat "${lock_dir}/pid" 2>/dev/null || printf '')"
      if [[ "${holder_pid}" =~ ^[0-9]+(:[0-9]+)?$ ]] \
        && ! _ab_task_record_is_holder "${holder_pid}"; then
        # Holder is provably dead. Claim the dir by ATOMIC RENAME, then
        # RE-VERIFY inside the tomb — the exact protocol of runtime/lock.sh
        # 2.3.16. Our dead-holder observation was made against the PATH, not
        # the directory: between that cat(1) and the mv below, another
        # contender may have tombstoned the dir we observed and a new winner
        # may have recreated a FRESH directory at the same path. A bare
        # rm -rf on the path would then destroy a live winner's lock and put
        # two contenders inside the counter critical section (duplicate ids).
        # One rename wins; the loser retries mkdir. If the claimed tomb turns
        # out to hold a LIVE holder's dir that slipped through the window, it
        # is restored so the holder can release normally.
        tomb="${lock_dir}.dead.${BASHPID:-${$}}.$RANDOM$RANDOM"
        if mv "${lock_dir}" "${tomb}" 2>/dev/null; then
          tomb_pid="$(cat "${tomb}/pid" 2>/dev/null || printf '')"
          if [[ "${tomb_pid}" =~ ^[0-9]+(:[0-9]+)?$ ]] \
            && ! _ab_task_record_is_holder "${tomb_pid}"; then
            rm -rf "${tomb}" 2>/dev/null || true
          else
            mv "${tomb}" "${lock_dir}" 2>/dev/null || rm -rf "${tomb}" 2>/dev/null || true
          fi
        fi
      elif (( tries >= 500 )); then
        # Budget exhausted while a foreign/permanently-pid-less dir occupies
        # the path (its contract: wait, then degrade — the dir is preserved).
        # Read-increment-write UNLOCKED, but re-check the dir IMMEDIATELY
        # before the write: if a real holder appeared in the meantime, keep
        # waiting instead of corrupting the counter — the race window shrinks
        # from the whole budget to the microseconds between check and write.
        if [[ -d "${lock_dir}" ]]; then
          if [[ -f "${cfile}" ]]; then
            n="$(cat "${cfile}" 2>/dev/null || printf '0')"
            [[ "${n}" =~ ^[0-9]+$ ]] || n=0
          fi
          n=$(( n + 1 ))
          printf '%d' "${n}" >"${cfile}" 2>/dev/null || true
          break
        fi
        # The dir vanished between attempts — the holder finished; the next
        # iteration takes the locked path.
      fi
    fi

    if (( locked == 1 )); then
      # Exclusive read-increment-write inside the mkdir lock.
      if [[ -f "${cfile}" ]]; then
        n="$(cat "${cfile}" 2>/dev/null || printf '0')"
        [[ "${n}" =~ ^[0-9]+$ ]] || n=0
      fi
      n=$(( n + 1 ))
      printf '%d' "${n}" >"${cfile}" 2>/dev/null || true
      rm -rf "${lock_dir}" 2>/dev/null || true
      break
    fi
    sleep 0.01 2>/dev/null || true
    tries=$(( tries + 1 ))
  done

  _AB_TASK_COUNTER="${n}"
  _AB_TASK_NEW_ID="$(printf 'task_%d' "${n}")"
}

_ab_task_output_file() { printf '%s/%s.out' "${_AB_TASK_TMPDIR}" "$1"; }
_ab_task_err_file() { printf '%s/%s.err' "${_AB_TASK_TMPDIR}" "$1"; }

# ---------------------------------------------------------------------------
# Recycle-proof liveness fingerprint (2.3.18, same protocol as
# runtime/lock.sh): pids are reused aggressively on loaded machines, so
# kill -0 alone cannot prove THE holder is alive — a recycled-alive pid
# blocked the counter-lock steal for the whole 5 s budget under load and
# degraded minting to duplicate ids (observed on a 1-CPU full-suite run).
# Records are "PID" (legacy) or "PID:STARTTIME" where STARTTIME is field
# 22 of /proc/<pid>/stat. A zombie (state Z) counts as dead.
# ---------------------------------------------------------------------------
_ab_task_own_starttime() {
  # Sets _AB_TASK_OWN_STARTTIME to THIS process's /proc starttime (field 22
  # of /proc/<pid>/stat, in clock ticks), or "" when /proc is unavailable
  # (e.g. non-Linux).
  #
  # 2.3.26 fix — the old implementation PRINTED the value and was consumed
  # through a command substitution:
  #   printf '%s:%s' "${BASHPID}" "$( _ab_task_own_starttime )"
  # That $() forks a subshell, and "/proc/self" inside it is the SUBSHELL,
  # not the caller — so the recorded fingerprint was a foreign process's
  # starttime. In the common case the fork lands in the same 10 ms scheduler
  # tick as the caller and the value accidentally matches; under load the
  # fork crosses the tick boundary, the fingerprint stops matching the live
  # holder's /proc/<pid>/stat, and contenders judge a LIVE holder DEAD. The
  # claim protocol then steals (mv) and destroys a live holder's lock dir
  # and two contenders enter the counter critical section at once —
  # duplicate task ids (observed once under full-suite load: "10 parallel
  # spawns -> 9 unique ids"; reproduced 4/40 batches with
  # scripts/repro_task_id_dup.sh and 398/400 fingerprint mismatches with
  # scripts/diag_starttime_fingerprint.sh). Reading through a plain
  # redirection ("read < /proc/self/stat") runs in THIS process — no fork,
  # so /proc/self is genuinely the caller. The result is returned via the
  # global below (not stdout) so the call site needs no substitution either.
  _AB_TASK_OWN_STARTTIME=""
  local raw=""
  read -r raw < "/proc/self/stat" 2>/dev/null || return 0
  raw="${raw##*) }"                       # strip "PID (comm) " — comm may contain spaces
  local -a _f=()
  read -r -a _f <<<"${raw}"
  (( ${#_f[@]} >= 20 )) && _AB_TASK_OWN_STARTTIME="${_f[19]}"
  return 0
}

_ab_task_record_is_holder() {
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

# ---------------------------------------------------------------------------
# ab::task::run CMD [ARGS...] — run synchronously, return exit code
# ---------------------------------------------------------------------------
ab::task::run() {
  "$@"
}

# ---------------------------------------------------------------------------
# ab::task::run_async [--label LABEL] [--done FN] [--fail FN] CMD [ARGS...]
# Run a command asynchronously. Prints task_id to stdout.
# ---------------------------------------------------------------------------
ab::task::run_async() {
  local label="" on_done="" on_fail=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --label)
        label="$2"
        shift 2
        ;;
      --done)
        on_done="$2"
        shift 2
        ;;
      --fail)
        on_fail="$2"
        shift 2
        ;;
      *) break ;;
    esac
  done

  local task_id
  _ab_task_new_id                       # sets _AB_TASK_NEW_ID in this shell
  task_id="${_AB_TASK_NEW_ID}"
  local out_file err_file
  out_file="$(_ab_task_output_file "${task_id}")"
  err_file="$(_ab_task_err_file "${task_id}")"

  local cmd_label="${label:-$*}"
  ab::compat::assoc_set _AB_TASK_LABELS "${task_id}" "${cmd_label}"
  ab::compat::assoc_set _AB_TASK_STATUS "${task_id}" "running"
  ab::compat::assoc_set _AB_TASK_EXIT_CODE "${task_id}" ""
  [[ -n "${on_done}" ]] && ab::compat::assoc_set _AB_TASK_ON_DONE "${task_id}" "${on_done}"
  [[ -n "${on_fail}" ]] && ab::compat::assoc_set _AB_TASK_ON_FAIL "${task_id}" "${on_fail}"

  # Write initial state to files so parent shell can read after TID=$(run_async ...)
  printf 'running' >"${_AB_TASK_TMPDIR}/${task_id}.status"
  printf '%s' "${cmd_label}" >"${_AB_TASK_TMPDIR}/${task_id}.label"
  [[ -n "${on_done}" ]] && printf '%s' "${on_done}" >"${_AB_TASK_TMPDIR}/${task_id}.on_done"
  [[ -n "${on_fail}" ]] && printf '%s' "${on_fail}" >"${_AB_TASK_TMPDIR}/${task_id}.on_fail"

  # Launch in background
  {
    local rc=0
    "$@" >"${out_file}" 2>"${err_file}" || rc=$?
    # Write exit code and final status to files
    printf '%d' "${rc}" >"${_AB_TASK_TMPDIR}/${task_id}.rc"
    if [[ "${rc}" -eq 0 ]]; then
      printf 'done' >"${_AB_TASK_TMPDIR}/${task_id}.status"
    else
      printf 'failed' >"${_AB_TASK_TMPDIR}/${task_id}.status"
    fi
  } &

  local pid=$!
  # Disown prevents SIGHUP from killing this job when a $() subshell exits,
  # which enables the TID=$(run_async ...) usage pattern. We rely on the
  # .rc/.status files for completion detection instead of wait(1).
  disown "${pid}" 2>/dev/null || true

  ab::compat::assoc_set _AB_TASK_PIDS "${task_id}" "${pid}"
  # Write PID to file for cross-subshell visibility
  printf '%d' "${pid}" >"${_AB_TASK_TMPDIR}/${task_id}.pid"

  # Store last task ID in global so callers can use:
  #   ab::task::run_async sleep 5
  #   TID="${_AB_TASK_LAST_ID}"
  # instead of TID=$(run_async sleep 5) which blocks until the task finishes.
  _AB_TASK_LAST_ID="${task_id}"
  printf '%s' "${task_id}"
}

# ---------------------------------------------------------------------------
# ab::task::wait TASK_ID — wait for specific task, return its exit code
# ---------------------------------------------------------------------------
ab::task::wait() {
  local task_id="$1"
  local pid
  pid="$(ab::compat::assoc_get _AB_TASK_PIDS "${task_id}" 2>/dev/null)"
  # Fall back to pid file (task may have been created in a subshell via TID=$(run_async ...))
  if [[ -z "${pid}" ]]; then
    local pid_file="${_AB_TASK_TMPDIR}/${task_id}.pid"
    # || printf '': the file can vanish between -f and cat (concurrent task
    # cleanup) — TOCTOU; an empty pid keeps the documented return 1 path.
    [[ -f "${pid_file}" ]] && pid="$(cat "${pid_file}" 2>/dev/null || printf '')"
  fi
  [[ -z "${pid}" ]] && return 1

  local rc=0
  local rc_file="${_AB_TASK_TMPDIR}/${task_id}.rc"

  # The .rc file is the AUTHORITATIVE completion record. run_async DISOWNS
  # its jobs, so the builtin `wait <pid>` is undefined for that pid — and
  # on a loaded machine the kernel recycles the pid to a NEW child of this
  # shell, making the builtin return THAT process's exit code (observed
  # under a 1-CPU full-suite run: a `false` task reported status=done with
  # exit_code 0 because wait(1) hit a recycled child while the .rc file
  # correctly said 1). Poll the file first; its writer is the background
  # job itself, which flushes it before exiting.
  local deadline
  deadline="$(($(date +%s) + 300))"   # 5-minute safety timeout
  while [[ ! -f "${rc_file}" ]]; do
    sleep 0.05 2>/dev/null || sleep 1
    (($(date +%s) > deadline)) && break
  done
  if [[ -f "${rc_file}" ]]; then
    rc="$(cat "${rc_file}" 2>/dev/null || printf '0')"
    [[ "${rc}" =~ ^[0-9]+$ ]] || rc=0
  else
    # No .rc record after 300 s: the job never completed. Report a timeout
    # honestly (rc=124 convention) instead of silently claiming success.
    ab::compat::assoc_set _AB_TASK_EXIT_CODE "${task_id}" "124"
    ab::compat::assoc_set _AB_TASK_STATUS "${task_id}" "failed"
    return 124
  fi

  ab::compat::assoc_set _AB_TASK_EXIT_CODE "${task_id}" "${rc}"
  if [[ "${rc}" -eq 0 ]]; then
    ab::compat::assoc_set _AB_TASK_STATUS "${task_id}" "done"
    local cb
    cb="$(ab::compat::assoc_get _AB_TASK_ON_DONE "${task_id}" 2>/dev/null)"
    if [[ -z "${cb}" ]]; then
      local cb_file="${_AB_TASK_TMPDIR}/${task_id}.on_done"
      # || printf '': TOCTOU with concurrent task cleanup (see wait)
      [[ -f "${cb_file}" ]] && cb="$(cat "${cb_file}" 2>/dev/null || printf '')"
    fi
    [[ -n "${cb}" ]] && ab::compat::function_exists "${cb}" && "${cb}" "${task_id}" || true
  else
    ab::compat::assoc_set _AB_TASK_STATUS "${task_id}" "failed"
    local cb
    cb="$(ab::compat::assoc_get _AB_TASK_ON_FAIL "${task_id}" 2>/dev/null)"
    if [[ -z "${cb}" ]]; then
      local cb_file="${_AB_TASK_TMPDIR}/${task_id}.on_fail"
      # || printf '': TOCTOU with concurrent task cleanup (see wait)
      [[ -f "${cb_file}" ]] && cb="$(cat "${cb_file}" 2>/dev/null || printf '')"
    fi
    [[ -n "${cb}" ]] && ab::compat::function_exists "${cb}" && "${cb}" "${task_id}" "${rc}" || true
  fi

  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::task::wait_all — wait for all running tasks
# ---------------------------------------------------------------------------
ab::task::wait_all() {
  local task_id rc=0 any_failed=0
  for task_id in $(ab::compat::assoc_keys _AB_TASK_PIDS | tr ' ' '\n'); do
    local status
    status="$(ab::compat::assoc_get _AB_TASK_STATUS "${task_id}")"
    [[ "${status}" == "running" ]] || continue
    ab::task::wait "${task_id}" || any_failed=1
  done
  return "${any_failed}"
}

# ---------------------------------------------------------------------------
# ab::task::wait_any — wait for the first task to complete, return task_id
# ---------------------------------------------------------------------------
ab::task::wait_any() {
  while true; do
    local task_id
    for task_id in $(ab::compat::assoc_keys _AB_TASK_PIDS | tr ' ' '\n'); do
      local status pid
      status="$(ab::compat::assoc_get _AB_TASK_STATUS "${task_id}")"
      [[ "${status}" != "running" ]] && {
        printf '%s' "${task_id}"
        return 0
      }
      pid="$(ab::compat::assoc_get _AB_TASK_PIDS "${task_id}")"
      if [[ -n "${pid}" ]] && ! kill -0 "${pid}" 2>/dev/null; then
        ab::task::wait "${task_id}" 2>/dev/null || true
        printf '%s' "${task_id}"
        return 0
      fi
    done
    sleep 0.1 2>/dev/null || sleep 1
  done
}

# ---------------------------------------------------------------------------
# ab::task::run_parallel [--jobs N] CMD_LIST...
# Run multiple commands in parallel up to max_jobs concurrency.
# CMD_LIST: each element is a string "cmd arg1 arg2"
# ---------------------------------------------------------------------------
ab::task::run_parallel() {
  local max_jobs="${_AB_TASK_MAX_JOBS}"

  while [[ $# -gt 0 && "$1" == --* ]]; do
    case "$1" in
      --jobs)
        max_jobs="$2"
        shift 2
        ;;
      *) shift ;;
    esac
  done

  local -a task_ids=()
  local -a cmds=("$@")
  local running=0 failed=0 cmd

  for cmd in "${cmds[@]}"; do
    # Wait if at capacity
    while ((running >= max_jobs)); do
      local done_id
      done_id="$(ab::task::wait_any)"
      running=$((running - 1))
      local ec
      ec="$(ab::task::exit_code "${done_id}")"
      [[ "${ec}" -ne 0 ]] && failed=$((failed + 1)) || true
    done

    # shellcheck disable=SC2086
    # >/dev/null: run_async prints the minted task id — inside run_parallel
    # that would leak into the caller's stdout.
    ab::task::run_async ${cmd} >/dev/null
    task_ids+=("${_AB_TASK_LAST_ID}")
    running=$((running + 1))
  done

  # Wait for remaining
  local tid
  for tid in "${task_ids[@]}"; do
    local status
    status="$(ab::task::status "${tid}")"
    [[ "${status}" == "running" ]] || continue
    ab::task::wait "${tid}" || failed=$((failed + 1))
  done

  return "${failed}"
}

# ---------------------------------------------------------------------------
# ab::task::run_pool CONCURRENCY CMD [ARGS...] < INPUTS
# Read lines from stdin, run CMD with each line as last arg, N at a time.
# ---------------------------------------------------------------------------
ab::task::run_pool() {
  local concurrency="${1:-${_AB_TASK_MAX_JOBS}}"
  shift
  local cmd=("$@")
  local -a task_ids=()
  local running=0 failed=0

  local input
  while IFS= read -r input; do
    while ((running >= concurrency)); do
      local done_id
      done_id="$(ab::task::wait_any)"
      running=$((running - 1))
      local ec
      ec="$(ab::task::exit_code "${done_id}")"
      [[ "${ec}" -ne 0 ]] && failed=$((failed + 1)) || true
    done
    ab::task::run_async "${cmd[@]}" "${input}" >/dev/null
    task_ids+=("${_AB_TASK_LAST_ID}")
    running=$((running + 1))
  done

  local tid
  for tid in "${task_ids[@]}"; do
    local status
    status="$(ab::task::status "${tid}")"
    [[ "${status}" == "running" ]] || continue
    ab::task::wait "${tid}" || failed=$((failed + 1))
  done

  return "${failed}"
}

# ---------------------------------------------------------------------------
# ab::task::run_pipeline CMD1 [ARGS1] "| CMD2 [ARGS2]" ...
# Chain commands in a shell pipeline, run as a single async task.
# ---------------------------------------------------------------------------
ab::task::run_pipeline() {
  local pipeline="${*// | / | }"
  ab::task::run_async bash -c "${pipeline}"
  printf '%s' "${_AB_TASK_LAST_ID}"
}

# ---------------------------------------------------------------------------
# Cancel operations
# ---------------------------------------------------------------------------
ab::task::cancel() {
  local task_id="$1"
  local pid
  pid="$(ab::compat::assoc_get _AB_TASK_PIDS "${task_id}" 2>/dev/null)"
  if [[ -z "${pid}" ]]; then
    local pid_file="${_AB_TASK_TMPDIR}/${task_id}.pid"
    # || printf '': TOCTOU with concurrent task cleanup (see wait)
    [[ -f "${pid_file}" ]] && pid="$(cat "${pid_file}" 2>/dev/null || printf '')"
  fi
  [[ -z "${pid}" ]] && return 1
  kill -TERM "${pid}" 2>/dev/null || kill -KILL "${pid}" 2>/dev/null || true
  ab::compat::assoc_set _AB_TASK_STATUS "${task_id}" "cancelled"
  ab::compat::assoc_set _AB_TASK_EXIT_CODE "${task_id}" "130"
  printf 'cancelled' >"${_AB_TASK_TMPDIR}/${task_id}.status" 2>/dev/null || true
}

ab::task::cancel_all() {
  local task_id
  for task_id in $(ab::compat::assoc_keys _AB_TASK_PIDS | tr ' ' '\n'); do
    local status
    status="$(ab::compat::assoc_get _AB_TASK_STATUS "${task_id}")"
    [[ "${status}" == "running" ]] && ab::task::cancel "${task_id}" || true
  done
}

# ---------------------------------------------------------------------------
# Status queries
# File-based fallback handles the cross-subshell case (TID=$(run_async ...))
# ---------------------------------------------------------------------------
ab::task::status() {
  local task_id="$1"
  local st
  st="$(ab::compat::assoc_get _AB_TASK_STATUS "${task_id}" 2>/dev/null)"
  if [[ -z "${st}" ]]; then
    local status_file="${_AB_TASK_TMPDIR}/${task_id}.status"
    # || printf '': TOCTOU with concurrent task cleanup (see wait)
    [[ -f "${status_file}" ]] && st="$(cat "${status_file}" 2>/dev/null || printf '')"
  fi
  printf '%s' "${st:-}"
}

ab::task::exit_code() {
  local task_id="$1"
  local ec
  ec="$(ab::compat::assoc_get _AB_TASK_EXIT_CODE "${task_id}" 2>/dev/null)"
  if [[ -z "${ec}" ]]; then
    local rc_file="${_AB_TASK_TMPDIR}/${task_id}.rc"
    # || printf '': TOCTOU with concurrent task cleanup (see wait)
    [[ -f "${rc_file}" ]] && ec="$(cat "${rc_file}" 2>/dev/null || printf '')"
  fi
  printf '%s' "${ec:-}"
}

ab::task::is_running() {
  local task_id="$1"
  local st
  st="$(ab::task::status "${task_id}")"
  # If status file says running, also verify the process is still alive
  if [[ "${st}" == "running" ]]; then
    local pid
    pid="$(ab::compat::assoc_get _AB_TASK_PIDS "${task_id}" 2>/dev/null)"
    if [[ -z "${pid}" ]]; then
      local pid_file="${_AB_TASK_TMPDIR}/${task_id}.pid"
      # || printf '': TOCTOU with concurrent task cleanup (see wait)
      [[ -f "${pid_file}" ]] && pid="$(cat "${pid_file}" 2>/dev/null || printf '')"
    fi
    # Process still alive or we don't know PID yet — treat as running
    [[ -z "${pid}" ]] || kill -0 "${pid}" 2>/dev/null
    return $?
  fi
  return 1
}

ab::task::is_done() { [[ "$(ab::task::status "$1")" == "done" ]]; }
ab::task::is_failed() { [[ "$(ab::task::status "$1")" == "failed" ]]; }

ab::task::output() {
  local task_id="$1" stream="${2:-stdout}"
  local file
  if [[ "${stream}" == "stderr" || "${stream}" == "err" ]]; then
    file="$(_ab_task_err_file "${task_id}")"
  else
    file="$(_ab_task_output_file "${task_id}")"
  fi
  [[ -f "${file}" ]] && cat "${file}" 2>/dev/null || true
}

ab::task::result() { ab::task::output "$1" stdout; }

ab::task::list() {
  printf '\n\033[1;36m── Task Registry ──\033[0m\n'
  local task_id
  for task_id in $(ab::compat::assoc_keys _AB_TASK_LABELS | tr ' ' '\n' | sort); do
    local label status pid ec
    label="$(ab::compat::assoc_get _AB_TASK_LABELS "${task_id}")"
    status="$(ab::compat::assoc_get _AB_TASK_STATUS "${task_id}")"
    pid="$(ab::compat::assoc_get _AB_TASK_PIDS "${task_id}")"
    ec="$(ab::compat::assoc_get _AB_TASK_EXIT_CODE "${task_id}")"
    local status_color="\033[0;37m"
    case "${status}" in
      running) status_color="\033[0;33m" ;;
      done) status_color="\033[0;32m" ;;
      failed) status_color="\033[0;31m" ;;
      cancelled) status_color="\033[0;90m" ;;
    esac
    printf "  \033[0;36m%-12s\033[0m  ${status_color}%-10s\033[0m  pid=%-7s  ec=%-4s  %s\n" \
      "${task_id}" "${status}" "${pid:-?}" "${ec:-?}" "${label}"
  done
  printf '\n'
}

ab::task::cleanup() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_TASK_PIDS=()
    typeset -gA _AB_TASK_STATUS=()
    typeset -gA _AB_TASK_EXIT_CODE=()
    typeset -gA _AB_TASK_LABELS=()
    typeset -gA _AB_TASK_ON_DONE=()
    typeset -gA _AB_TASK_ON_FAIL=()
  else
    _AB_TASK_PIDS=()
    _AB_TASK_STATUS=()
    _AB_TASK_EXIT_CODE=()
    _AB_TASK_LABELS=()
    _AB_TASK_ON_DONE=()
    _AB_TASK_ON_FAIL=()
  fi
  rm -f "${_AB_TASK_TMPDIR}"/*.{out,err,rc} 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Higher-order task combinators
# ---------------------------------------------------------------------------

ab::task::map() {
  local fn="$1"
  shift
  local item result=""
  for item in "$@"; do
    ab::task::run_async "${fn}" "${item}"
    result+="${_AB_TASK_LAST_ID}"$'\n'
  done
  printf '%s' "${result}"
}

ab::task::filter() {
  local predicate="$1"
  shift
  local item
  for item in "$@"; do
    "${predicate}" "${item}" 2>/dev/null && printf '%s\n' "${item}"
  done
}

ab::task::reduce() {
  local fn="$1" acc="$2"
  shift 2
  local item
  for item in "$@"; do
    # The callback may legitimately fail: its rc must propagate as reduce's
    # rc WITHOUT aborting the caller's script under set -e, and the last
    # accumulated value is still printed (same pattern as cache::memoize).
    local _rc=0
    acc="$("${fn}" "${acc}" "${item}")" || _rc=$?
    if (( _rc != 0 )); then
      printf '%s' "${acc}"
      return "${_rc}"
    fi
  done
  printf '%s' "${acc}"
}

ab::task::throttle() {
  local rate_per_sec="$1" fn="$2"
  shift 2
  local delay
  # awk divides by rate: a zero/empty/non-numeric rate would abort the
  # caller's script under set -e. Degrade to delay=0 (no throttling) with a
  # loud warning instead — throttling an invalid rate is a caller bug that
  # must not kill the pipeline mid-flight. The charset guard ALSO blocks
  # awk-program injection before the value is interpolated into the BEGIN
  # block; the >0 check runs inside awk so fractional rates (0.5/s) work.
  if [[ "${rate_per_sec}" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    delay="$(awk "BEGIN { if (${rate_per_sec} > 0) printf \"%.4f\", 1.0/${rate_per_sec}; else exit 1 }" 2>/dev/null)" || delay="0"
    if [[ "${delay}" == "0" ]]; then
      printf '[task] WARN: throttle rate must be positive, got: %s — no throttling\n' "${rate_per_sec}" >&2
    fi
  else
    printf '[task] WARN: throttle rate must be a positive number, got: %s — no throttling\n' "${rate_per_sec}" >&2
    delay="0"
  fi
  local item
  for item in "$@"; do
    "${fn}" "${item}"
    sleep "${delay}" 2>/dev/null || true
  done
}

ab::task::on_complete() {
  local task_id="$1" callback="$2"
  ab::compat::assoc_set _AB_TASK_ON_DONE "${task_id}" "${callback}"
}

ab::task::on_fail() {
  local task_id="$1" callback="$2"
  ab::compat::assoc_set _AB_TASK_ON_FAIL "${task_id}" "${callback}"
}
