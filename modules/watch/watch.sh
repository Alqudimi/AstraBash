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
# Internal: generate a unique watch id and store in _AB_WATCH_LAST_ID
# ---------------------------------------------------------------------------
_ab_watch_new_id() {
  _AB_WATCH_ID_SEQ=$((_AB_WATCH_ID_SEQ + 1))
  _AB_WATCH_LAST_ID="watch_${_AB_WATCH_ID_SEQ}"
  printf '%s' "${_AB_WATCH_LAST_ID}"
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
# ab::watch::file PATH CALLBACK [INTERVAL_SECS]
# Watch a single file for modifications. Returns watch id via stdout.
# ---------------------------------------------------------------------------
ab::watch::file() {
  local path="$1" cb="$2" interval="${3:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"

  if _ab_watch_has_inotify; then
    (
      inotifywait -m -e modify,create,delete,move "${path}" 2>/dev/null |
        while IFS=' ' read -r _dir _event _file; do
          "${cb}" "${path}" "${_event}" || true
        done
    ) &
  else
    (
      set +e
      _w_last="$(_ab_watch_mtime "${path}")"
      while true; do
        sleep "${interval}" 2>/dev/null || sleep 1
        _w_cur="$(_ab_watch_mtime "${path}")"
        if [[ "${_w_cur}" != "${_w_last}" ]]; then
          "${cb}" "${path}" "MODIFY" 2>/dev/null || true
          _w_last="${_w_cur}"
        fi
      done
    ) &
  fi

  _ab_watch_register "${wid}" "$!" "${cb}"
  printf '%s' "${wid}"
}

# ---------------------------------------------------------------------------
# ab::watch::dir PATH CALLBACK [EVENTS] [INTERVAL_SECS]
# Watch a directory for changes. Returns watch id via stdout.
# ---------------------------------------------------------------------------
ab::watch::dir() {
  local path="$1" cb="$2" events="${3:-modify,create,delete,move}" interval="${4:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"

  if _ab_watch_has_inotify; then
    (
      inotifywait -m -r -e "${events}" "${path}" 2>/dev/null |
        while IFS=' ' read -r _wdir _wevent _wfile; do
          "${cb}" "${_wdir}${_wfile}" "${_wevent}" || true
        done
    ) &
  else
    (
      set +e
      _w_last="$(find "${path}" -type f 2>/dev/null | sort | md5sum 2>/dev/null | cut -d' ' -f1 || printf '0')"
      while true; do
        sleep "${interval}" 2>/dev/null || sleep 1
        _w_cur="$(find "${path}" -type f 2>/dev/null | sort | md5sum 2>/dev/null | cut -d' ' -f1 || printf '0')"
        if [[ "${_w_cur}" != "${_w_last}" ]]; then
          "${cb}" "${path}" "MODIFY" 2>/dev/null || true
          _w_last="${_w_cur}"
        fi
      done
    ) &
  fi

  _ab_watch_register "${wid}" "$!" "${cb}"
  printf '%s' "${wid}"
}

# ---------------------------------------------------------------------------
# ab::watch::poll PATH CALLBACK [INTERVAL_SECS]
# Poll-only watcher (no inotify). Returns watch id.
# ---------------------------------------------------------------------------
ab::watch::poll() {
  local path="$1" cb="$2" interval="${3:-${_AB_WATCH_DEFAULT_INTERVAL}}"
  _ab_watch_new_id
  local wid="${_AB_WATCH_LAST_ID}"

  (
    set +e
    _w_last="$(_ab_watch_mtime "${path}")"
    while true; do
      sleep "${interval}" 2>/dev/null || sleep 1
      _w_cur="$(_ab_watch_mtime "${path}")"
      if [[ "${_w_cur}" != "${_w_last}" ]]; then
        "${cb}" "${path}" "MODIFY" 2>/dev/null || true
        _w_last="${_w_cur}"
      fi
    done
  ) &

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
# ab::watch::debounce WATCH_ID MS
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
