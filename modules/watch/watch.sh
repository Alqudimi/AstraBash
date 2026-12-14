#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: watch — File and directory change monitoring
# =============================================================================
[[ -n "${_AB_MOD_WATCH_LOADED:-}" ]] && return 0
_AB_MOD_WATCH_LOADED=1

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------
declare -gA _AB_WATCH_PIDS=()
declare -gA _AB_WATCH_CALLBACKS=()
declare -gA _AB_WATCH_DEBOUNCE=()
declare -g _AB_WATCH_ID_SEQ="${_AB_WATCH_ID_SEQ:-0}"
declare -g _AB_WATCH_LAST_ID=""

readonly _AB_WATCH_DEFAULT_INTERVAL=1

# ---------------------------------------------------------------------------
# Internal: check for inotifywait
# ---------------------------------------------------------------------------
_ab_watch_has_inotify() {
  command -v inotifywait >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# Internal: current time in milliseconds (falls back to seconds*1000)
# ---------------------------------------------------------------------------
_ab_watch_now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || printf '')"
  if [[ "${t}" =~ ^[0-9]{13,}$ ]]; then
    printf '%s' "${t}"
  else
    printf '%d000' "$(date +%s 2>/dev/null || printf '0')"
  fi
}

# ---------------------------------------------------------------------------
# Internal: get current mtime for a path (portable stat)
# ---------------------------------------------------------------------------
_ab_watch_mtime() {
  local path="$1"
  if stat --version >/dev/null 2>&1; then
    stat -c '%y' "${path}" 2>/dev/null || printf '0'
  else
    stat -f '%m%z' "${path}" 2>/dev/null || printf '0'
  fi
}

# ---------------------------------------------------------------------------
# Internal: sorted "path mtime size" listing of every regular file under a
# directory. Capturing mtime+size (not just names) makes content modifications
# visible to the polling watcher, and capturing the full listing per poll lets
# the delta distinguish CREATE / MODIFY / DELETE.
# (GNU stat uses '%n %Y %s'; BSD stat uses '%N %m %z' — same dual convention
# as the stat handling in the file module.)
# ---------------------------------------------------------------------------
_ab_watch_dir_listing() {
  local path="$1"
  if stat --version >/dev/null 2>&1; then
    find "${path}" -type f -exec stat -c '%n %Y %s' {} + 2>/dev/null | sort
  else
    find "${path}" -type f -exec stat -f '%N %m %z' {} + 2>/dev/null | sort
  fi
}

# ---------------------------------------------------------------------------
# Internal: emit "EVENT path" lines by diffing two listings.
# CREATE = path present in NEW only; DELETE = in OLD only;
# MODIFY = path present in both but with a different mtime/size line.
# The diff runs on PATHS (field 1), not whole lines: a modified file's line
# changes, so a line-based comm would report it as a bogus CREATE+DELETE pair.
# ---------------------------------------------------------------------------
_ab_watch_dir_delta() {
  local old="$1" new="$2"
  local old_paths new_paths
  old_paths="$(printf '%s\n' "${old}" | awk 'NF { print $1 }' | sort)"
  new_paths="$(printf '%s\n' "${new}" | awk 'NF { print $1 }' | sort)"
  # Added / removed paths
  comm -13 <(printf '%s\n' "${old_paths}") <(printf '%s\n' "${new_paths}") |
    while IFS= read -r p; do [[ -n "${p}" ]] && printf 'CREATE %s\n' "${p}"; done
  comm -23 <(printf '%s\n' "${old_paths}") <(printf '%s\n' "${new_paths}") |
    while IFS= read -r p; do [[ -n "${p}" ]] && printf 'DELETE %s\n' "${p}"; done
  # Modified: path present in both listings, mtime/size line differs
  comm -12 <(printf '%s\n' "${old_paths}") <(printf '%s\n' "${new_paths}") |
    while IFS= read -r p; do
      [[ -z "${p}" ]] && continue
      local o n
      o="$(printf '%s\n' "${old}" | awk -v p="${p}" '$1 == p { print; exit }')"
      n="$(printf '%s\n' "${new}" | awk -v p="${p}" '$1 == p { print; exit }')"
      [[ -n "${o}" && -n "${n}" && "${o}" != "${n}" ]] && printf 'MODIFY %s\n' "${p}"
    done
  # Explicit rc=0: the last compared path is usually unmodified, and the
  # trailing [[ ]] && printf made the whole pipeline return 1 — killing bare
  # callers under set -e (scan_trailing_and 2026-12-15).
  return 0
}

# ---------------------------------------------------------------------------
# Internal: generate a unique watch id and store in _AB_WATCH_LAST_ID.
# Deliberately prints NOTHING — the public functions print the id exactly
# once so that wid="$(ab::watch::file ...)" yields the bare id. (Before 2.3.7
# this helper also printed, so every capture got "watch_1watch_1".)
# ---------------------------------------------------------------------------
_ab_watch_new_id() {
  _AB_WATCH_ID_SEQ=$((_AB_WATCH_ID_SEQ + 1))
  _AB_WATCH_LAST_ID="watch_${_AB_WATCH_ID_SEQ}"
}

# ---------------------------------------------------------------------------
# Internal: register a watch background PID
# ---------------------------------------------------------------------------
_ab_watch_register() {
  local wid="$1" pid="$2" cb="$3"
  _AB_WATCH_PIDS["${wid}"]="${pid}"
  _AB_WATCH_CALLBACKS["${wid}"]="${cb}"
  disown "${pid}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Internal: read the debounce window (milliseconds) registered for a watch id.
# Returns 0 (no debounce) when unset or malformed.
# ---------------------------------------------------------------------------
_ab_watch_debounce_ms() {
  local wid="$1"
  local db="${_AB_WATCH_DEBOUNCE[${wid}]:-0}"
  [[ "${db}" =~ ^[0-9]+$ ]] || db=0
  printf '%s' "${db}"
}

# ---------------------------------------------------------------------------
# Internal: is PID still alive? kill -0 alone is NOT enough: a terminated
# process stays visible as a ZOMBIE until its parent reaps it, and kill -0
# succeeds on zombies — a watcher would keep polling against a dead owner for
# as long as the corpse lingers. A zombie counts as DEAD here.
# ---------------------------------------------------------------------------
_ab_watch_owner_alive() {
  local pid="$1"
  kill -0 "${pid}" 2>/dev/null || return 1
  local st=""
  if [[ -r "/proc/${pid}/stat" ]]; then
    st="$(sed 's/^.*) //' "/proc/${pid}/stat" 2>/dev/null | awk '{ print $1 }')"
  else
    st="$(ps -o state= -p "${pid}" 2>/dev/null | awk '{ print $1 }')"
  fi
  [[ "${st}" == "Z" || "${st}" == "z" ]] && return 1
  return 0
}

# ---------------------------------------------------------------------------
# Internal: resolve the OWNER a watcher anchors to.
# Contract (since 2.3.7): a watcher dies with the SCRIPT that created it.
#   - Direct call: BASHPID == $$ → anchor to $$ (this script's main shell).
#   - Created inside a command substitution "$(...)": BASHPID != $$ → the
#     substitution subshell exits immediately after printing the id, so
#     anchor to its parent ($PPID), which IS the creating script. The printed
#     id stays valid as a fire-and-forget handle; the watcher lives until the
#     script exits.
# NOTE: $$ is invariant across subshells (it always names the main shell that
# started the process tree), while BASHPID names the current process — the
# pair distinguishes the two creation contexts reliably.
# ---------------------------------------------------------------------------
_ab_watch_owner_pid() {
  if [[ "${BASHPID:-${$}}" == "${$}" ]]; then
    printf '%s' "${$}"
  else
    printf '%s' "${PPID}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: spawn a watchdog that kills WATCHER_PID as soon as OWNER_PID dies.
# Purpose: a watcher created inside a command substitution "$(...)" loses its
# registry entry when the substitution subshell exits — without the watchdog
# it becomes an orphan that polls forever AND holds the caller's stdout pipe
# open (scripts hang until the pipe reader gives up). The watchdog makes every
# watcher self-terminating. This is the documented contract since 2.3.7.
# ---------------------------------------------------------------------------
_ab_watch_spawn_watchdog() {
  local owner="$1" watcher="$2" interval="${3:-1}"
  (
    set +e
    while _ab_watch_owner_alive "${owner}"; do
      sleep "${interval}" 2>/dev/null || sleep 1
    done
    kill "${watcher}" 2>/dev/null || true
  ) >/dev/null 2>&1 &
  disown "$!" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# ab::watch::file PATH CALLBACK [INTERVAL_SECS]
# Watch a single file for modifications. Callback receives (path, EVENT).
# Watcher background loops are started with stdout to /dev/null (stderr
# preserved): a watcher must never hold the caller's stdout pipe open, or
# "wid=$(ab::watch::file ...)" would deadlock until the script exits.
# Callbacks must log via files or stderr (ab::log::warn / ab::log::error);
# stdout inside a callback is discarded BY DESIGN.
# ---------------------------------------------------------------------------
ab::watch::file() {
  local path="$1" cb="$2" interval="${3:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"
  local owner
  owner="$(_ab_watch_owner_pid)"

  if _ab_watch_has_inotify; then
    (
      inotifywait -m -e modify,create,delete,move "${path}" 2>/dev/null |
        while IFS=' ' read -r _dir _event _file; do
          "${cb}" "${path}" "${_event}" || true
        done
    ) >/dev/null &
    _ab_watch_spawn_watchdog "${owner}" "$!" "${interval}"
  else
    (
      set +e
      _w_owner="${owner}"
      _w_debounce="$(_ab_watch_debounce_ms "${wid}")"
      _w_last_fire=0
      _w_last="$(_ab_watch_mtime "${path}")"
      while true; do
        _ab_watch_owner_alive "${_w_owner}" || exit 0
        sleep "${interval}" 2>/dev/null || sleep 1
        _w_cur="$(_ab_watch_mtime "${path}")"
        if [[ "${_w_cur}" != "${_w_last}" ]]; then
          _w_now="$(_ab_watch_now_ms)"
          if (( _w_last_fire == 0 || _w_now - _w_last_fire >= _w_debounce )); then
            "${cb}" "${path}" "MODIFY" 2>/dev/null || true
            _w_last_fire="${_w_now}"
          fi
          _w_last="${_w_cur}"
        fi
      done
    ) >/dev/null &
  fi

  _ab_watch_register "${wid}" "$!" "${cb}"
  printf '%s' "${wid}"
}

# ---------------------------------------------------------------------------
# ab::watch::dir PATH CALLBACK [EVENTS] [INTERVAL_SECS]
# Watch a directory for changes. Callback receives (affected_path, EVENT).
# With inotifywait: EVENTS is the comma-separated -e list; callback args come
# from inotify (dir+file concatenated, inotify event name).
# Polling fallback: events are derived from a path+mtime+size listing delta —
# CREATE / MODIFY / DELETE with the affected file path. EVENTS is ignored
# (all three event kinds are reported); filter in the callback on "$2".
# The initial listing is captured synchronously in THIS shell before the
# watcher forks — a file created right after subscription is never silently
# swallowed by a snapshot race.
# ---------------------------------------------------------------------------
ab::watch::dir() {
  local path="$1" cb="$2" events="${3:-modify,create,delete,move}" interval="${4:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"
  local owner
  owner="$(_ab_watch_owner_pid)"

  if _ab_watch_has_inotify; then
    (
      inotifywait -m -r -e "${events}" "${path}" 2>/dev/null |
        while IFS=' ' read -r _wdir _wevent _wfile; do
          "${cb}" "${_wdir}${_wfile}" "${_wevent}" || true
        done
    ) >/dev/null &
    _ab_watch_spawn_watchdog "${owner}" "$!" "${interval}"
  else
    # Snapshot in the caller's shell (synchronous), inherited by the watcher.
    local _w_prev
    _w_prev="$(_ab_watch_dir_listing "${path}")"
    (
      set +e
      _w_owner="${owner}"
      _w_path="${path}"
      _w_debounce="$(_ab_watch_debounce_ms "${wid}")"
      _w_last_fire=0
      while true; do
        _ab_watch_owner_alive "${_w_owner}" || exit 0
        sleep "${interval}" 2>/dev/null || sleep 1
        _w_cur="$(_ab_watch_dir_listing "${_w_path}")"
        if [[ "${_w_cur}" != "${_w_prev}" ]]; then
          _w_now="$(_ab_watch_now_ms)"
          if (( _w_last_fire == 0 || _w_now - _w_last_fire >= _w_debounce )); then
            _ab_watch_dir_delta "${_w_prev}" "${_w_cur}" |
              while IFS= read -r ev; do
                [[ -z "${ev}" ]] && continue
                "${cb}" "${ev#* }" "${ev%% *}" 2>/dev/null || true
              done
            _w_last_fire="${_w_now}"
          fi
          _w_prev="${_w_cur}"
        fi
      done
    ) >/dev/null &
  fi

  _ab_watch_register "${wid}" "$!" "${cb}"
  printf '%s' "${wid}"
}

# ---------------------------------------------------------------------------
# ab::watch::poll PATH CALLBACK [INTERVAL_SECS]
# Poll-only watcher (no inotify). Callback receives (path, "MODIFY").
# ---------------------------------------------------------------------------
ab::watch::poll() {
  local path="$1" cb="$2" interval="${3:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"
  local owner
  owner="$(_ab_watch_owner_pid)"

  (
    set +e
    _w_owner="${owner}"
    _w_debounce="$(_ab_watch_debounce_ms "${wid}")"
    _w_last_fire=0
    _w_last="$(_ab_watch_mtime "${path}")"
    while true; do
      _ab_watch_owner_alive "${_w_owner}" || exit 0
      sleep "${interval}" 2>/dev/null || sleep 1
      _w_cur="$(_ab_watch_mtime "${path}")"
      if [[ "${_w_cur}" != "${_w_last}" ]]; then
        _w_now="$(_ab_watch_now_ms)"
        if (( _w_last_fire == 0 || _w_now - _w_last_fire >= _w_debounce )); then
          "${cb}" "${path}" "MODIFY" 2>/dev/null || true
          _w_last_fire="${_w_now}"
        fi
        _w_last="${_w_cur}"
      fi
    done
  ) >/dev/null &

  _ab_watch_register "${wid}" "$!" "${cb}"
  printf '%s' "${wid}"
}

# ---------------------------------------------------------------------------
# ab::watch::on_change PATH CALLBACK [INTERVAL]
# ---------------------------------------------------------------------------
ab::watch::on_change() {
  ab::watch::file "$1" "$2" "${3:-${_AB_WATCH_DEFAULT_INTERVAL}}"
}

# ---------------------------------------------------------------------------
# ab::watch::on_create DIR CALLBACK
# Event-filtered watching requires inotifywait; on the polling fallback the
# watcher reports every event kind (CREATE/MODIFY/DELETE) and the callback
# should filter on its second argument.
# ---------------------------------------------------------------------------
ab::watch::on_create() {
  ab::watch::dir "$1" "$2" "create"
}

# ---------------------------------------------------------------------------
# ab::watch::on_delete PATH CALLBACK
# ---------------------------------------------------------------------------
ab::watch::on_delete() {
  ab::watch::dir "$1" "$2" "delete"
}

# ---------------------------------------------------------------------------
# ab::watch::on_modify PATH CALLBACK
# ---------------------------------------------------------------------------
ab::watch::on_modify() {
  ab::watch::file "$1" "$2"
}

# ---------------------------------------------------------------------------
# ab::watch::debounce WATCH_ID [MS]
# Minimum delay (milliseconds) between two callback firings of the same
# watcher. MUST be called BEFORE the watcher starts (the watcher reads the
# value when it boots). Default 500ms when called without MS; 0 disables.
# ---------------------------------------------------------------------------
ab::watch::debounce() {
  _AB_WATCH_DEBOUNCE["${1}"]="${2:-500}"
}

# ---------------------------------------------------------------------------
# ab::watch::stop WATCH_ID — stop a specific watcher
# ---------------------------------------------------------------------------
ab::watch::stop() {
  local wid="$1"
  local pid="${_AB_WATCH_PIDS["${wid}"]:-}"
  if [[ -n "${pid}" ]]; then
    kill "${pid}" 2>/dev/null || true
    unset "_AB_WATCH_PIDS[${wid}]"
  fi
  unset "_AB_WATCH_CALLBACKS[${wid}]" "_AB_WATCH_DEBOUNCE[${wid}]"
}

# ---------------------------------------------------------------------------
# ab::watch::stop_all — stop all active watchers
# ---------------------------------------------------------------------------
ab::watch::stop_all() {
  local wid
  for wid in "${!_AB_WATCH_PIDS[@]}"; do
    ab::watch::stop "${wid}"
  done
}

# ---------------------------------------------------------------------------
# ab::watch::list — print all active watchers
# ---------------------------------------------------------------------------
ab::watch::list() {
  printf '\033[1m%-15s  %-8s  %s\033[0m\n' "WATCH_ID" "PID" "CALLBACK"
  printf '%s\n' "-----------------------------------------------"
  local wid
  for wid in "${!_AB_WATCH_PIDS[@]}"; do
    printf '%-15s  %-8s  %s\n' \
      "${wid}" \
      "${_AB_WATCH_PIDS["${wid}"]:-?}" \
      "${_AB_WATCH_CALLBACKS["${wid}"]:-?}"
  done
}

# ---------------------------------------------------------------------------
# Note: intentionally no EXIT trap here — traps set in module-level code
# interfere with test harnesses and command substitution subshells.
# Callers should invoke ab::watch::stop_all in their own EXIT trap.
# ---------------------------------------------------------------------------
