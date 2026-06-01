#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: time — Date/Time Operations
# =============================================================================
# Uses Bash 5's EPOCHREALTIME when available; falls back to date(1).
# All timers are stored in the registry to avoid subshell overhead.
# =============================================================================

[[ -n "${_AB_MOD_TIME_LOADED:-}" ]] && return 0
readonly _AB_MOD_TIME_LOADED=1

declare -gA _AB_TIME_TIMERS=()

# ---------------------------------------------------------------------------
# Current time
# ---------------------------------------------------------------------------

ab::time::now() {
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf '%(%Y-%m-%d %H:%M:%S)T' -1
  else
    date '+%Y-%m-%d %H:%M:%S' 2>/dev/null
  fi
}

ab::time::now_ms() {
  ab::compat::hrtime_ms
}

ab::time::now_ns() {
  ab::compat::hrtime_ns
}

ab::time::epoch() {
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf '%d' "${EPOCHSECONDS}"
  else
    date +%s
  fi
}

# ---------------------------------------------------------------------------
# Formatting
# ---------------------------------------------------------------------------

ab::time::format() {
  local fmt="${1:-%Y-%m-%d %H:%M:%S}" epoch="${2:-}"
  if [[ -n "${epoch}" ]]; then
    date -d "@${epoch}" "+${fmt}" 2>/dev/null ||
      date -r "${epoch}" "+${fmt}" 2>/dev/null
  else
    date "+${fmt}"
  fi
}

ab::time::iso8601() {
  local epoch="${1:-}"
  if [[ -n "${epoch}" ]]; then
    date -d "@${epoch}" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null ||
      date -r "${epoch}" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null
  else
    date -u '+%Y-%m-%dT%H:%M:%SZ'
  fi
}

ab::time::rfc3339() {
  date -u '+%Y-%m-%dT%H:%M:%S+00:00' 2>/dev/null
}

ab::time::date() { date '+%Y-%m-%d' 2>/dev/null; }
ab::time::year() { date '+%Y' 2>/dev/null; }
ab::time::month() { date '+%m' 2>/dev/null; }
ab::time::day() { date '+%d' 2>/dev/null; }
ab::time::hour() { date '+%H' 2>/dev/null; }
ab::time::minute() { date '+%M' 2>/dev/null; }
ab::time::second() { date '+%S' 2>/dev/null; }
ab::time::weekday() { date '+%A' 2>/dev/null; }
ab::time::utc() { date -u '+%Y-%m-%d %H:%M:%S' 2>/dev/null; }
ab::time::local() { date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null; }
ab::time::timezone() { date '+%Z' 2>/dev/null; }

# ---------------------------------------------------------------------------
# Arithmetic
# ---------------------------------------------------------------------------

ab::time::add() {
  local epoch="$1" amount="$2" unit="${3:-seconds}"
  local secs=0
  case "${unit}" in
    second*) secs="${amount}" ;;
    minute*) secs=$((amount * 60)) ;;
    hour*) secs=$((amount * 3600)) ;;
    day*) secs=$((amount * 86400)) ;;
    week*) secs=$((amount * 604800)) ;;
    month*) secs=$((amount * 2592000)) ;;
    year*) secs=$((amount * 31536000)) ;;
  esac
  printf '%d' $((epoch + secs))
}

ab::time::sub() {
  ab::time::add "$1" "$((-$2))" "$3"
}

ab::time::diff() {
  local from="$1" to="$2" unit="${3:-seconds}"
  local diff_s=$((to - from))
  case "${unit}" in
    seconds) printf '%d' "${diff_s}" ;;
    minutes) printf '%d' $((diff_s / 60)) ;;
    hours) printf '%d' $((diff_s / 3600)) ;;
    days) printf '%d' $((diff_s / 86400)) ;;
    *) printf '%d' "${diff_s}" ;;
  esac
}

ab::time::is_before() { ((${1} < ${2})); }
ab::time::is_after() { ((${1} > ${2})); }

# ---------------------------------------------------------------------------
# Sleep
# ---------------------------------------------------------------------------

ab::time::sleep() {
  sleep "${1}"
}

ab::time::sleep_ms() {
  local ms="${1}"
  sleep "$(awk "BEGIN { printf \"%.3f\", ${ms}/1000 }")"
}

# ---------------------------------------------------------------------------
# Named timers (in-memory, no subshells)
# ---------------------------------------------------------------------------

ab::time::timer_start() {
  local name="${1:-default}"
  ab::compat::assoc_set _AB_TIME_TIMERS "${name}" "$(ab::compat::hrtime_ns)"
}

ab::time::timer_stop() {
  local name="${1:-default}"
  local start
  start="$(ab::compat::assoc_get _AB_TIME_TIMERS "${name}")"
  [[ -z "${start}" ]] && {
    printf '0'
    return
  }
  local now
  now="$(ab::compat::hrtime_ns)"
  local elapsed_ms=$(((now - start) / 1000000))
  ab::compat::assoc_unset _AB_TIME_TIMERS "${name}"
  printf '%d' "${elapsed_ms}"
}

ab::time::timer_elapsed() {
  local name="${1:-default}"
  local start
  start="$(ab::compat::assoc_get _AB_TIME_TIMERS "${name}")"
  [[ -z "${start}" ]] && {
    printf '0'
    return
  }
  local now
  now="$(ab::compat::hrtime_ns)"
  printf '%d' $(((now - start) / 1000000))
}

# ---------------------------------------------------------------------------
# Human-readable duration
# ---------------------------------------------------------------------------

ab::time::duration_human() {
  local secs="${1}"
  local days=$((secs / 86400))
  local hours=$(((secs % 86400) / 3600))
  local mins=$(((secs % 3600) / 60))
  local s=$((secs % 60))
  local result=""
  ((days > 0)) && result+="${days}d "
  ((hours > 0)) && result+="${hours}h "
  ((mins > 0)) && result+="${mins}m "
  result+="${s}s"
  printf '%s' "${result# }"
}

# ---------------------------------------------------------------------------
# Parse ISO-8601 date to epoch (requires date or python3)
# ---------------------------------------------------------------------------

ab::time::parse() {
  local datestr="$1"
  date -d "${datestr}" +%s 2>/dev/null ||
    date -j -f '%Y-%m-%dT%H:%M:%S' "${datestr}" +%s 2>/dev/null ||
    python3 -c "from datetime import datetime; import calendar; \
    print(calendar.timegm(datetime.fromisoformat('${datestr}').timetuple()))" 2>/dev/null
}
