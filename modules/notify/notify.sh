#!/usr/bin/env bash
# =============================================================================
# AstraBash Module — notify v1.0.0
# Cross-platform desktop notifications
# Backends: notify-send (Linux), osascript (macOS), terminal-notifier, kdialog
# =============================================================================

[[ -n "${_AB_MOD_NOTIFY_LOADED:-}" ]] && return 0
readonly _AB_MOD_NOTIFY_LOADED=1

_AB_NOTIFY_BACKEND=""

ab::notify::_init() {
  [[ -n "${_AB_NOTIFY_BACKEND}" ]] && return 0
  if command -v notify-send &>/dev/null; then
    _AB_NOTIFY_BACKEND="notify-send"
  elif command -v osascript &>/dev/null; then
    _AB_NOTIFY_BACKEND="osascript"
  elif command -v terminal-notifier &>/dev/null; then
    _AB_NOTIFY_BACKEND="terminal-notifier"
  elif command -v kdialog &>/dev/null; then
    _AB_NOTIFY_BACKEND="kdialog"
  else
    _AB_NOTIFY_BACKEND="none"
  fi
}

# ab::notify::available — returns 0 if notifications are supported
ab::notify::available() {
  ab::notify::_init
  [[ "${_AB_NOTIFY_BACKEND}" != "none" ]]
}

# ab::notify::backend — print active backend name
ab::notify::backend() {
  ab::notify::_init
  printf '%s' "${_AB_NOTIFY_BACKEND}"
}

# ---------------------------------------------------------------------------
# ab::notify::send TITLE MESSAGE [ICON]
# Send a desktop notification. Falls back to stderr print if unavailable.
# ICON: optional icon name (e.g., dialog-information, dialog-warning)
# ---------------------------------------------------------------------------
ab::notify::send() {
  ab::notify::_init
  local title="${1:-Notification}" message="${2:-}" icon="${3:-}"

  case "${_AB_NOTIFY_BACKEND}" in
    notify-send)
      local -a args=()
      [[ -n "${icon}" ]] && args+=("-i" "${icon}")
      args+=("${title}" "${message}")
      notify-send "${args[@]}" 2>/dev/null
      ;;
    osascript)
      local escaped_msg="${message//\"/\\\"}"
      local escaped_title="${title//\"/\\\"}"
      osascript -e "display notification \"${escaped_msg}\" with title \"${escaped_title}\"" 2>/dev/null
      ;;
    terminal-notifier)
      terminal-notifier -title "${title}" -message "${message}" 2>/dev/null
      ;;
    kdialog)
      kdialog --passivepopup "${message}" 5 --title "${title}" 2>/dev/null &
      ;;
    none)
      printf '[notify] %s — %s\n' "${title}" "${message}" >&2
      ;;
  esac
}

# ab::notify::info TITLE MESSAGE
ab::notify::info() {
  ab::notify::send "${1:-Info}" "${2:-}" "dialog-information"
}

# ab::notify::warn TITLE MESSAGE
ab::notify::warn() {
  ab::notify::send "${1:-Warning}" "${2:-}" "dialog-warning"
}

# ab::notify::error TITLE MESSAGE
ab::notify::error() {
  ab::notify::send "${1:-Error}" "${2:-}" "dialog-error"
}

# ab::notify::success TITLE MESSAGE
ab::notify::success() {
  ab::notify::send "${1:-Success}" "${2:-}" "dialog-ok"
}
