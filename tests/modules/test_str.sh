#!/usr/bin/env bash
# =============================================================================
# Test Suite: str module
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
  ("$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Load runtime + str module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import str

# ---------------------------------------------------------------------------
_t_hdr "Trimming"

_t_eq "trim: leading+trailing" "hello" "$(ab::str::trim "  hello  ")"
_t_eq "trim: leading only" "hello  " "$(ab::str::ltrim "  hello  ")"
_t_eq "trim: trailing only" "  hello" "$(ab::str::rtrim "  hello  ")"
_t_eq "trim: tabs" "hello" "$(ab::str::trim $'\t\thello\t\t')"
_t_eq "trim: empty string" "" "$(ab::str::trim "")"
_t_eq "trim: already trimmed" "hello" "$(ab::str::trim "hello")"

# ---------------------------------------------------------------------------
_t_hdr "Case Conversion"

_t_eq "upper" "HELLO WORLD" "$(ab::str::upper "hello world")"
_t_eq "lower" "hello world" "$(ab::str::lower "HELLO WORLD")"
_t_eq "title" "Hello World" "$(ab::str::title "hello world")"
_t_eq "upper: already up" "HELLO" "$(ab::str::upper "HELLO")"
_t_eq "lower: already low" "hello" "$(ab::str::lower "hello")"
_t_eq "title: single word" "Hello" "$(ab::str::title "hello")"

# ---------------------------------------------------------------------------
_t_hdr "Measurement"

_t_eq "len: normal" "5" "$(ab::str::len "hello")"
_t_eq "len: empty" "0" "$(ab::str::len "")"
_t_eq "len: spaces" "3" "$(ab::str::len "   ")"
_t_eq "count: occurrences" "3" "$(ab::str::count "abcabcabc" "a")"
_t_eq "count: zero" "0" "$(ab::str::count "hello" "x")"

# ---------------------------------------------------------------------------
_t_hdr "Search"

_t_true "contains: true" ab::str::contains "hello world" "world"
_t_false "contains: false" ab::str::contains "hello world" "xyz"
_t_true "starts_with: true" ab::str::starts_with "hello" "hel"
_t_false "starts_with: false" ab::str::starts_with "hello" "world"
_t_true "ends_with: true" ab::str::ends_with "hello" "llo"
_t_false "ends_with: false" ab::str::ends_with "hello" "hel"
_t_eq "index_of: found" "6" "$(ab::str::index_of "hello world" "world")"
_t_eq "index_of: not found" "-1" "$(ab::str::index_of "hello world" "xyz")"
_t_eq "index_of: at start" "0" "$(ab::str::index_of "hello" "hello")"

# ---------------------------------------------------------------------------
_t_hdr "Transformation"

_t_eq "replace: first" "hXllo" "$(ab::str::replace "hello" "e" "X")"
_t_eq "replace_all" "heXXo" "$(ab::str::replace_all "hello" "l" "X")"
_t_eq "reverse" "olleh" "$(ab::str::reverse "hello")"
_t_eq "reverse: empty" "" "$(ab::str::reverse "")"
_t_eq "substr: with length" "ell" "$(ab::str::substr "hello" 1 3)"
_t_eq "substr: no length" "ello" "$(ab::str::substr "hello" 1)"
_t_eq "slug: spaces" "hello-world" "$(ab::str::slug "hello world")"
_t_eq "slug: uppercase" "hello-world" "$(ab::str::slug "Hello World")"
_t_eq "truncate: long" "hel..." "$(ab::str::truncate "hello world" 6 "...")"
_t_eq "truncate: short" "hi" "$(ab::str::truncate "hi" 10)"
_t_eq "repeat" "aaa" "$(ab::str::repeat "a" 3)"
_t_eq "normalize_ws" "hello world" "$(ab::str::normalize_ws "  hello   world  ")"

# ---------------------------------------------------------------------------
_t_hdr "Padding"

_t_eq "pad_left: width 8" "   hello" "$(ab::str::pad_left "hello" 8)"
_t_eq "pad_right: width 8" "hello   " "$(ab::str::pad_right "hello" 8)"
_t_eq "pad_center: width 9" "  hello  " "$(ab::str::pad_center "hello" 9)"
_t_eq "pad_left: custom char" "---hello" "$(ab::str::pad_left "hello" 8 "-")"
_t_eq "pad_right: no-op" "hello" "$(ab::str::pad_right "hello" 3)"

# ---------------------------------------------------------------------------
_t_hdr "Validation"

_t_true "is_empty: empty" ab::str::is_empty ""
_t_false "is_empty: not empty" ab::str::is_empty "hello"
_t_true "is_numeric: int" ab::str::is_numeric "42"
_t_true "is_numeric: float" ab::str::is_numeric "3.14"
_t_true "is_numeric: neg" ab::str::is_numeric "-7"
_t_false "is_numeric: alpha" ab::str::is_numeric "abc"
_t_true "is_alpha: true" ab::str::is_alpha "hello"
_t_false "is_alpha: numbers" ab::str::is_alpha "hello123"

# ---------------------------------------------------------------------------
_t_hdr "Template"

NAME="World"
_t_eq "template: env var" "Hello World!" "$(ab::str::template "Hello {{NAME}}!")"
_t_eq "template: inline kv" "Hello Alice!" "$(ab::str::template "Hello {{NAME}}!" NAME="Alice")"
_t_eq "template: missing var" "Hello !" "$(ab::str::template "Hello {{UNDEFINED_VAR_XYZ}}!")"

# ---------------------------------------------------------------------------
_t_hdr "Join"

_t_eq "join: 3 args" "a,b,c" "$(ab::str::join "," "a" "b" "c")"
_t_eq "join: single" "a" "$(ab::str::join "," "a")"
_t_eq "join: custom delim" "a|b|c" "$(ab::str::join "|" "a" "b" "c")"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
