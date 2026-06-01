#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Signal Handling Subsystem
# =============================================================================
# Provides a composable signal handler registry. Instead of overwriting
# trap handlers, components ADD handlers to a named list. Handlers are
# invoked in registration order. Supports cleanup, graceful shutdown,
# and custom signal routing.
#
# Supported signals: EXIT INT TERM HUP USR1 USR2 PIPE ALRM CHLD WINCH
#
# Public API:
#   ab::signal::on      SIGNAL HANDLER_FN [PRIORITY]
#   ab::signal::off     SIGNAL HANDLER_FN
#   ab::signal::emit    SIGNAL
#   ab::signal::block   SIGNAL
#   ab::signal::unblock SIGNAL
#   ab::signal::reset   SIGNAL
#   ab::signal::status
#   ab::signal::trap_all        — install all traps
#   ab::signal::cleanup_on_exit — register EXIT cleanup
# =============================================================================

[[ -n "${_AB_SIGNAL_LOADED:-}" ]] && return 0
readonly _AB_SIGNAL_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"

# ---------------------------------------------------------------------------
# Signal handler registry: _AB_SIG_HANDLERS[SIGNAL] = "fn1 fn2 fn3"
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_SIG_HANDLERS
ab::compat::declare_assoc _AB_SIG_BLOCKED
ab::compat::declare_assoc _AB_SIG_INSTALLED

# ---------------------------------------------------------------------------
# Valid signal names
# ---------------------------------------------------------------------------
_AB_SIGNAL_VALID="EXIT INT TERM HUP USR1 USR2 PIPE ALRM CHLD WINCH"

_ab_signal_is_valid() {
  local sig="${1^^}"
  local s
  for s in ${_AB_SIGNAL_VALID}; do
    [[ "${s}" == "${sig}" ]] && return 0
  done
  return 1
}

# ---------------------------------------------------------------------------
# ab::signal::on SIGNAL HANDLER_FN [PRIORITY]
# Register a handler for a signal. PRIORITY is unused currently (ordered by
# registration time, earliest first). Installs the trap on first registration.
# ---------------------------------------------------------------------------
ab::signal::on() {
  local sig="${1^^}" handler="$2"
  [[ -z "${sig}" || -z "${handler}" ]] && return 1

  if ! _ab_signal_is_valid "${sig}"; then
    printf '[signal] WARN: unknown signal: %s\n' "${sig}" >&2
    return 1
  fi

  local existing
  existing="$(ab::compat::assoc_get _AB_SIG_HANDLERS "${sig}")"
  if [[ -z "${existing}" ]]; then
    ab::compat::assoc_set _AB_SIG_HANDLERS "${sig}" "${handler}"
  else
    # Avoid duplicate registration
    local h
    for h in ${existing}; do
      [[ "${h}" == "${handler}" ]] && return 0
    done
    ab::compat::assoc_set _AB_SIG_HANDLERS "${sig}" "${existing} ${handler}"
  fi

  # Install trap if not already installed
  if ! ab::compat::assoc_has _AB_SIG_INSTALLED "${sig}"; then
    ab::signal::_install_trap "${sig}"
  fi
}

# ---------------------------------------------------------------------------
# ab::signal::off SIGNAL HANDLER_FN
# Unregister a handler from a signal.
# ---------------------------------------------------------------------------
ab::signal::off() {
  local sig="${1^^}" handler="$2"
  local existing new_list=""
  existing="$(ab::compat::assoc_get _AB_SIG_HANDLERS "${sig}")"
  [[ -z "${existing}" ]] && return 0

  local h
  for h in ${existing}; do
    [[ "${h}" != "${handler}" ]] && new_list="${new_list} ${h}"
  done
  new_list="${new_list# }"

  if [[ -z "${new_list}" ]]; then
    ab::compat::assoc_unset _AB_SIG_HANDLERS "${sig}"
    ab::compat::assoc_unset _AB_SIG_INSTALLED "${sig}"
    trap - "${sig}" 2>/dev/null || true
  else
    ab::compat::assoc_set _AB_SIG_HANDLERS "${sig}" "${new_list}"
  fi
}

# ---------------------------------------------------------------------------
# ab::signal::emit SIGNAL [ARGS...]
# Manually trigger all handlers for a signal (without sending actual signal).
# ---------------------------------------------------------------------------
ab::signal::emit() {
  local sig="${1^^}"
  shift
  _ab_signal_dispatch "${sig}" "$@"
}

# ---------------------------------------------------------------------------
# Internal dispatcher — called by installed traps
# ---------------------------------------------------------------------------
_ab_signal_dispatch() {
  local sig="$1"
  shift

  # Check if blocked
  if ab::compat::assoc_has _AB_SIG_BLOCKED "${sig}"; then
    return 0
  fi

  local handlers
  handlers="$(ab::compat::assoc_get _AB_SIG_HANDLERS "${sig}")"
  [[ -z "${handlers}" ]] && return 0

  local h
  for h in ${handlers}; do
    if ab::compat::function_exists "${h}"; then
      "${h}" "${sig}" "$@" 2>/dev/null || true
    fi
  done
}

# ---------------------------------------------------------------------------
# Install actual shell trap for a signal
# ---------------------------------------------------------------------------
ab::signal::_install_trap() {
  local sig="$1"
  ab::compat::assoc_set _AB_SIG_INSTALLED "${sig}" "1"

  case "${sig}" in
    EXIT)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch EXIT' EXIT
      ;;
    INT)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch INT' INT
      ;;
    TERM)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch TERM' TERM
      ;;
    HUP)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch HUP' HUP
      ;;
    USR1)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch USR1' USR1
      ;;
    USR2)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch USR2' USR2
      ;;
    PIPE)
      # shellcheck disable=SC2064
      trap '_ab_signal_dispatch PIPE' PIPE
      ;;
    WINCH)
      trap '_ab_signal_dispatch WINCH' WINCH 2>/dev/null || true
      ;;
    CHLD)
      trap '_ab_signal_dispatch CHLD' CHLD 2>/dev/null || true
      ;;
  esac
}

# ---------------------------------------------------------------------------
# ab::signal::block SIGNAL — suppress handler dispatch for a signal
# ab::signal::unblock SIGNAL — re-enable dispatch
# ---------------------------------------------------------------------------
ab::signal::block() {
  local sig="${1^^}"
  ab::compat::assoc_set _AB_SIG_BLOCKED "${sig}" "1"
}
ab::signal::unblock() {
  local sig="${1^^}"
  ab::compat::assoc_unset _AB_SIG_BLOCKED "${sig}"
}

# ---------------------------------------------------------------------------
# ab::signal::reset SIGNAL — remove all handlers and restore default trap
# ---------------------------------------------------------------------------
ab::signal::reset() {
  local sig="${1^^}"
  ab::compat::assoc_unset _AB_SIG_HANDLERS "${sig}"
  ab::compat::assoc_unset _AB_SIG_INSTALLED "${sig}"
  ab::compat::assoc_unset _AB_SIG_BLOCKED "${sig}"
  trap - "${sig}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# ab::signal::trap_all — install traps for all common signals
# ---------------------------------------------------------------------------
ab::signal::trap_all() {
  local sig
  for sig in INT TERM HUP USR1 USR2 PIPE; do
    if ! ab::compat::assoc_has _AB_SIG_INSTALLED "${sig}"; then
      ab::signal::_install_trap "${sig}"
      ab::compat::assoc_set _AB_SIG_INSTALLED "${sig}" "1"
    fi
  done
}

# ---------------------------------------------------------------------------
# ab::signal::cleanup_on_exit FN
# Convenience: register FN to run on EXIT.
# ---------------------------------------------------------------------------
ab::signal::cleanup_on_exit() {
  ab::signal::on "EXIT" "$1"
}

# ---------------------------------------------------------------------------
# ab::signal::graceful_shutdown [TIMEOUT_S]
# Send handlers for TERM, then INT, then EXIT with a timeout.
# Useful for cleaning up background processes.
# ---------------------------------------------------------------------------
ab::signal::graceful_shutdown() {
  local timeout="${1:-5}"
  _ab_signal_dispatch "TERM"
  _ab_signal_dispatch "EXIT"
}

# ---------------------------------------------------------------------------
# ab::signal::status — print handler registry state
# ---------------------------------------------------------------------------
ab::signal::status() {
  printf '\n\033[1;36m── Signal Handler Registry ──\033[0m\n'
  local sig
  for sig in ${_AB_SIGNAL_VALID}; do
    local handlers
    handlers="$(ab::compat::assoc_get _AB_SIG_HANDLERS "${sig}")"
    [[ -z "${handlers}" ]] && continue
    local installed=""
    ab::compat::assoc_has _AB_SIG_INSTALLED "${sig}" && installed=" \033[0;32m[trap installed]\033[0m"
    local blocked=""
    ab::compat::assoc_has _AB_SIG_BLOCKED "${sig}" && blocked=" \033[0;31m[blocked]\033[0m"
    printf "  \033[1;33m%-8s\033[0m%b%b\n" "${sig}" "${installed}" "${blocked}"
    local h
    for h in ${handlers}; do
      printf '    └─ %s\n' "${h}"
    done
  done
  printf '\n'
}
