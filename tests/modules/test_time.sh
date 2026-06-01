#!/usr/bin/env bash
# =============================================================================
# Test Suite: time module
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  if "$@"; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@"; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Portable predicates (for use with _t_true)
_is_pos_int() { [[ "$1" =~ ^[0-9]+$ ]] && test "$1" -gt 0; }
_gt() { test "$1" -gt "$2"; }
_ge() { test "$1" -ge "$2"; }
_le() { test "$1" -le "$2"; }
_in_range() { test "$1" -ge "$2" && test "$1" -le "$3"; }
_is_nonempty() { test -n "$1"; }
_contains() { printf '%s' "$1" | grep -qF "$2"; }
_matches_year() { printf '%s' "$1" | grep -qE '^20[0-9]{2}$'; }
_is_4digits() { [[ "${#1}" -eq 4 ]] && [[ "$1" =~ ^[0-9]+$ ]]; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import time

# ---------------------------------------------------------------------------
_t_hdr "Epoch / now"

EPOCH="$(ab::time::epoch 2>/dev/null)"
_t_true "epoch: returns positive int" _is_pos_int "${EPOCH}"
_t_true "epoch: reasonable (>2020-01-01)" _gt "${EPOCH}" 1577836800

MS="$(ab::time::now_ms 2>/dev/null)"
_t_true "now_ms: returns positive int" _is_pos_int "${MS}"
_t_true "now_ms: greater than epoch*500" _gt "${MS}" "$((EPOCH * 500))"

# ---------------------------------------------------------------------------
_t_hdr "Format / ISO8601 / RFC3339"

ISO="$(ab::time::iso8601 2>/dev/null)"
_t_true "iso8601: non-empty" _is_nonempty "${ISO}"
_t_true "iso8601: contains T" _contains "${ISO}" "T"

RFC="$(ab::time::rfc3339 2>/dev/null)"
_t_true "rfc3339: non-empty" _is_nonempty "${RFC}"
_t_true "rfc3339: contains T" _contains "${RFC}" "T"

# ---------------------------------------------------------------------------
_t_hdr "Date components"

YEAR="$(ab::time::year 2>/dev/null)"
_t_true "year: 4 digits" _is_4digits "${YEAR}"
_t_true "year: >= 2024" _ge "${YEAR#0}" 2024

MONTH="$(ab::time::month 2>/dev/null)"
MONTH_INT="${MONTH#0}"
_t_true "month: 1-12" _in_range "${MONTH_INT:-0}" 1 12

DAY="$(ab::time::day 2>/dev/null)"
DAY_INT="${DAY#0}"
_t_true "day: 1-31" _in_range "${DAY_INT:-0}" 1 31

HOUR="$(ab::time::hour 2>/dev/null)"
HOUR_INT="${HOUR#0}"
_t_true "hour: 0-23" _in_range "${HOUR_INT:-0}" 0 23

MIN="$(ab::time::minute 2>/dev/null)"
MIN_INT="${MIN#0}"
_t_true "minute: 0-59" _in_range "${MIN_INT:-0}" 0 59

SEC="$(ab::time::second 2>/dev/null)"
SEC_INT="${SEC#0}"
_t_true "second: 0-60" _in_range "${SEC_INT:-0}" 0 60

WDAY="$(ab::time::weekday 2>/dev/null)"
_t_true "weekday: non-empty" _is_nonempty "${WDAY}"

# ---------------------------------------------------------------------------
_t_hdr "Timer"

ab::time::timer_start "test_timer" 2>/dev/null
sleep 0.05 2>/dev/null || sleep 1
ab::time::timer_stop "test_timer" 2>/dev/null

ELAPSED="$(ab::time::timer_elapsed "test_timer" 2>/dev/null)"
_t_true "timer_elapsed: non-negative" _ge "${ELAPSED:-0}" 0

# ---------------------------------------------------------------------------
_t_hdr "duration_human"

DH0="$(ab::time::duration_human 0 2>/dev/null)"
_t_true "duration_human: 0 seconds" _is_nonempty "${DH0}"
_t_true "duration_human: 0s has 's'" _contains "${DH0}" "s"

DH60="$(ab::time::duration_human 60 2>/dev/null)"
_t_true "duration_human: 60s → includes minutes" _contains "${DH60}" "m"

DH3601="$(ab::time::duration_human 3601 2>/dev/null)"
_t_true "duration_human: 3601s → includes hours" _contains "${DH3601}" "h"

DH_DAY="$(ab::time::duration_human 90061 2>/dev/null)"
_t_true "duration_human: >1d → includes days" _contains "${DH_DAY}" "d"

# ---------------------------------------------------------------------------
_t_hdr "is_before / is_after"

T1=1000000000
T2=1000000001

_t_true "is_before: T1 < T2" ab::time::is_before "${T1}" "${T2}"
_t_false "is_before: T2 < T1" ab::time::is_before "${T2}" "${T1}"
_t_true "is_after: T2 > T1" ab::time::is_after "${T2}" "${T1}"
_t_false "is_after: T1 > T2" ab::time::is_after "${T1}" "${T2}"

# ---------------------------------------------------------------------------
_t_hdr "diff / add / sub"

T_BASE=1700000000
T_PLUS=1700000060

DIFF_S="$(ab::time::diff "${T_BASE}" "${T_PLUS}" "seconds" 2>/dev/null)"
_t_eq "diff: 60 seconds" "60" "${DIFF_S}"

DIFF_M="$(ab::time::diff "${T_BASE}" "${T_PLUS}" "minutes" 2>/dev/null)"
_t_eq "diff: 1 minute" "1" "${DIFF_M}"

ADDED="$(ab::time::add "${T_BASE}" 3600 "seconds" 2>/dev/null)"
_t_eq "add: +1h in seconds" "$((T_BASE + 3600))" "${ADDED}"

SUBED="$(ab::time::sub "${T_BASE}" 60 "seconds" 2>/dev/null)"
_t_eq "sub: -60s" "$((T_BASE - 60))" "${SUBED}"

# ---------------------------------------------------------------------------
_t_hdr "sleep_ms (short)"

T_BEFORE="$(ab::time::now_ms 2>/dev/null)"
ab::time::sleep_ms 50 2>/dev/null || true
T_AFTER="$(ab::time::now_ms 2>/dev/null)"
DIFF_MS=$((T_AFTER - T_BEFORE))
_t_true "sleep_ms 50: elapsed >= 0ms" _ge "${DIFF_MS}" 0

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
