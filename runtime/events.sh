#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Event-Driven Hook System
# =============================================================================
# A lightweight pub/sub event bus that allows runtime components and plugins
# to communicate without direct coupling. Handlers are plain shell functions.
#
# Built-in events:
#   BOOT_START        — kernel is initializing
#   BOOT_COMPLETE     — kernel fully initialized
#   MODULE_LOADED     — a module was lazily loaded (module_id)
#   MODULE_UNLOADED   — a module was unloaded
#   FUNCTION_CALLED   — a tracked function was invoked (func_name)
#   CACHE_HIT         — cache hit (key)
#   CACHE_MISS        — cache miss (key)
#   PLUGIN_LOADED     — a plugin was loaded (plugin_id)
#   ERROR_THROWN      — an error was thrown (code, message)
#   CAPABILITY_SET    — capability resolved (cap_name, backend)
# =============================================================================

[[ -n "${_AB_EVENTS_LOADED:-}" ]] && return 0
readonly _AB_EVENTS_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"

# ---------------------------------------------------------------------------
# Event bus storage
# _AB_EVT_HANDLERS[event_name] = newline-separated list of handler function names
# _AB_EVT_ONCE[event_name:handler] = 1 if handler should fire only once
# _AB_EVT_HISTORY[N] = "event_name|args" (ring buffer)
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_EVT_HANDLERS
ab::compat::declare_assoc _AB_EVT_ONCE

_AB_EVT_HISTORY_SIZE="${AB_EVT_HISTORY_SIZE:-100}"
_AB_EVT_HISTORY_IDX=0
ab::compat::declare_array _AB_EVT_HISTORY
_AB_EVT_ENABLED="${AB_EVT_ENABLED:-1}"

# ---------------------------------------------------------------------------
# Subscribe a handler to an event
# Usage: ab::events::on EVENT_NAME HANDLER_FUNC [--once]
# ---------------------------------------------------------------------------
ab::events::on() {
  local event="$1" handler="$2" once="${3:-}"
  [[ -z "${event}" ]] && return 1
  [[ -z "${handler}" ]] && return 1

  local existing
  existing="$(ab::compat::assoc_get _AB_EVT_HANDLERS "${event}")"
  if [[ -z "${existing}" ]]; then
    ab::compat::assoc_set _AB_EVT_HANDLERS "${event}" "${handler}"
  else
    # Avoid duplicate subscriptions — pure shell, no subshell/grep fork
    case $'\n'"${existing}"$'\n' in
      *$'\n'"${handler}"$'\n'*) return 0 ;;
    esac
    ab::compat::assoc_set _AB_EVT_HANDLERS "${event}" "${existing}"$'\n'"${handler}"
  fi

  if [[ "${once}" == "--once" ]]; then
    ab::compat::assoc_set _AB_EVT_ONCE "${event}:${handler}" "1"
  fi
}

# Subscribe a one-shot handler (auto-removed after first fire)
ab::events::once() {
  ab::events::on "$1" "$2" "--once"
}

# ---------------------------------------------------------------------------
# Unsubscribe a handler
# ---------------------------------------------------------------------------
ab::events::off() {
  local event="$1" handler="$2"
  local existing new_list=""
  existing="$(ab::compat::assoc_get _AB_EVT_HANDLERS "${event}")"
  [[ -z "${existing}" ]] && return 0

  local line
  while IFS= read -r line; do
    [[ "${line}" == "${handler}" ]] && continue
    [[ -z "${new_list}" ]] && new_list="${line}" || new_list="${new_list}"$'\n'"${line}"
  done <<<"${existing}"

  if [[ -z "${new_list}" ]]; then
    ab::compat::assoc_unset _AB_EVT_HANDLERS "${event}"
  else
    ab::compat::assoc_set _AB_EVT_HANDLERS "${event}" "${new_list}"
  fi
  ab::compat::assoc_unset _AB_EVT_ONCE "${event}:${handler}"
}

# ---------------------------------------------------------------------------
# Emit an event — invoke all subscribed handlers
# Usage: ab::events::emit EVENT_NAME [ARG...]
# ---------------------------------------------------------------------------
ab::events::emit() {
  [[ "${_AB_EVT_ENABLED}" != "1" ]] && return 0
  local event="$1"
  shift
  local handlers
  handlers="$(ab::compat::assoc_get _AB_EVT_HANDLERS "${event}")"

  # Record to history ring buffer
  local record="${event}"
  [[ $# -gt 0 ]] && record="${event}|$*"
  _AB_EVT_HISTORY[$((_AB_EVT_HISTORY_IDX % _AB_EVT_HISTORY_SIZE))]="${record}"
  ((_AB_EVT_HISTORY_IDX++)) || true

  [[ -z "${handlers}" ]] && return 0

  local handler
  while IFS= read -r handler; do
    [[ -z "${handler}" ]] && continue
    if ab::compat::function_exists "${handler}"; then
      "${handler}" "${event}" "$@" || true
      # Remove one-shot handlers
      if ab::compat::assoc_has _AB_EVT_ONCE "${event}:${handler}"; then
        ab::events::off "${event}" "${handler}"
      fi
    fi
  done <<<"${handlers}"
}

# ---------------------------------------------------------------------------
# Emit asynchronously (fire and forget in background subshell)
# ---------------------------------------------------------------------------
ab::events::emit_async() {
  local event="$1"
  shift
  (ab::events::emit "${event}" "$@") &
}

# ---------------------------------------------------------------------------
# Wait for an event with timeout
# Polls every 50ms; returns 0 if event fires, 1 if timeout
# ---------------------------------------------------------------------------
ab::events::wait_for() {
  local event="$1" timeout_s="${2:-5}"
  local _fired=0
  local _sentinel_fn="_ab_evt_wait_${RANDOM}"

  eval "${_sentinel_fn}() { _fired=1; ab::events::off '${event}' '${_sentinel_fn}'; }"
  ab::events::on "${event}" "${_sentinel_fn}"

  local elapsed=0
  while ((_fired == 0 && elapsed < timeout_s * 10)); do
    sleep 0.1 2>/dev/null || sleep 1
    elapsed=$((elapsed + 1))
  done

  ab::events::off "${event}" "${_sentinel_fn}"
  unset -f "${_sentinel_fn}" 2>/dev/null
  [[ "${_fired}" == "1" ]]
}

# ---------------------------------------------------------------------------
# Middleware: wrap event emission (e.g., for logging)
# ---------------------------------------------------------------------------
_AB_EVT_MIDDLEWARE=""

ab::events::use_middleware() {
  local fn="$1"
  _AB_EVT_MIDDLEWARE="${fn}"
}

# ---------------------------------------------------------------------------
# Query / diagnostics
# ---------------------------------------------------------------------------

ab::events::list_events() {
  ab::compat::assoc_keys _AB_EVT_HANDLERS | tr ' ' '\n' | sort
}

ab::events::list_handlers() {
  local event="$1"
  ab::compat::assoc_get _AB_EVT_HANDLERS "${event}"
}

ab::events::handler_count() {
  local event="$1"
  local handlers
  handlers="$(ab::compat::assoc_get _AB_EVT_HANDLERS "${event}")"
  [[ -z "${handlers}" ]] && {
    printf '0'
    return
  }
  printf '%s\n' "${handlers}" | wc -l | tr -d ' '
}

ab::events::history() {
  local count="${1:-20}"
  local i total
  total="${_AB_EVT_HISTORY_IDX}"
  local start=$((total > count ? total - count : 0))
  for ((i = start; i < total; i++)); do
    local idx=$((i % _AB_EVT_HISTORY_SIZE))
    local entry="${_AB_EVT_HISTORY[$idx]:-}"
    [[ -n "${entry}" ]] && printf '[%d] %s\n' "${i}" "${entry}"
  done
  # Explicit rc=0: gaps in the history ring (last slot empty) made the loop
  # return 1 — killing bare callers under set -e (scan_trailing_and 2026-12-15).
  return 0
}

ab::events::enable() { _AB_EVT_ENABLED=1; }
ab::events::disable() { _AB_EVT_ENABLED=0; }

ab::events::dump() {
  printf '\n\033[1;36m── Event Bus State ──\033[0m\n'
  printf '  Enabled: %s\n' "${_AB_EVT_ENABLED}"
  printf '  Total emitted: %d\n\n' "${_AB_EVT_HISTORY_IDX}"
  local event
  for event in $(ab::events::list_events); do
    local count
    count="$(ab::events::handler_count "${event}")"
    printf '  \033[1;33m%-30s\033[0m  %s handler(s)\n' "${event}" "${count}"
    local h
    while IFS= read -r h; do
      [[ -z "${h}" ]] && continue
      local once_flag=""
      ab::compat::assoc_has _AB_EVT_ONCE "${event}:${h}" && once_flag=" [once]"
      printf '      └─ %s%s\n' "${h}" "${once_flag}"
    done <<<"$(ab::events::list_handlers "${event}")"
  done
  printf '\n'
}
