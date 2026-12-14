#!/usr/bin/env bash
# =============================================================================
# Test Suite: fmt module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import fmt

# Use built-in assert module if available
if ab::registry::is_registered "assert"; then
  ab::import assert
  ab::assert::set_verbose 1
  USING_ASSERT=1
else
  TESTS_PASSED=0
  TESTS_FAILED=0
  _t_ok() {
    TESTS_PASSED=$((TESTS_PASSED + 1))
    printf '  \033[0;32m✔\033[0m %s\n' "$1"
  }
  _t_fail() {
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
  }
  _t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
  _t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }
  USING_ASSERT=0
fi

# ---------------------------------------------------------------------------
# Terminal width
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Terminal width"
  W="$(ab::fmt::terminal_width)"
  ab::assert::matches "terminal_width returns number" "${W}" '^[0-9]+$'
  ab::assert::gte "terminal_width >= 40" "${W}" 40
  ab::assert::suite_end
else
  _t_hdr "Terminal width"
  W="$(ab::fmt::terminal_width)"
  [[ "${W}" =~ ^[0-9]+$ ]] && _t_ok "returns a number" || _t_fail "returns a number"
fi

# ---------------------------------------------------------------------------
# Alignment
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Alignment"
  ab::assert::eq "align_left pads right" "hello   " "$(ab::fmt::align_left "hello" 8)"
  ab::assert::eq "align_right pads left" "   hello" "$(ab::fmt::align_right "hello" 8)"
  ab::assert::eq "align_center pads both" "  hello " "$(ab::fmt::align_center "hello" 8)"
  ab::assert::eq "align_left: already wide" "hello world" "$(ab::fmt::align_left "hello world" 5)"
  ab::assert::suite_end
else
  _t_hdr "Alignment"
  _t_eq "align_left pads right" "hello   " "$(ab::fmt::align_left "hello" 8)"
  _t_eq "align_right pads left" "   hello" "$(ab::fmt::align_right "hello" 8)"
  _t_eq "align_center pads both" "  hello " "$(ab::fmt::align_center "hello" 8)"
fi

# ---------------------------------------------------------------------------
# ANSI stripping
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "ANSI strip"
  COLORED=$'\033[1;32mhello\033[0m world'
  STRIPPED="$(ab::fmt::strip_ansi "${COLORED}")"
  ab::assert::eq "strip_ansi removes codes" "hello world" "${STRIPPED}"
  ab::assert::eq "visible_len counts visible only" "11" "$(ab::fmt::visible_len "${COLORED}")"
  ab::assert::suite_end
else
  _t_hdr "ANSI strip"
  COLORED=$'\033[1;32mhello\033[0m world'
  STRIPPED="$(ab::fmt::strip_ansi "${COLORED}")"
  _t_eq "strip_ansi removes codes" "hello world" "${STRIPPED}"
fi

# ---------------------------------------------------------------------------
# Number formatting
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Number formatting"
  ab::assert::eq "bytes: bytes" "512 B" "$(ab::fmt::bytes 512)"
  ab::assert::eq "duration: secs" "45s" "$(ab::fmt::duration 45)"
  ab::assert::eq "duration: mins" "2m30s" "$(ab::fmt::duration 150)"
  ab::assert::eq "duration: hours" "1h30m" "$(ab::fmt::duration 5400)"
  ab::assert::suite_end
else
  _t_hdr "Number formatting"
  _t_eq "bytes: bytes" "512 B" "$(ab::fmt::bytes 512)"
  _t_eq "duration: secs" "45s" "$(ab::fmt::duration 45)"
  _t_eq "duration: mins" "2m30s" "$(ab::fmt::duration 150)"
fi

# ---------------------------------------------------------------------------
# Progress
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Progress"
  P="$(ab::fmt::progress 50 100 20)"
  ab::assert::contains "progress contains 50%" "${P}" "50%"
  P0="$(ab::fmt::progress 0 100 10)"
  ab::assert::contains "progress 0%" "${P0}" "0%"
  P100="$(ab::fmt::progress 100 100 10)"
  ab::assert::contains "progress 100%" "${P100}" "100%"
  ab::assert::suite_end
else
  _t_hdr "Progress"
  P="$(ab::fmt::progress 50 100 20)"
  [[ "${P}" == *"50%"* ]] && _t_ok "contains 50%" || _t_fail "contains 50%"
fi

# ---------------------------------------------------------------------------
# Wrap
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Word wrap"
  TEXT="Hello world this is a test"
  WRAPPED="$(ab::fmt::wrap "${TEXT}" 12)"
  ab::assert::contains "wrap breaks lines" "${WRAPPED}" $'\n'
  ab::assert::suite_end
fi

# ---------------------------------------------------------------------------
# Box
# ---------------------------------------------------------------------------
# ab::fmt::box had zero direct coverage while its border path carries the
# SC2155 hygiene split (2.3.13) — pin structure: corners, title, and the
# exact line count (top, title, separator, each line, bottom).
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::suite_begin "Box"
  BOX="$(ab::fmt::box "Title" "line1" "line2")"
  ab::assert::contains "box: top-left corner" "${BOX}" "╭"
  ab::assert::contains "box: top-right corner" "${BOX}" "╮"
  ab::assert::contains "box: bottom corner" "${BOX}" "╰"
  ab::assert::contains "box: renders title" "${BOX}" "Title"
  ab::assert::contains "box: renders content" "${BOX}" "line2"
  mapfile -t BOX_LINES <<< "${BOX}"
  ab::assert::eq "box: line count (top/title/sep/2 lines/bottom)" 6 "${#BOX_LINES[@]}"
  ab::assert::suite_end
else
  _t_hdr "Box"
  BOX="$(ab::fmt::box "Title" "line1" "line2")"
  [[ "${BOX}" == *"╭"* ]] && _t_ok "box: top-left corner" || _t_fail "box: top-left corner"
  [[ "${BOX}" == *"Title"* ]] && _t_ok "box: renders title" || _t_fail "box: renders title"
  [[ "${BOX}" == *"╰"* ]] && _t_ok "box: bottom corner" || _t_fail "box: bottom corner"
fi

# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------
if [[ "${USING_ASSERT}" == "1" ]]; then
  ab::assert::report
  exit "${_AB_ASSERT_FAILED}"
else
  printf '\n\033[1;36m── Results ──\033[0m\n'
  printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
  printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
  [[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
fi
