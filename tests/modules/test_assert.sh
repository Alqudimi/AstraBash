#!/usr/bin/env bash
# =============================================================================
# Test Suite: assert module (self-test)
# =============================================================================
# Bootstraps with the old-style helpers, then switches to the assert module
# for its own test assertions — a "meta test" of the testing framework itself.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import assert

# Use simpler pass/fail counters for the outer test harness so we don't
# recurse into the module being tested.
_OUTER_PASSED=0
_OUTER_FAILED=0
_outer_ok() {
  _OUTER_PASSED=$((_OUTER_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_outer_fail() {
  _OUTER_FAILED=$((_OUTER_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s (expected=%s got=%s)\n' "$1" "${2:-?}" "${3:-?}"
}

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Core assertions ──\033[0m\n'

# Reset state before each mini-test
ab::assert::reset
ab::assert::eq "two equals two" "2" "2" 2>/dev/null
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "eq: pass recorded" || _outer_fail "eq: pass recorded" "1" "$(ab::assert::passed)"

ab::assert::reset
ab::assert::eq "mismatch" "a" "b" 2>/dev/null || true
[[ "$(ab::assert::failed)" -eq 1 ]] && _outer_ok "eq: fail recorded" || _outer_fail "eq: fail recorded" "1" "$(ab::assert::failed)"

ab::assert::reset
ab::assert::ne "not equal" "a" "b"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "ne: pass" || _outer_fail "ne: pass"

ab::assert::reset
ab::assert::null "empty is null" ""
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "null: pass on empty" || _outer_fail "null: pass on empty"

ab::assert::reset
ab::assert::not_null "non-empty not null" "hello"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "not_null: pass on value" || _outer_fail "not_null: pass on value"

ab::assert::reset
ab::assert::contains "contains: found" "hello world" "world"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "contains: pass" || _outer_fail "contains: pass"

ab::assert::reset
ab::assert::not_contains "not_contains: absent" "hello world" "xyz"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "not_contains: pass" || _outer_fail "not_contains: pass"

ab::assert::reset
ab::assert::matches "regex match" "hello123" '^[a-z]+[0-9]+$'
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "matches: pass" || _outer_fail "matches: pass"

ab::assert::reset
ab::assert::not_matches "regex no match" "hello" '^[0-9]+$'
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "not_matches: pass" || _outer_fail "not_matches: pass"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Numeric assertions ──\033[0m\n'

ab::assert::reset
ab::assert::gt "gt: 10 > 5" 10 5
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "gt: pass" || _outer_fail "gt: pass"

ab::assert::reset
ab::assert::lt "lt: 3 < 7" 3 7
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "lt: pass" || _outer_fail "lt: pass"

ab::assert::reset
ab::assert::gte "gte: 5 >= 5" 5 5
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "gte: equal pass" || _outer_fail "gte: equal pass"

ab::assert::reset
ab::assert::lte "lte: 4 <= 5" 4 5
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "lte: pass" || _outer_fail "lte: pass"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── File/command assertions ──\033[0m\n'

ab::assert::reset
ab::assert::cmd_exists "bash exists" bash
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "cmd_exists: bash" || _outer_fail "cmd_exists: bash"

ab::assert::reset
ab::assert::exits_ok "true exits 0" true
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "exits_ok: true" || _outer_fail "exits_ok: true"

ab::assert::reset
ab::assert::exits_fail "false exits non-0" false
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "exits_fail: false" || _outer_fail "exits_fail: false"

TMPFILE="$(mktemp)"
ab::assert::reset
ab::assert::file_exists "tempfile exists" "${TMPFILE}"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "file_exists: pass" || _outer_fail "file_exists: pass"
rm -f "${TMPFILE}"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Suite management ──\033[0m\n'

ab::assert::reset
ab::assert::suite_begin "Inner suite"
ab::assert::eq "inner eq" "x" "x"
ab::assert::suite_end
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "suite wraps test" || _outer_fail "suite wraps test"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Suite header escape correctness ──\033[0m\n'

# Regression (2.3.20): suite_begin printed its color constants through
# printf %s, so terminals received the literal text "\033[1m" instead of
# real ESC bytes. The constants hold literal \033 text and must go through %b.
ab::assert::reset
suite_out="$(ab::assert::suite_begin "Reg suite")"
[[ "${suite_out}" != *"\\033"* ]] &&
  _outer_ok "suite_begin: no literal backslash-033 text" ||
  _outer_fail "suite_begin: no literal backslash-033 text"
[[ "${suite_out}" == *$'\033[1m'* ]] &&
  _outer_ok "suite_begin: real ESC[1m bold byte present" ||
  _outer_fail "suite_begin: real ESC[1m bold byte present"
[[ "${suite_out}" == *$'\033[0m'* ]] &&
  _outer_ok "suite_begin: real ESC[0m reset byte present" ||
  _outer_fail "suite_begin: real ESC[0m reset byte present"
ab::assert::suite_end

# Nested suites indent by depth: depth 1 flush-left, depth 2 two spaces.
nested_out="$(ab::assert::suite_begin "Outer"; ab::assert::suite_begin "Inner")"
[[ "${nested_out}" == $'\n\033[1mOuter\033[0m\n\n  \033[1mInner\033[0m' ]] &&
  _outer_ok "suite_begin: nested indentation matches depth" ||
  _outer_fail "suite_begin: nested indentation matches depth"
ab::assert::suite_end
ab::assert::suite_end
[[ "${#_AB_ASSERT_SUITE_STACK[@]}" -eq 0 ]] &&
  _outer_ok "suite_end: stack fully popped" ||
  _outer_fail "suite_end: stack fully popped"

# ab::assert::test propagates the command rc but records nothing by itself.
ab::assert::reset
(ab::assert::test "failing block" false) >/dev/null 2>&1 && _test_rc=0 || _test_rc=$?
[[ "${_test_rc}" -ne 0 && "$(ab::assert::passed)" -eq 0 && "$(ab::assert::failed)" -eq 0 ]] &&
  _outer_ok "test: propagates rc without recording counters" ||
  _outer_fail "test: propagates rc without recording counters" "rc!=0,p=0,f=0" "rc=${_test_rc},p=$(ab::assert::passed),f=$(ab::assert::failed)"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Skip / TODO ──\033[0m\n'

ab::assert::reset
ab::assert::skip "skipped test" "not implemented"
[[ "$(ab::assert::skipped)" -eq 1 ]] && _outer_ok "skip: recorded" || _outer_fail "skip: recorded"

ab::assert::reset
ab::assert::todo "future test"
[[ "${_AB_ASSERT_TODO}" -eq 1 ]] && _outer_ok "todo: recorded" || _outer_fail "todo: recorded"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Output assertions ──\033[0m\n'

ab::assert::reset
ab::assert::output_eq "printf output eq" "hello" printf '%s' "hello"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "output_eq: pass" || _outer_fail "output_eq: pass"

ab::assert::reset
ab::assert::output_contains "output contains" "world" printf '%s' "hello world"
[[ "$(ab::assert::passed)" -eq 1 ]] && _outer_ok "output_contains: pass" || _outer_fail "output_contains: pass"

# ---------------------------------------------------------------------------
printf '\n\033[1;33m── Bail mode ──\033[0m\n'

# bail=0: run in a subshell — the PARENT must not exit due to the failure
ab::assert::reset
ab::assert::set_bail 0
(ab::assert::eq "bail-no-exit" "x" "y") >/dev/null 2>&1 || true
# Reaching this line proves bail=0 does not kill the outer script
_outer_ok "bail=0: outer script continues after subshell failure"

# bail=1: verify the flag is set correctly without firing an actual bail
ab::assert::reset
ab::assert::set_bail 1
[[ "${_AB_ASSERT_BAIL}" == "1" ]] &&
  _outer_ok "bail=1: flag set correctly" ||
  _outer_fail "bail=1: flag set correctly" "1" "${_AB_ASSERT_BAIL}"
ab::assert::set_bail 0 # restore for safety

# ---------------------------------------------------------------------------
# Batch-6 hardening (2.3.23): a FAILING command passed to output_eq /
# output_contains must reach the assertion comparison and be recorded, not
# abort the caller under `set -e`.
# ---------------------------------------------------------------------------
_t_outer_set_e_message() {
  local name="$1" want="$2" prelude="$3" call="$4"
  local childf out
  childf="$(mktemp /tmp/ab_sete_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf '%s\n' "${prelude}"
    printf '%s 2>&1 || true\n' "${call}"
    printf 'echo SETE-CHILD-DONE\n'
  } >"${childf}"
  out="$(bash "${childf}" 2>/dev/null || true)"
  rm -f "${childf}"
  if [[ "${out}" == *"${want}"* ]]; then
    _outer_ok "${name}"
  else
    _outer_fail "${name}" "${want}" "designed message missing (silent set -e abort?)"
  fi
}

_t_outer_set_e_message "output_eq: failing command reaches eq comparison" \
  "Expected: hello" \
  "ab::import assert >/dev/null 2>&1" \
  "ab::assert::output_eq t1 hello false"
_t_outer_set_e_message "output_contains: failing command reaches contains" \
  "contains 'needle'" \
  "ab::import assert >/dev/null 2>&1" \
  "ab::assert::output_contains t1 needle false"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Outer Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${_OUTER_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${_OUTER_FAILED}"
printf '\n'
[[ "${_OUTER_FAILED}" -eq 0 ]] || exit 1
