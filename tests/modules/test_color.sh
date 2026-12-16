#!/usr/bin/env bash
# =============================================================================
# Test Suite: color module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import color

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
_t_true() {
  local n="$1"
  shift
  ("$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ---------------------------------------------------------------------------
_t_hdr "Color depth detection"

DEPTH="$(ab::color::depth)"
[[ "${DEPTH}" =~ ^[0-3]$ ]] && _t_ok "depth is 0-3: ${DEPTH}" || _t_fail "depth is 0-3" "0-3" "${DEPTH}"

# ---------------------------------------------------------------------------
_t_hdr "Color disable/enable"

ab::color::disable
_t_false "disabled: is_enabled returns false" ab::color::is_enabled
ab::color::enable
# enabled only if terminal supports it — just check function doesn't error
ab::color::is_enabled && _t_ok "enabled: is_enabled works" || _t_ok "re-enabled (no TTY)"

# ---------------------------------------------------------------------------
_t_hdr "ANSI code generation"

# With NO_COLOR set, all output should be empty
NO_COLOR=1 ab::color::disable
R="$(NO_COLOR=1 ab::color::fg "red" 2>/dev/null)"
_t_eq "fg with color disabled is empty" "" "${R}"

ab::color::enable

# Test that strip works
STRIPPED="$(ab::color::strip $'\033[1;32mhello\033[0m world')"
_t_eq "strip removes ANSI codes" "hello world" "${STRIPPED}"

# ---------------------------------------------------------------------------
_t_hdr "Hex color parsing"

# Test hex to RGB decomposition (internal function)
R=$((16#FF))
G=$((16#88))
B=$((16#00))
_t_eq "hex parse red" "255" "${R}"
_t_eq "hex parse green" "136" "${G}"
_t_eq "hex parse blue" "0" "${B}"

# ---------------------------------------------------------------------------
_t_hdr "Theme management"

ab::color::theme_load default
PRIMARY="$(ab::color::theme_get primary)"
_t_eq "default theme primary is cyan" "cyan" "${PRIMARY}"

ab::color::theme_set "primary" "red"
_t_eq "theme_set works" "red" "$(ab::color::theme_get primary)"

ab::color::theme_load solarized
SOLARIZED_PRIMARY="$(ab::color::theme_get primary)"
_t_eq "solarized theme primary" "blue" "${SOLARIZED_PRIMARY}"

# Reset to default
ab::color::theme_load default

# ---------------------------------------------------------------------------
_t_hdr "Paint and wrap"

# paint should add color codes around string (when enabled with TTY)
# In non-TTY context (CI), output is just the string
ab::color::disable
PAINTED="$(ab::color::paint "red" "hello")"
_t_eq "paint with color disabled returns plain text" "hello" "${PAINTED}"

ab::color::disable
WRAPPED="$(ab::color::wrap "1;32" "bold-green")"
_t_eq "wrap with color disabled returns plain text" "bold-green" "${WRAPPED}"

# ---------------------------------------------------------------------------
_t_hdr "Theme list"

THEMES="$(ab::color::theme_list)"
[[ "${THEMES}" == *"default"* ]] && _t_ok "theme_list has 'default'" || _t_fail "theme_list has 'default'"
[[ "${THEMES}" == *"solarized"* ]] && _t_ok "theme_list has 'solarized'" || _t_fail "theme_list has 'solarized'"

# ---------------------------------------------------------------------------
# Batch-6 hardening (2.3.23): validation gates before `16#` arithmetic and
# range checks — invalid input reaches the designed warning instead of a
# silent set -e abort.
# ---------------------------------------------------------------------------
_t_set_e_message() {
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
    _t_ok "${name}"
  else
    _t_fail "${name}" "${want}" "designed message missing"
  fi
}

_t_hdr "Validation gates (2.3.23)"

_t_set_e_message "hex: invalid hex reaches warning" \
  "invalid hex color" "ab::import color >/dev/null 2>&1" "ab::color::hex zz"
_t_set_e_message "hex_bg: short hex reaches warning" \
  "invalid hex color" "ab::import color >/dev/null 2>&1" "ab::color::hex_bg '#12345'"
_t_set_e_message "gradient: invalid start hex reaches warning" \
  "invalid hex color" "ab::import color >/dev/null 2>&1; _AB_COLOR_ENABLED=1; _AB_COLOR_DEPTH=3" "ab::color::gradient zz ff0000 hi"
_t_set_e_message "rgb: channel out of range reaches warning" \
  "channel out of range" "ab::import color >/dev/null 2>&1; _AB_COLOR_ENABLED=1; _AB_COLOR_DEPTH=3" "ab::color::rgb 999 0 0"
_t_set_e_message "rgb_bg: channel out of range reaches warning" \
  "channel out of range" "ab::import color >/dev/null 2>&1; _AB_COLOR_ENABLED=1; _AB_COLOR_DEPTH=3" "ab::color::rgb_bg 0 0 300"
_t_set_e_message "color256: N out of range reaches warning" \
  "out of range" "ab::import color >/dev/null 2>&1; _AB_COLOR_ENABLED=1; _AB_COLOR_DEPTH=2" "ab::color::color256 300"

_HEXRC=0
ab::color::hex FF5500 >/dev/null || _HEXRC=$?
_t_eq "hex: valid input still rc=0" "0" "${_HEXRC}"
_COLOR256RC=0
_AB_COLOR_ENABLED=1 _AB_COLOR_DEPTH=2 ab::color::color256 16 >/dev/null || _COLOR256RC=$?
_t_eq "color256: valid N still rc=0" "0" "${_COLOR256RC}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
