#!/usr/bin/env bash
# =============================================================================
# Test Suite: cli module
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
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_is_nonempty() { test -n "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import cli

# ---------------------------------------------------------------------------
_t_hdr "init"

ab::cli::init "myapp" "1.0.0" "A test application"
_t_ok "init: does not error"

# ---------------------------------------------------------------------------
_t_hdr "add_flag / has_flag / get_flag"
# Signature: ab::cli::add_flag NAME SHORT_WITH_DASH LONG_WITH_DASHES DESCRIPTION

ab::cli::init "testflags" "1.0.0" "Flag test app"
# Note: init registers version (-v) and help (-h) as built-ins.
# Use different short flags to avoid conflicts.
ab::cli::add_flag "verbose" "-V" "--verbose" "Enable verbose output"
ab::cli::add_flag "debug" "-d" "--debug" "Enable debug mode"

# Parse with both flags active (long form)
ab::cli::parse "--verbose" "--debug" 2>/dev/null

_t_true "has_flag: verbose set" ab::cli::has_flag "verbose"
_t_true "has_flag: debug set" ab::cli::has_flag "debug"
_t_false "has_flag: unset flag" ab::cli::has_flag "nonexistent_flag_xyz"

_t_eq "get_flag: verbose=1" "1" "$(ab::cli::get_flag "verbose" 2>/dev/null)"
_t_eq "get_flag: debug=1" "1" "$(ab::cli::get_flag "debug" 2>/dev/null)"

# Parse without flags — should reset to defaults
ab::cli::parse 2>/dev/null

_t_false "has_flag: reset after parse" ab::cli::has_flag "verbose"

# Short flag test (using -V for verbose, not conflicting with built-in -v)
ab::cli::parse "-V" 2>/dev/null
_t_true "has_flag: short -V works" ab::cli::has_flag "verbose"

# ---------------------------------------------------------------------------
_t_hdr "add_option / get_option"
# Signature: ab::cli::add_option NAME SHORT LONG DEFAULT DESCRIPTION

ab::cli::init "testopts" "1.0.0" "Option test app"
ab::cli::add_option "output" "-o" "--output" "default.txt" "Output file"
ab::cli::add_option "format" "-f" "--format" "json" "Output format"

ab::cli::parse "--output" "result.txt" 2>/dev/null
_t_eq "get_option: explicit value" "result.txt" "$(ab::cli::get_option "output" 2>/dev/null)"
_t_eq "get_option: default value" "json" "$(ab::cli::get_option "format" 2>/dev/null)"

# With = syntax
ab::cli::parse "--output=other.txt" 2>/dev/null
_t_eq "get_option: = syntax" "other.txt" "$(ab::cli::get_option "output" 2>/dev/null)"

# ---------------------------------------------------------------------------
_t_hdr "positional args / get_arg"

ab::cli::init "testargs" "1.0.0" "Arg test app"
ab::cli::parse "file1.txt" "file2.txt" 2>/dev/null

# get_arg takes index (0-based)
ARG0="$(ab::cli::get_arg 0 2>/dev/null)"
ARG1="$(ab::cli::get_arg 1 2>/dev/null)"
_t_eq "get_arg: index 0" "file1.txt" "${ARG0}"
_t_eq "get_arg: index 1" "file2.txt" "${ARG1}"

# ---------------------------------------------------------------------------
_t_hdr "add_command / get_command"

ab::cli::init "testcmds" "1.0.0" "Commands test app"
ab::cli::add_command "build" "_handler_build" "Build the project"
ab::cli::add_command "deploy" "_handler_deploy" "Deploy to server"
ab::cli::add_command "test" "_handler_test" "Run tests"

ab::cli::parse "build" "--verbose" 2>/dev/null

CMD="$(ab::cli::get_command 2>/dev/null)"
_t_eq "get_command: parses subcommand" "build" "${CMD}"

# ---------------------------------------------------------------------------
_t_hdr "help / usage / version output"

ab::cli::init "testapp" "2.5.0" "Test description"
ab::cli::add_flag "-q" "-q" "--quiet" "Suppress output"
ab::cli::add_option "config" "-c" "--config" "/etc/app.conf" "Config file"
ab::cli::add_command "start" "_handler_start" "Start the service"

HELP_OUT="$(ab::cli::help 2>/dev/null)"
_t_true "help: non-empty" _is_nonempty "${HELP_OUT}"
# Bash-native substring checks (no pipeline): the old `printf | grep -q` form
# fed grep the PASS banner instead of the variable and risked SIGPIPE deaths
# under set -e -o pipefail.
[[ "${HELP_OUT,,}" == *"testapp"* ]] && _t_ok "help: contains app name" || _t_fail "help: contains app name" "contains 'testapp'" "not found in: ${HELP_OUT:0:60}"

VER_OUT="$(ab::cli::version 2>/dev/null)"
[[ "${VER_OUT}" == *"2.5.0"* ]] && _t_ok "version: contains version" || _t_fail "version: contains version" "contains '2.5.0'" "not found in: ${VER_OUT:0:60}"

USAGE_OUT="$(ab::cli::usage 2>/dev/null)"
_t_true "usage: non-empty" _is_nonempty "${USAGE_OUT}"

# ---------------------------------------------------------------------------
_t_hdr "error helper"

ERR_OUT="$(ab::cli::error "something went wrong" 2>&1 || true)"
[[ "${ERR_OUT,,}" == *"went wrong"* ]] && _t_ok "error: contains message" || _t_fail "error: contains message" "contains 'went wrong'" "not found in: ${ERR_OUT:0:60}"

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): complete() with NO matching
# candidate must end rc=0 (empty COMPREPLY + rc=1 killed bare callers).
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/cli/cli.sh"
  COMP_WORDS=(ab "zzz"); COMP_CWORD=1
  ab::cli::complete || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "cli::complete: no match rc=0 (was rc=1)" || _t_fail "cli::complete: no match rc" "0" "${_bare_rc}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
