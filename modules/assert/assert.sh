#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: assert — Testing & Assertion Framework
# =============================================================================
# A complete testing framework for shell scripts. Features:
#   - Rich assertion library (eq, ne, contains, matches, gt, lt, etc.)
#   - Test suite management (begin, end, nested suites)
#   - TAP (Test Anything Protocol) output support
#   - bail-on-failure mode
#   - Skip and TODO markers
#   - JUnit-compatible report (via tap_report)
# =============================================================================

[[ -n "${_AB_MOD_ASSERT_LOADED:-}" ]] && return 0
readonly _AB_MOD_ASSERT_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
_AB_ASSERT_PASSED=0
_AB_ASSERT_FAILED=0
_AB_ASSERT_SKIPPED=0
_AB_ASSERT_TODO=0
_AB_ASSERT_TEST_NUM=0
_AB_ASSERT_BAIL=0
_AB_ASSERT_VERBOSE=0
_AB_ASSERT_SUITE_NAME=""
_AB_ASSERT_SUITE_DEPTH=0
declare -ga _AB_ASSERT_FAILURES=()
declare -ga _AB_ASSERT_SUITE_STACK=()

# ANSI
_ASSERT_OK="\033[0;32m"
_ASSERT_FAIL="\033[0;31m"
_ASSERT_SKIP="\033[0;33m"
_ASSERT_GRAY="\033[0;90m"
_ASSERT_BOLD="\033[1m"
_ASSERT_RESET="\033[0m"

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ab::assert::set_bail() { _AB_ASSERT_BAIL="${1:-1}"; }
ab::assert::set_verbose() { _AB_ASSERT_VERBOSE="${1:-1}"; }
ab::assert::passed() { printf '%d' "${_AB_ASSERT_PASSED}"; }
ab::assert::failed() { printf '%d' "${_AB_ASSERT_FAILED}"; }
ab::assert::skipped() { printf '%d' "${_AB_ASSERT_SKIPPED}"; }

# ---------------------------------------------------------------------------
# Internal: record a pass or fail
# ---------------------------------------------------------------------------
_ab_assert_pass() {
  local name="$1"
  _AB_ASSERT_PASSED=$((_AB_ASSERT_PASSED + 1))
  _AB_ASSERT_TEST_NUM=$((_AB_ASSERT_TEST_NUM + 1))
  if [[ "${_AB_ASSERT_VERBOSE}" == "1" ]]; then
    printf '%b  ✔ PASS%b  %s\n' "${_ASSERT_OK}" "${_ASSERT_RESET}" "${name}"
  fi
}

_ab_assert_fail() {
  local name="$1" expected="${2:-}" actual="${3:-}" detail="${4:-}"
  _AB_ASSERT_FAILED=$((_AB_ASSERT_FAILED + 1))
  _AB_ASSERT_TEST_NUM=$((_AB_ASSERT_TEST_NUM + 1))
  _AB_ASSERT_FAILURES+=("${_AB_ASSERT_TEST_NUM}: ${name}")
  printf '%b  ✖ FAIL%b  %s\n' "${_ASSERT_FAIL}" "${_ASSERT_RESET}" "${name}"
  if [[ -n "${expected}" ]]; then
    printf '%b         Expected: %s%b\n' "${_ASSERT_GRAY}" "${expected}" "${_ASSERT_RESET}"
  fi
  if [[ -n "${actual}" ]]; then
    printf '%b         Got:      %s%b\n' "${_ASSERT_GRAY}" "${actual}" "${_ASSERT_RESET}"
  fi
  if [[ -n "${detail}" ]]; then
    printf '%b         Detail:   %s%b\n' "${_ASSERT_GRAY}" "${detail}" "${_ASSERT_RESET}"
  fi
  if [[ "${_AB_ASSERT_BAIL}" == "1" ]]; then
    ab::assert::report >&2
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# Core assertions
# ---------------------------------------------------------------------------

ab::assert::eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "${expected}" "${actual}"
    return 1
  fi
}

ab::assert::ne() {
  local name="$1" expected="$2" actual="$3"
  if [[ "${expected}" != "${actual}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "not '${expected}'" "${actual}"
    return 1
  fi
}

ab::assert::true() {
  local name="$1"
  shift
  if "$@" 2>/dev/null; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "true (exit 0)" "false (exit non-0)" "$*"
    return 1
  fi
}

ab::assert::false() {
  local name="$1"
  shift
  if ! "$@" 2>/dev/null; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "false (exit non-0)" "true (exit 0)" "$*"
    return 1
  fi
}

ab::assert::null() {
  local name="$1" val="$2"
  if [[ -z "${val}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "(empty)" "${val}"
    return 1
  fi
}

ab::assert::not_null() {
  local name="$1" val="$2"
  if [[ -n "${val}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "(non-empty)" "(empty)"
    return 1
  fi
}

ab::assert::empty() { ab::assert::null "$@"; }
ab::assert::not_empty() { ab::assert::not_null "$@"; }

ab::assert::contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "contains '${needle}'" "'${haystack}'"
    return 1
  fi
}

ab::assert::not_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "does not contain '${needle}'" "'${haystack}'"
    return 1
  fi
}

ab::assert::matches() {
  local name="$1" str="$2" pattern="$3"
  if [[ "${str}" =~ ${pattern} ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "matches /${pattern}/" "'${str}'"
    return 1
  fi
}

ab::assert::not_matches() {
  local name="$1" str="$2" pattern="$3"
  if [[ ! "${str}" =~ ${pattern} ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "does not match /${pattern}/" "'${str}'"
    return 1
  fi
}

ab::assert::gt() {
  local name="$1" a="$2" b="$3"
  if ((a > b)); then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "${a} > ${b}" "${a} <= ${b}"
    return 1
  fi
}

ab::assert::lt() {
  local name="$1" a="$2" b="$3"
  if ((a < b)); then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "${a} < ${b}" "${a} >= ${b}"
    return 1
  fi
}

ab::assert::gte() {
  local name="$1" a="$2" b="$3"
  if ((a >= b)); then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "${a} >= ${b}" "${a} < ${b}"
    return 1
  fi
}

ab::assert::lte() {
  local name="$1" a="$2" b="$3"
  if ((a <= b)); then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "${a} <= ${b}" "${a} > ${b}"
    return 1
  fi
}

# ---------------------------------------------------------------------------
# File/command assertions
# ---------------------------------------------------------------------------

ab::assert::file_exists() {
  local name="$1" path="$2"
  if [[ -f "${path}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "file exists: ${path}" "file not found"
    return 1
  fi
}

ab::assert::dir_exists() {
  local name="$1" path="$2"
  if [[ -d "${path}" ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "dir exists: ${path}" "dir not found"
    return 1
  fi
}

ab::assert::cmd_exists() {
  local name="$1" cmd="$2"
  if command -v "${cmd}" &>/dev/null; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "command exists: ${cmd}" "not found in PATH"
    return 1
  fi
}

ab::assert::exits_ok() {
  local name="$1"
  shift
  local rc=0
  "$@" &>/dev/null || rc=$?
  if [[ "${rc}" -eq 0 ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "exit 0" "exit ${rc}" "$*"
    return 1
  fi
}

ab::assert::exits_fail() {
  local name="$1"
  shift
  local rc=0
  "$@" &>/dev/null || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    _ab_assert_pass "${name}"
  else
    _ab_assert_fail "${name}" "exit non-0" "exit 0" "$*"
    return 1
  fi
}

ab::assert::output_eq() {
  local name="$1" expected="$2"
  shift 2
  local actual
  # `|| true`: a FAILING command under test must reach the comparison and be
  # recorded as a failed assertion, not abort the caller under `set -e`
  # (batch-6 canary: `ab::assert::output_eq t1 hello false` killed the shell).
  actual="$("$@" 2>/dev/null)" || true
  ab::assert::eq "${name}" "${expected}" "${actual}"
}

ab::assert::output_contains() {
  local name="$1" needle="$2"
  shift 2
  local actual
  # `|| true`: same failing-command contract as output_eq above.
  actual="$("$@" 2>/dev/null)" || true
  ab::assert::contains "${name}" "${actual}" "${needle}"
}

# ---------------------------------------------------------------------------
# Suite management
# ---------------------------------------------------------------------------

ab::assert::suite_begin() {
  local name="$1"
  _AB_ASSERT_SUITE_STACK+=("${name}")
  _AB_ASSERT_SUITE_DEPTH=$((${#_AB_ASSERT_SUITE_STACK[@]}))
  local indent=""
  local i
  for ((i = 1; i < _AB_ASSERT_SUITE_DEPTH; i++)); do indent+="  "; done
  # The color constants hold literal \033 text — they must go through %b
  # (escape interpreter), not %s (which would print the raw backslash text).
  printf '\n%b%b%s%b%b\n' "${indent}" "${_ASSERT_BOLD}" "${name}" "${_ASSERT_RESET}" ""
}

ab::assert::suite_end() {
  local depth="${#_AB_ASSERT_SUITE_STACK[@]}"
  if ((depth > 0)); then
    unset '_AB_ASSERT_SUITE_STACK[$((depth-1))]'
    _AB_ASSERT_SUITE_STACK=("${_AB_ASSERT_SUITE_STACK[@]}")
  fi
  _AB_ASSERT_SUITE_DEPTH=$((${#_AB_ASSERT_SUITE_STACK[@]}))
}

# ---------------------------------------------------------------------------
# Named test block
# ab::assert::test "name" -- cmd1; cmd2; ...
# ---------------------------------------------------------------------------
ab::assert::test() {
  local name="$1"
  shift
  if [[ "${_AB_ASSERT_VERBOSE}" == "1" ]]; then
    printf '%b  ▶ %s%b\n' "${_ASSERT_GRAY}" "${name}" "${_ASSERT_RESET}"
  fi
  local rc=0
  "$@" || rc=$?
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Skip and TODO markers
# ---------------------------------------------------------------------------

ab::assert::skip() {
  local name="$1" reason="${2:-no reason given}"
  _AB_ASSERT_SKIPPED=$((_AB_ASSERT_SKIPPED + 1))
  _AB_ASSERT_TEST_NUM=$((_AB_ASSERT_TEST_NUM + 1))
  printf '%b  ○ SKIP%b  %s %b(%s)%b\n' \
    "${_ASSERT_SKIP}" "${_ASSERT_RESET}" "${name}" "${_ASSERT_GRAY}" "${reason}" "${_ASSERT_RESET}"
}

ab::assert::todo() {
  local name="$1"
  _AB_ASSERT_TODO=$((_AB_ASSERT_TODO + 1))
  _AB_ASSERT_TEST_NUM=$((_AB_ASSERT_TEST_NUM + 1))
  printf '%b  ◌ TODO%b  %s\n' "${_ASSERT_SKIP}" "${_ASSERT_RESET}" "${name}"
}

# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------

ab::assert::report() {
  printf '\n%b══ Test Results ══%b\n' "${_ASSERT_BOLD}" "${_ASSERT_RESET}"
  printf '  %bPassed:  %d%b\n' "${_ASSERT_OK}" "${_AB_ASSERT_PASSED}" "${_ASSERT_RESET}"
  printf '  %bFailed:  %d%b\n' "${_ASSERT_FAIL}" "${_AB_ASSERT_FAILED}" "${_ASSERT_RESET}"
  printf '  %bSkipped: %d%b\n' "${_ASSERT_SKIP}" "${_AB_ASSERT_SKIPPED}" "${_ASSERT_RESET}"
  [[ "${_AB_ASSERT_TODO}" -gt 0 ]] &&
    printf '  %bTODO:    %d%b\n' "${_ASSERT_GRAY}" "${_AB_ASSERT_TODO}" "${_ASSERT_RESET}"
  if ((${#_AB_ASSERT_FAILURES[@]} > 0)); then
    printf '\n  %bFailed tests:%b\n' "${_ASSERT_FAIL}" "${_ASSERT_RESET}"
    local f
    for f in "${_AB_ASSERT_FAILURES[@]}"; do
      printf '    %b✖ %s%b\n' "${_ASSERT_FAIL}" "${f}" "${_ASSERT_RESET}"
    done
  fi
  printf '\n'
  return "${_AB_ASSERT_FAILED}"
}

ab::assert::tap_report() {
  printf 'TAP version 13\n'
  printf '1..%d\n' "${_AB_ASSERT_TEST_NUM}"
  printf '# passed: %d\n' "${_AB_ASSERT_PASSED}"
  printf '# failed: %d\n' "${_AB_ASSERT_FAILED}"
  printf '# skipped: %d\n' "${_AB_ASSERT_SKIPPED}"
}

ab::assert::reset() {
  _AB_ASSERT_PASSED=0
  _AB_ASSERT_FAILED=0
  _AB_ASSERT_SKIPPED=0
  _AB_ASSERT_TODO=0
  _AB_ASSERT_TEST_NUM=0
  _AB_ASSERT_FAILURES=()
  _AB_ASSERT_SUITE_STACK=()
  _AB_ASSERT_SUITE_DEPTH=0
}
