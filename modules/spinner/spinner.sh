#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: spinner — Terminal Spinner / Progress Indicator
# =============================================================================
# Provides animated terminal spinners for async operations.
# Zero-dependency by default. Uses background subshells for animation.
# Multiple named spinners can run concurrently.
#
# Quick start:
#   ab::import spinner
#   ab::spinner::start "s1" "Downloading..."
#   sleep 2
#   ab::spinner::succeed "s1" "Download complete"
# =============================================================================

[[ -n "${_AB_MOD_SPINNER_LOADED:-}" ]] && return 0
readonly _AB_MOD_SPINNER_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_SPIN_PIDS   # spinner_id → animation PID
ab::compat::declare_assoc _AB_SPIN_FILES  # spinner_id → state tmpfile
ab::compat::declare_assoc _AB_SPIN_LABELS # spinner_id → current label
ab::compat::declare_assoc _AB_SPIN_STATUS # spinner_id → running|done|fail|warn

_AB_SPIN_STYLE="dots"
_AB_SPIN_COLOR="${AB_SPIN_COLOR:-\033[0;36m}"
_AB_SPIN_TMPDIR="${TMPDIR:-/tmp}/astrabash.spin.$$"
mkdir -p "${_AB_SPIN_TMPDIR}" 2>/dev/null || true

# ---------------------------------------------------------------------------
# Built-in spinner styles
# Format: space-separated frame strings
# ---------------------------------------------------------------------------
declare -gA _AB_SPIN_STYLES
_AB_SPIN_STYLES=(
  [dots]="⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏"
  [line]="- \\ | /"
  [arc]="◜ ◠ ◝ ◞ ◡ ◟"
  [circle]="◐ ◓ ◑ ◒"
  [bounce]="⠁ ⠂ ⠄ ⠂"
  [bars]="▏ ▎ ▍ ▌ ▋ ▊ ▉ █ ▉ ▊ ▋ ▌ ▍ ▎"
  [arrow]="← ↖ ↑ ↗ → ↘ ↓ ↙"
  [clock]="🕐 🕑 🕒 🕓 🕔 🕕 🕖 🕗 🕘 🕙 🕚 🕛"
  [star]="✶ ✸ ✹ ✺ ✹ ✷"
  [pipe]="┤ ┘ ┴ └ ├ ┌ ┬ ┐"
)

# ---------------------------------------------------------------------------
# ab::spinner::set_style STYLE_NAME
# ---------------------------------------------------------------------------
ab::spinner::set_style() {
  local style="$1"
  if [[ -v "_AB_SPIN_STYLES[${style}]" ]]; then
    _AB_SPIN_STYLE="${style}"
  else
    printf '[spinner] WARN: unknown style: %s — using dots\n' "${style}" >&2
    _AB_SPIN_STYLE="dots"
  fi
}

# ---------------------------------------------------------------------------
# ab::spinner::set_color ANSI_CODE
# ---------------------------------------------------------------------------
ab::spinner::set_color() {
  _AB_SPIN_COLOR="${1:-\033[0;36m}"
}

# ---------------------------------------------------------------------------
# ab::spinner::list_styles
# ---------------------------------------------------------------------------
ab::spinner::list_styles() {
  local s
  for s in "${!_AB_SPIN_STYLES[@]}"; do
    printf '  %-12s  %s\n' "${s}" "${_AB_SPIN_STYLES[${s}]}"
  done | sort
}

# ---------------------------------------------------------------------------
# Internal: animation loop (runs in background subshell)
# ---------------------------------------------------------------------------
_ab_spin_loop() {
  local state_file="$1" label="$2" style="$3" color="$4"
  local reset="\033[0m"
  local erase="\033[2K\r"

  local frames
  IFS=' ' read -ra frames <<<"${_AB_SPIN_STYLES[${style}]:-${_AB_SPIN_STYLES[dots]}}"
  local n_frames=${#frames[@]}
  local i=0

  # Hide cursor
  printf '\033[?25l' 2>/dev/null || true

  while [[ -f "${state_file}" ]]; do
    local current_label
    # "|| printf ''" (2.3.22 set -e hardening): the state file is deleted by
    # ::stop — the normal shutdown path. Deleting it between this loop's
    # [[ -f ]] test and the read used to abort the whole caller under
    # set -e; a lost race now falls back to the last label (empty → label).
    current_label="$(cat "${state_file}" 2>/dev/null || printf '')"
    [[ -z "${current_label}" ]] && current_label="${label}"

    local frame="${frames[$((i % n_frames))]}"
    printf "${erase}${color}%s${reset}  %s" "${frame}" "${current_label}" >&2
    i=$((i + 1))
    sleep 0.1 2>/dev/null || sleep 1
  done

  # Restore cursor
  printf '\033[?25h' 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# ab::spinner::start SPINNER_ID LABEL [STYLE]
# Start an animated spinner in the background.
# ---------------------------------------------------------------------------
ab::spinner::start() {
  local id="${1:-default}" label="${2:-Working...}" style="${3:-${_AB_SPIN_STYLE}}"

  # If already running, just update label
  if ab::spinner::is_running "${id}"; then
    ab::spinner::update "${id}" "${label}"
    return 0
  fi

  local state_file="${_AB_SPIN_TMPDIR}/${id}.state"
  printf '%s' "${label}" >"${state_file}"

  ab::compat::assoc_set _AB_SPIN_FILES "${id}" "${state_file}"
  ab::compat::assoc_set _AB_SPIN_LABELS "${id}" "${label}"
  ab::compat::assoc_set _AB_SPIN_STATUS "${id}" "running"

  # Start animation in background (only if TTY)
  if [[ -t 2 ]]; then
    _ab_spin_loop "${state_file}" "${label}" "${style}" "${_AB_SPIN_COLOR}" &
    ab::compat::assoc_set _AB_SPIN_PIDS "${id}" "$!"
    disown "$!" 2>/dev/null || true
  fi
}

# ---------------------------------------------------------------------------
# ab::spinner::update SPINNER_ID NEW_LABEL
# Update the label of a running spinner.
# ---------------------------------------------------------------------------
ab::spinner::update() {
  local id="${1:-default}" label="$2"
  local state_file
  state_file="$(ab::compat::assoc_get _AB_SPIN_FILES "${id}")"
  if [[ -n "${state_file}" && -f "${state_file}" ]]; then
    printf '%s' "${label}" >"${state_file}"
    ab::compat::assoc_set _AB_SPIN_LABELS "${id}" "${label}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: stop spinner and print final status line
# ---------------------------------------------------------------------------
_ab_spin_finish() {
  local id="$1" symbol="$2" color="$3" final_label="$4"
  local reset="\033[0m"
  local erase="\033[2K\r"

  # Kill animation process
  local pid
  pid="$(ab::compat::assoc_get _AB_SPIN_PIDS "${id}" 2>/dev/null)"
  if [[ -n "${pid}" ]]; then
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
  fi

  # Remove state file (stops the animation loop if still running)
  local state_file
  state_file="$(ab::compat::assoc_get _AB_SPIN_FILES "${id}" 2>/dev/null)"
  [[ -n "${state_file}" ]] && rm -f "${state_file}" 2>/dev/null || true

  # Print final line
  printf '\033[?25h' 2>/dev/null || true
  printf "${erase}${color}%s\033[0m  %s\n" "${symbol}" "${final_label}" >&2

  ab::compat::assoc_set _AB_SPIN_STATUS "${id}" "done"
  ab::compat::assoc_unset _AB_SPIN_PIDS "${id}"
  ab::compat::assoc_unset _AB_SPIN_FILES "${id}"
}

# ---------------------------------------------------------------------------
# ab::spinner::stop SPINNER_ID [LABEL]
# Stop the spinner (neutral — no success/fail symbol).
# ---------------------------------------------------------------------------
ab::spinner::stop() {
  local id="${1:-default}" label="${2:-}"
  [[ -z "${label}" ]] && label="$(ab::compat::assoc_get _AB_SPIN_LABELS "${id}" 2>/dev/null)"
  _ab_spin_finish "${id}" "○" "\033[0;37m" "${label}"
}

# ---------------------------------------------------------------------------
# ab::spinner::succeed SPINNER_ID [LABEL]
# Stop with success indicator.
# ---------------------------------------------------------------------------
ab::spinner::succeed() {
  local id="${1:-default}" label="${2:-}"
  [[ -z "${label}" ]] && label="$(ab::compat::assoc_get _AB_SPIN_LABELS "${id}" 2>/dev/null)"
  _ab_spin_finish "${id}" "✔" "\033[0;32m" "${label}"
}

# ---------------------------------------------------------------------------
# ab::spinner::fail SPINNER_ID [LABEL]
# Stop with failure indicator.
# ---------------------------------------------------------------------------
ab::spinner::fail() {
  local id="${1:-default}" label="${2:-}"
  [[ -z "${label}" ]] && label="$(ab::compat::assoc_get _AB_SPIN_LABELS "${id}" 2>/dev/null)"
  _ab_spin_finish "${id}" "✖" "\033[0;31m" "${label}"
}

# ---------------------------------------------------------------------------
# ab::spinner::warn SPINNER_ID [LABEL]
# Stop with warning indicator.
# ---------------------------------------------------------------------------
ab::spinner::warn() {
  local id="${1:-default}" label="${2:-}"
  [[ -z "${label}" ]] && label="$(ab::compat::assoc_get _AB_SPIN_LABELS "${id}" 2>/dev/null)"
  _ab_spin_finish "${id}" "⚠" "\033[0;33m" "${label}"
}

# ---------------------------------------------------------------------------
# ab::spinner::is_running SPINNER_ID
# Returns 0 if the spinner is currently active.
# ---------------------------------------------------------------------------
ab::spinner::is_running() {
  local id="${1:-default}"
  local state_file
  state_file="$(ab::compat::assoc_get _AB_SPIN_FILES "${id}" 2>/dev/null)"
  [[ -n "${state_file}" && -f "${state_file}" ]]
}

# ---------------------------------------------------------------------------
# ab::spinner::run_with LABEL COMMAND [ARGS...]
# Convenience: run a command with a spinner, auto-succeed or auto-fail.
# ---------------------------------------------------------------------------
ab::spinner::run_with() {
  local label="$1"
  shift
  # BASHPID keeps the id unique even when run_with is called from a subshell.
  local id="_ab_run_${BASHPID:-${$}}"
  ab::spinner::start "${id}" "${label}"
  local rc=0
  "$@" 2>/dev/null || rc=$?
  if [[ "${rc}" -eq 0 ]]; then
    ab::spinner::succeed "${id}" "${label}"
  else
    ab::spinner::fail "${id}" "${label} (exit ${rc})"
  fi
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Cleanup on module unload / exit
# ---------------------------------------------------------------------------
_ab_spinner_cleanup() {
  local id
  for id in $(ab::compat::assoc_keys _AB_SPIN_PIDS 2>/dev/null | tr ' ' '\n'); do
    local pid
    pid="$(ab::compat::assoc_get _AB_SPIN_PIDS "${id}" 2>/dev/null)"
    [[ -n "${pid}" ]] && kill "${pid}" 2>/dev/null || true
  done
  rm -rf "${_AB_SPIN_TMPDIR}" 2>/dev/null || true
  printf '\033[?25h' 2>/dev/null || true
}
trap '_ab_spinner_cleanup' EXIT
