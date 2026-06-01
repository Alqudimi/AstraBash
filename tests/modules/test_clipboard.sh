#!/usr/bin/env bash
# =============================================================================
# Test Suite: clipboard module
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
_t_false() {
  local name="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import clipboard

# ---------------------------------------------------------------------------
_t_hdr "Module Loading"

_t_true "module loaded: ab::clipboard::copy exists" declare -f ab::clipboard::copy
_t_true "module loaded: ab::clipboard::paste exists" declare -f ab::clipboard::paste
_t_true "module loaded: ab::clipboard::clear exists" declare -f ab::clipboard::clear
_t_true "module loaded: ab::clipboard::copy_file exists" declare -f ab::clipboard::copy_file
_t_true "module loaded: ab::clipboard::available exists" declare -f ab::clipboard::available
_t_true "module loaded: ab::clipboard::backend exists" declare -f ab::clipboard::backend

# ---------------------------------------------------------------------------
_t_hdr "Backend Detection"

_backend="$(ab::clipboard::backend)"
_t_true "backend: returns a non-empty string" test -n "${_backend}"
printf '  (detected backend: %s)\n' "${_backend}"

# ---------------------------------------------------------------------------
_t_hdr "Clipboard Operations"

if ab::clipboard::available; then
  printf '  (clipboard available — running full tests)\n'

  ab::clipboard::copy "AstraBash test string $$"
  _pasted="$(ab::clipboard::paste 2>/dev/null || true)"
  _t_eq "copy+paste: round-trip" "AstraBash test string $$" "${_pasted}"

  ab::clipboard::clear
  _after_clear="$(ab::clipboard::paste 2>/dev/null || true)"
  _t_eq "clear: clipboard is empty" "" "${_after_clear}"

  # copy_file
  _tmpf="$(mktemp)"
  printf 'file content test %s' "$$" >"${_tmpf}"
  ab::clipboard::copy_file "${_tmpf}"
  _from_file="$(ab::clipboard::paste 2>/dev/null || true)"
  _t_eq "copy_file: contents match" "file content test $$" "${_from_file}"
  rm -f "${_tmpf}"

  # copy_file: nonexistent file
  _cpf_rc=0
  ab::clipboard::copy_file "/nonexistent/path/$$" 2>/dev/null || _cpf_rc=$?
  [[ "${_cpf_rc}" -ne 0 ]] &&
    _t_ok "copy_file: fails for missing file" ||
    _t_fail "copy_file: missing file" "non-zero" "${_cpf_rc}"

else
  printf '  (no clipboard backend — skipping operational tests)\n'
  _t_skip "copy+paste: no backend"
  _t_skip "clear: no backend"
  _t_skip "copy_file: no backend"
  _t_skip "copy_file error: no backend"
fi

# ---------------------------------------------------------------------------
_t_hdr "Error Handling"

# paste when unavailable should not crash — just possibly return error
if ! ab::clipboard::available; then
  _paste_rc=0
  ab::clipboard::paste 2>/dev/null || _paste_rc=$?
  [[ "${_paste_rc}" -ne 0 ]] &&
    _t_ok "paste: returns error when no backend" ||
    _t_skip "paste: no backend but exit 0 (may have partial backend)"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
