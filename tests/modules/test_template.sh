#!/usr/bin/env bash
# =============================================================================
# Test Suite: template module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import template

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

# ---------------------------------------------------------------------------
_t_hdr "Basic variable substitution"

ab::template::clear_vars
ab::template::set_var "NAME" "Alice"
ab::template::set_var "GREETING" "Hello"

R="$(ab::template::render "{{GREETING}}, {{NAME}}!")"
_t_eq "basic var substitution" "Hello, Alice!" "${R}"

R="$(ab::template::render "{{ NAME }}")"
_t_eq "var with spaces" "Alice" "${R}"

R="$(ab::template::render "{{UNDEFINED_XYZ_ABC}}")"
_t_eq "undefined var is empty" "" "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Filters"

ab::template::clear_vars
ab::template::set_var "NAME" "alice"

R="$(ab::template::render "{{NAME|upper}}")"
_t_eq "filter: upper" "ALICE" "${R}"

R="$(ab::template::render "{{NAME|length}}")"
_t_eq "filter: length" "5" "${R}"

ab::template::set_var "TEXT" "  trimmed  "
R="$(ab::template::render "{{TEXT|trim}}")"
_t_eq "filter: trim" "trimmed" "${R}"

ab::template::set_var "SLUG_INPUT" "Hello World!"
R="$(ab::template::render "{{SLUG_INPUT|slug}}")"
_t_eq "filter: slug" "hello-world" "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Default values"

ab::template::clear_vars
R="$(ab::template::render "{{MISSING_VAR|my_default}}")"
_t_eq "default value used when var missing" "my_default" "${R}"

ab::template::set_var "PRESENT" "actual"
R="$(ab::template::render "{{PRESENT|my_default}}")"
_t_eq "actual value used when var present" "actual" "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Partials"

ab::template::register_partial "greeting" "Hello, {{USER}}!"
ab::template::set_var "USER" "Bob"
R="$(ab::template::render "{{> greeting}}")"
_t_eq "partial renders correctly" "Hello, Bob!" "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Escape helpers"

R="$(ab::template::escape_html "<script>alert('xss')</script>")"
_t_eq "escape_html: angle brackets" "&lt;script&gt;alert(&#39;xss&#39;)&lt;/script&gt;" "${R}"

R="$(ab::template::escape_html "a & b")"
_t_eq "escape_html: ampersand" "a &amp; b" "${R}"

R="$(ab::template::escape_html 'say "hi"')"
_t_eq "escape_html: quotes" 'say &quot;hi&quot;' "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Context stack"

ab::template::clear_vars
ab::template::set_var "X" "outer"

ab::template::push_context
ab::template::set_var "X" "inner"
R="$(ab::template::render "{{X}}")"
_t_eq "inner context: X=inner" "inner" "${R}"
ab::template::pop_context

R="$(ab::template::render "{{X}}")"
_t_eq "after pop: X=outer" "outer" "${R}"

# ---------------------------------------------------------------------------
_t_hdr "Render from environment"

export _TPLTEST_MSG="hello from env"
ab::template::clear_vars
ab::template::from_env "_TPLTEST_"
R="$(ab::template::render "{{MSG}}")"
_t_eq "from_env with prefix" "hello from env" "${R}"
unset _TPLTEST_MSG

# ---------------------------------------------------------------------------
_t_hdr "File rendering"

TMPDIR_TPL="$(mktemp -d)"
TPL_FILE="${TMPDIR_TPL}/test.tpl"
printf 'Hello, {{NAME}}! Version {{VERSION}}.' >"${TPL_FILE}"

ab::template::clear_vars
ab::template::set_var "NAME" "World"
ab::template::set_var "VERSION" "2.1.0"

R="$(ab::template::render_file "${TPL_FILE}")"
_t_eq "render_file works" "Hello, World! Version 2.1.0." "${R}"

OUT_FILE="${TMPDIR_TPL}/output.txt"
ab::template::render_to_file "${TPL_FILE}" "${OUT_FILE}"
R="$(cat "${OUT_FILE}")"
_t_eq "render_to_file writes output" "Hello, World! Version 2.1.0." "${R}"

rm -rf "${TMPDIR_TPL}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
