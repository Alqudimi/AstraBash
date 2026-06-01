#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: retry — Advanced Retry Patterns
# =============================================================================
# Provides retry helpers with configurable backoff strategies:
#   - Exponential backoff with optional jitter
#   - Linear backoff
#   - Retry until a condition is met
#   - Timeout-bounded retry
#   - Circuit breaker pattern
#
# Quick start:
#   ab::import retry
#   ab::retry::exponential 5 1 60 curl -sf https://api.example.com/health
#   ab::retry::until 30 2 _check_service_ready
# =============================================================================

[[ -n "${_AB_MOD_RETRY_LOADED:-}" ]] && return 0
readonly _AB_MOD_RETRY_LOADED=1

# ---------------------------------------------------------------------------
# Defaults (can be overridden)
# ---------------------------------------------------------------------------
_AB_RETRY_DEFAULT_MAX=3
_AB_RETRY_DEFAULT_DELAY=1

# ---------------------------------------------------------------------------
# ab::retry::set_default_max N
# ab::retry::set_default_delay SECONDS
# ---------------------------------------------------------------------------
ab::retry::set_default_max() { _AB_RETRY_DEFAULT_MAX="${1:-3}"; }
ab::retry::set_default_delay() { _AB_RETRY_DEFAULT_DELAY="${1:-1}"; }

# ---------------------------------------------------------------------------
# ab::retry::run MAX_ATTEMPTS DELAY_SEC COMMAND [ARGS...]
# Basic retry — fixed delay between attempts. Same semantics as ab::error::retry
# but with better output and return code propagation.
# ---------------------------------------------------------------------------
ab::retry::run() {
  local max="${1:-${_AB_RETRY_DEFAULT_MAX}}"
  local delay="${2:-${_AB_RETRY_DEFAULT_DELAY}}"
  shift 2

  local attempt=1 rc=0
  while ((attempt <= max)); do
    if "$@"; then
      return 0
    else
      rc=$?
    fi
    if ((attempt < max)); then
      printf '\033[0;33m[retry] attempt %d/%d failed (rc=%d) — retrying in %ss\033[0m\n' \
        "${attempt}" "${max}" "${rc}" "${delay}" >&2
      sleep "${delay}" 2>/dev/null || true
    fi
    attempt=$((attempt + 1))
  done

  printf '\033[0;31m[retry] all %d attempts failed (rc=%d): %s\033[0m\n' \
    "${max}" "${rc}" "$*" >&2
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::retry::exponential MAX_ATTEMPTS INITIAL_DELAY MAX_DELAY COMMAND [ARGS...]
# Retry with exponential backoff: delay doubles each attempt (capped at MAX_DELAY).
# Adds ±10% jitter to prevent thundering herd.
# ---------------------------------------------------------------------------
ab::retry::exponential() {
  local max="${1:-5}"
  local initial_delay="${2:-1}"
  local max_delay="${3:-60}"
  shift 3

  local attempt=1 delay="${initial_delay}" rc=0

  while ((attempt <= max)); do
    if "$@"; then
      return 0
    else
      rc=$?
    fi

    if ((attempt < max)); then
      # Add ±10% jitter (integer math)
      local jitter=$((delay / 10))
      ((jitter < 1)) && jitter=1
      local rand_sign=$((RANDOM % 2 == 0 ? 1 : -1))
      local rand_jitter=$(((RANDOM % jitter) * rand_sign))
      local actual_delay=$((delay + rand_jitter))
      ((actual_delay < 1)) && actual_delay=1

      printf '\033[0;33m[retry] attempt %d/%d failed (rc=%d) — exponential backoff %ds\033[0m\n' \
        "${attempt}" "${max}" "${rc}" "${actual_delay}" >&2

      sleep "${actual_delay}" 2>/dev/null || true

      # Double the delay, cap at max_delay
      delay=$((delay * 2))
      ((delay > max_delay)) && delay="${max_delay}"
    fi

    attempt=$((attempt + 1))
  done

  printf '\033[0;31m[retry] exponential backoff exhausted after %d attempts: %s\033[0m\n' \
    "${max}" "$*" >&2
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::retry::linear MAX_ATTEMPTS DELAY_SEC STEP_SEC COMMAND [ARGS...]
# Retry with linearly increasing delay: delay += STEP each attempt.
# ---------------------------------------------------------------------------
ab::retry::linear() {
  local max="${1:-5}"
  local delay="${2:-1}"
  local step="${3:-1}"
  shift 3

  local attempt=1 rc=0

  while ((attempt <= max)); do
    if "$@"; then
      return 0
    else
      rc=$?
    fi

    if ((attempt < max)); then
      printf '\033[0;33m[retry] attempt %d/%d failed (rc=%d) — linear backoff %ds\033[0m\n' \
        "${attempt}" "${max}" "${rc}" "${delay}" >&2
      sleep "${delay}" 2>/dev/null || true
      delay=$((delay + step))
    fi

    attempt=$((attempt + 1))
  done

  printf '\033[0;31m[retry] linear backoff exhausted after %d attempts: %s\033[0m\n' \
    "${max}" "$*" >&2
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::retry::until MAX_SECONDS POLL_INTERVAL CONDITION_COMMAND [ARGS...]
# Retry CONDITION_COMMAND every POLL_INTERVAL seconds until it succeeds
# or MAX_SECONDS is exceeded. Returns 0 on success, 1 on timeout.
# ---------------------------------------------------------------------------
ab::retry::until() {
  local timeout_s="${1:-30}"
  local interval="${2:-1}"
  shift 2

  local elapsed=0 rc=0

  while ((elapsed < timeout_s)); do
    if "$@"; then
      return 0
    else
      rc=$?
    fi

    sleep "${interval}" 2>/dev/null || true
    elapsed=$((elapsed + interval))

    if ((elapsed % 10 == 0)); then
      printf '\033[0;90m[retry] waiting... %ds / %ds\033[0m\n' \
        "${elapsed}" "${timeout_s}" >&2
    fi
  done

  printf '\033[0;31m[retry] timed out after %ds: %s\033[0m\n' \
    "${timeout_s}" "$*" >&2
  return 1
}

# ---------------------------------------------------------------------------
# ab::retry::with_timeout TIMEOUT_SEC COMMAND [ARGS...]
# Run command once with a timeout; retry is not applied — use alongside
# ab::retry::run/exponential for retry+timeout combos.
# ---------------------------------------------------------------------------
ab::retry::with_timeout() {
  local timeout_s="$1"
  shift

  if command -v timeout &>/dev/null; then
    timeout "${timeout_s}" "$@"
    local rc=$?
    if [[ "${rc}" == "124" ]]; then
      printf '\033[0;31m[retry] command timed out after %ss: %s\033[0m\n' \
        "${timeout_s}" "$*" >&2
      return 1
    fi
    return "${rc}"
  else
    "$@" &
    local pid=$!
    (
      sleep "${timeout_s}"
      kill "${pid}" 2>/dev/null
    ) &
    local watcher=$!
    wait "${pid}" 2>/dev/null
    local rc=$?
    kill "${watcher}" 2>/dev/null
    wait "${watcher}" 2>/dev/null
    if ((rc > 128)); then
      printf '\033[0;31m[retry] command timed out after %ss\033[0m\n' \
        "${timeout_s}" >&2
      return 1
    fi
    return "${rc}"
  fi
}

# ---------------------------------------------------------------------------
# Circuit Breaker Pattern
# State: CLOSED (normal) → OPEN (failing) → HALF-OPEN (probe)
#
# State is stored in: _AB_CB_<name>_STATE, _AB_CB_<name>_FAILURES, _AB_CB_<name>_LAST_FAIL
# ---------------------------------------------------------------------------

ab::compat::declare_assoc _AB_CB_STATES
ab::compat::declare_assoc _AB_CB_FAILURES
ab::compat::declare_assoc _AB_CB_LAST_FAIL
ab::compat::declare_assoc _AB_CB_THRESHOLDS
ab::compat::declare_assoc _AB_CB_COOLDOWN

# ---------------------------------------------------------------------------
# ab::retry::circuit_breaker_open NAME FAILURE_THRESHOLD COOLDOWN_SEC
# Register a circuit breaker with given name and configuration.
# ---------------------------------------------------------------------------
ab::retry::circuit_breaker_open() {
  local name="$1" threshold="${2:-5}" cooldown="${3:-30}"
  ab::compat::assoc_set _AB_CB_STATES "${name}" "CLOSED"
  ab::compat::assoc_set _AB_CB_FAILURES "${name}" "0"
  ab::compat::assoc_set _AB_CB_THRESHOLDS "${name}" "${threshold}"
  ab::compat::assoc_set _AB_CB_COOLDOWN "${name}" "${cooldown}"
  ab::compat::assoc_set _AB_CB_LAST_FAIL "${name}" "0"
}

# ---------------------------------------------------------------------------
# ab::retry::circuit_breaker_close NAME
# Reset a circuit breaker to CLOSED state.
# ---------------------------------------------------------------------------
ab::retry::circuit_breaker_close() {
  local name="$1"
  ab::compat::assoc_set _AB_CB_STATES "${name}" "CLOSED"
  ab::compat::assoc_set _AB_CB_FAILURES "${name}" "0"
  ab::compat::assoc_set _AB_CB_LAST_FAIL "${name}" "0"
}

# ---------------------------------------------------------------------------
# ab::retry::circuit_breaker_run NAME COMMAND [ARGS...]
# Run COMMAND through the named circuit breaker.
# Returns 0 on success, 1 on failure or open circuit.
# ---------------------------------------------------------------------------
ab::retry::circuit_breaker_run() {
  local name="$1"
  shift

  local state
  state="$(ab::compat::assoc_get _AB_CB_STATES "${name}" 2>/dev/null)"
  state="${state:-CLOSED}"

  local now
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    now="${EPOCHSECONDS}"
  else
    now="$(date +%s 2>/dev/null || printf '0')"
  fi

  # Check if OPEN circuit should probe (cooldown expired)
  if [[ "${state}" == "OPEN" ]]; then
    local last_fail cooldown
    last_fail="$(ab::compat::assoc_get _AB_CB_LAST_FAIL "${name}" 2>/dev/null)"
    cooldown="$(ab::compat::assoc_get _AB_CB_COOLDOWN "${name}" 2>/dev/null)"
    last_fail="${last_fail:-0}"
    cooldown="${cooldown:-30}"

    if ((now - last_fail >= cooldown)); then
      ab::compat::assoc_set _AB_CB_STATES "${name}" "HALF-OPEN"
      state="HALF-OPEN"
      printf '\033[0;33m[circuit-breaker:%s] probing (HALF-OPEN)\033[0m\n' "${name}" >&2
    else
      printf '\033[0;31m[circuit-breaker:%s] OPEN — request rejected (cooldown %ds remaining)\033[0m\n' \
        "${name}" "$((cooldown - (now - last_fail)))" >&2
      return 1
    fi
  fi

  # Run the command
  local rc=0
  "$@" || rc=$?

  if [[ "${rc}" -eq 0 ]]; then
    # Success — reset failures and close if half-open
    ab::compat::assoc_set _AB_CB_FAILURES "${name}" "0"
    if [[ "${state}" == "HALF-OPEN" ]]; then
      ab::compat::assoc_set _AB_CB_STATES "${name}" "CLOSED"
      printf '\033[0;32m[circuit-breaker:%s] CLOSED (service recovered)\033[0m\n' "${name}" >&2
    fi
    return 0
  else
    # Failure
    local failures threshold
    failures="$(ab::compat::assoc_get _AB_CB_FAILURES "${name}" 2>/dev/null)"
    threshold="$(ab::compat::assoc_get _AB_CB_THRESHOLDS "${name}" 2>/dev/null)"
    failures="${failures:-0}"
    threshold="${threshold:-5}"

    failures=$((failures + 1))
    ab::compat::assoc_set _AB_CB_FAILURES "${name}" "${failures}"
    ab::compat::assoc_set _AB_CB_LAST_FAIL "${name}" "${now}"

    if [[ "${state}" == "HALF-OPEN" ]] || ((failures >= threshold)); then
      ab::compat::assoc_set _AB_CB_STATES "${name}" "OPEN"
      printf '\033[0;31m[circuit-breaker:%s] OPEN (failures=%d/%d)\033[0m\n' \
        "${name}" "${failures}" "${threshold}" >&2
    else
      printf '\033[0;33m[circuit-breaker:%s] failure %d/%d\033[0m\n' \
        "${name}" "${failures}" "${threshold}" >&2
    fi

    return "${rc}"
  fi
}
