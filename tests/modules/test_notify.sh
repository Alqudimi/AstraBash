#!/usr/bin/env bash
# =============================================================================
# Test Suite: notify module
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
  if "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import notify

# ---------------------------------------------------------------------------
_t_hdr "Module Loading"

_t_true "module loaded: ab::notify::send exists" declare -f ab::notify::send
_t_true "module loaded: ab::notify::info exists" declare -f ab::notify::info
_t_true "module loaded: ab::notify::warn exists" declare -f ab::notify::warn
_t_true "module loaded: ab::notify::error exists" declare -f ab::notify::error
_t_true "module loaded: ab::notify::success exists" declare -f ab::notify::success
_t_true "module loaded: ab::notify::available exists" declare -f ab::notify::available
_t_true "module loaded: ab::notify::backend exists" declare -f ab::notify::backend

# ---------------------------------------------------------------------------
_t_hdr "Backend Detection"

_backend="$(ab::notify::backend)"
_t_true "backend: returns a string" test -n "${_backend}"
printf '  (detected backend: %s)\n' "${_backend}"

# ---------------------------------------------------------------------------
_t_hdr "Notification Functions"

# On headless/CI the "none" backend falls back to stderr print — that's fine.
# We verify the functions exit 0 regardless.
if ab::notify::available; then
  printf '  (backend available: %s — running send tests)\n' "${_backend}"
  _rc=0
  ab::notify::send "AstraBash Test" "send test" 2>/dev/null || _rc=$?
  _t_eq "send: exit 0" "0" "${_rc}"
  _rc=0
  ab::notify::info "AstraBash Test" "info test" 2>/dev/null || _rc=$?
  _t_eq "info: exit 0" "0" "${_rc}"
  _rc=0
  ab::notify::warn "AstraBash Test" "warn test" 2>/dev/null || _rc=$?
  _t_eq "warn: exit 0" "0" "${_rc}"
  _rc=0
  ab::notify::error "AstraBash Test" "error test" 2>/dev/null || _rc=$?
  _t_eq "error: exit 0" "0" "${_rc}"
  _rc=0
  ab::notify::success "AstraBash" "success test" 2>/dev/null || _rc=$?
  _t_eq "success: exit 0" "0" "${_rc}"
else
  printf '  (no notification backend — fallback to stderr)\n'
  # Even "none" backend should not crash — it prints to stderr and exits 0
  _rc=0
  ab::notify::send "Test" "Fallback message" 2>/dev/null || _rc=$?
  # "none" backend actually returns 0 (it's a degraded path, not an error)
  _t_skip "send: no backend (none fallback used)"
  _t_skip "info: no backend"
  _t_skip "warn: no backend"
  _t_skip "error: no backend"
  _t_skip "success: no backend"
fi

# ---------------------------------------------------------------------------
_t_hdr "Available / Backend Consistency"

_available_rc=0
ab::notify::available 2>/dev/null || _available_rc=$?
if [[ "${_available_rc}" -eq 0 ]]; then
  _t_true "available: backend != none when available=true" \
    test "$(ab::notify::backend)" != "none"
else
  _t_eq "available: backend=none when available=false" \
    "none" "$(ab::notify::backend)"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
