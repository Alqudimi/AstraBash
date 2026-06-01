#!/usr/bin/env bash
# =============================================================================
# Test Suite: semver module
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
  "$@" 2>/dev/null && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Load runtime + semver module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import semver

# ---------------------------------------------------------------------------
_t_hdr "valid / strip_prefix"

_t_true "valid: 1.2.3" ab::semver::valid "1.2.3"
_t_true "valid: 0.0.0" ab::semver::valid "0.0.0"
_t_true "valid: 10.20.30" ab::semver::valid "10.20.30"
_t_true "valid: with prerelease" ab::semver::valid "1.2.3-alpha.1"
_t_true "valid: with build" ab::semver::valid "1.2.3+build.20240101"
_t_true "valid: with pre+build" ab::semver::valid "1.2.3-rc.1+build.99"
_t_false "valid: missing patch" ab::semver::valid "1.2"
_t_false "valid: missing minor+patch" ab::semver::valid "1"
_t_false "valid: empty string" ab::semver::valid ""
_t_false "valid: non-numeric" ab::semver::valid "a.b.c"

_t_eq "strip_prefix: v-prefix" "1.2.3" "$(ab::semver::strip_prefix "v1.2.3")"
_t_eq "strip_prefix: V-prefix" "1.2.3" "$(ab::semver::strip_prefix "V1.2.3")"
_t_eq "strip_prefix: no prefix" "1.2.3" "$(ab::semver::strip_prefix "1.2.3")"

# ---------------------------------------------------------------------------
_t_hdr "parse / component extractors"

_t_eq "parse: core" "1 2 3  " "$(ab::semver::parse "1.2.3")"
_t_eq "parse: with pre" "1 2 3 alpha " "$(ab::semver::parse "1.2.3-alpha")"
_t_eq "parse: with pre+build" "1 2 3 rc.1 build.5" "$(ab::semver::parse "1.2.3-rc.1+build.5")"

_t_eq "major: 1.2.3" "1" "$(ab::semver::major "1.2.3")"
_t_eq "major: 10.0.0" "10" "$(ab::semver::major "10.0.0")"
_t_eq "minor: 1.2.3" "2" "$(ab::semver::minor "1.2.3")"
_t_eq "patch: 1.2.3" "3" "$(ab::semver::patch "1.2.3")"
_t_eq "prerelease: 1.2.3-alpha.1" "alpha.1" "$(ab::semver::prerelease "1.2.3-alpha.1")"
_t_eq "prerelease: none" "" "$(ab::semver::prerelease "1.2.3")"
_t_eq "build: with build" "build.20" "$(ab::semver::build "1.2.3+build.20")"
_t_eq "build: none" "" "$(ab::semver::build "1.2.3")"

# v-prefix on extractors
_t_eq "major: v-prefix handled" "2" "$(ab::semver::major "v2.3.4")"

# ---------------------------------------------------------------------------
_t_hdr "compare"

_t_eq "compare: equal" "0" "$(ab::semver::compare "1.2.3" "1.2.3")"
_t_eq "compare: major gt" "1" "$(ab::semver::compare "2.0.0" "1.9.9")"
_t_eq "compare: major lt" "-1" "$(ab::semver::compare "1.0.0" "2.0.0")"
_t_eq "compare: minor gt" "1" "$(ab::semver::compare "1.3.0" "1.2.9")"
_t_eq "compare: minor lt" "-1" "$(ab::semver::compare "1.2.0" "1.3.0")"
_t_eq "compare: patch gt" "1" "$(ab::semver::compare "1.2.4" "1.2.3")"
_t_eq "compare: patch lt" "-1" "$(ab::semver::compare "1.2.3" "1.2.4")"
_t_eq "compare: pre < release" "-1" "$(ab::semver::compare "1.0.0-alpha" "1.0.0")"
_t_eq "compare: release > pre" "1" "$(ab::semver::compare "1.0.0" "1.0.0-alpha")"
_t_eq "compare: alpha < beta (lex)" "-1" "$(ab::semver::compare "1.0.0-alpha" "1.0.0-beta")"
_t_eq "compare: pre numeric ids" "-1" "$(ab::semver::compare "1.0.0-alpha.1" "1.0.0-alpha.2")"

# ---------------------------------------------------------------------------
_t_hdr "eq / ne / gt / lt / gte / lte"

_t_true "eq: same version" ab::semver::eq "1.2.3" "1.2.3"
_t_false "eq: different" ab::semver::eq "1.2.3" "1.2.4"
_t_true "ne: different" ab::semver::ne "1.2.3" "1.2.4"
_t_false "ne: same" ab::semver::ne "1.0.0" "1.0.0"
_t_true "gt: 2.0.0 > 1.9.9" ab::semver::gt "2.0.0" "1.9.9"
_t_false "gt: 1.9.9 not > 2.0.0" ab::semver::gt "1.9.9" "2.0.0"
_t_false "gt: equal not >" ab::semver::gt "1.0.0" "1.0.0"
_t_true "lt: 1.0.0 < 2.0.0" ab::semver::lt "1.0.0" "2.0.0"
_t_false "lt: 2.0.0 not < 1.0.0" ab::semver::lt "2.0.0" "1.0.0"
_t_true "gte: greater passes" ab::semver::gte "2.0.0" "1.0.0"
_t_true "gte: equal passes" ab::semver::gte "1.0.0" "1.0.0"
_t_false "gte: less fails" ab::semver::gte "0.9.9" "1.0.0"
_t_true "lte: less passes" ab::semver::lte "0.9.9" "1.0.0"
_t_true "lte: equal passes" ab::semver::lte "1.0.0" "1.0.0"
_t_false "lte: greater fails" ab::semver::lte "2.0.0" "1.0.0"

# ---------------------------------------------------------------------------
_t_hdr "satisfies — range operators"

# Exact
_t_true "satisfies: =1.2.3 exact" ab::semver::satisfies "1.2.3" "=1.2.3"
_t_false "satisfies: =1.2.3 wrong" ab::semver::satisfies "1.2.4" "=1.2.3"

# Greater / less
_t_true "satisfies: >1.0.0 (1.0.1)" ab::semver::satisfies "1.0.1" ">1.0.0"
_t_false "satisfies: >1.0.0 (1.0.0 exact)" ab::semver::satisfies "1.0.0" ">1.0.0"
_t_true "satisfies: <2.0.0 (1.9.9)" ab::semver::satisfies "1.9.9" "<2.0.0"
_t_false "satisfies: <2.0.0 (2.0.0 exact)" ab::semver::satisfies "2.0.0" "<2.0.0"
_t_true "satisfies: >=2.0.0 (2.0.0)" ab::semver::satisfies "2.0.0" ">=2.0.0"
_t_true "satisfies: >=2.0.0 (3.0.0)" ab::semver::satisfies "3.0.0" ">=2.0.0"
_t_false "satisfies: >=2.0.0 (1.9.9)" ab::semver::satisfies "1.9.9" ">=2.0.0"
_t_true "satisfies: <=2.0.0 (1.0.0)" ab::semver::satisfies "1.0.0" "<=2.0.0"
_t_true "satisfies: <=2.0.0 (2.0.0)" ab::semver::satisfies "2.0.0" "<=2.0.0"
_t_false "satisfies: <=2.0.0 (2.0.1)" ab::semver::satisfies "2.0.1" "<=2.0.0"

# Caret (compatible)
_t_true "satisfies: ^1.0.0 (1.5.0)" ab::semver::satisfies "1.5.0" "^1.0.0"
_t_true "satisfies: ^1.0.0 (1.0.0 exact)" ab::semver::satisfies "1.0.0" "^1.0.0"
_t_false "satisfies: ^1.0.0 (2.0.0)" ab::semver::satisfies "2.0.0" "^1.0.0"
_t_false "satisfies: ^1.0.0 (0.9.9)" ab::semver::satisfies "0.9.9" "^1.0.0"

# Tilde (approximately)
_t_true "satisfies: ~1.2.0 (1.2.3)" ab::semver::satisfies "1.2.3" "~1.2.0"
_t_true "satisfies: ~1.2.0 (1.2.0 exact)" ab::semver::satisfies "1.2.0" "~1.2.0"
_t_false "satisfies: ~1.2.0 (1.3.0)" ab::semver::satisfies "1.3.0" "~1.2.0"
_t_false "satisfies: ~1.2.0 (1.1.9)" ab::semver::satisfies "1.1.9" "~1.2.0"

# Wildcard x
_t_true "satisfies: 1.2.x (1.2.5)" ab::semver::satisfies "1.2.5" "1.2.x"
_t_false "satisfies: 1.2.x (1.3.0)" ab::semver::satisfies "1.3.0" "1.2.x"
_t_true "satisfies: 1.x (1.99.0)" ab::semver::satisfies "1.99.0" "1.x"
_t_false "satisfies: 1.x (2.0.0)" ab::semver::satisfies "2.0.0" "1.x"

# Wildcard *
_t_true "satisfies: * (any version)" ab::semver::satisfies "99.99.99" "*"
_t_true "satisfies: * (0.0.1)" ab::semver::satisfies "0.0.1" "*"

# ---------------------------------------------------------------------------
_t_hdr "bump"

_t_eq "bump_major: 1.2.3 → 2.0.0" "2.0.0" "$(ab::semver::bump_major "1.2.3")"
_t_eq "bump_major: 0.9.9 → 1.0.0" "1.0.0" "$(ab::semver::bump_major "0.9.9")"
_t_eq "bump_minor: 1.2.3 → 1.3.0" "1.3.0" "$(ab::semver::bump_minor "1.2.3")"
_t_eq "bump_minor: 1.9.9 → 1.10.0" "1.10.0" "$(ab::semver::bump_minor "1.9.9")"
_t_eq "bump_patch: 1.2.3 → 1.2.4" "1.2.4" "$(ab::semver::bump_patch "1.2.3")"
_t_eq "bump_patch: 1.2.9 → 1.2.10" "1.2.10" "$(ab::semver::bump_patch "1.2.9")"
_t_eq "bump_major: v-prefix stripped" "2.0.0" "$(ab::semver::bump_major "v1.5.0")"

# pre-release bumping
_t_eq "bump_prerelease: no pre → alpha.1" "1.2.3-alpha.1" "$(ab::semver::bump_prerelease "1.2.3")"
_t_eq "bump_prerelease: existing pre" "1.2.3-alpha.2" "$(ab::semver::bump_prerelease "1.2.3-alpha.1")"

# ---------------------------------------------------------------------------
_t_hdr "sort / latest / oldest"

_t_eq "latest: 3 versions" "2.0.0" "$(ab::semver::latest "1.0.0" "2.0.0" "1.5.0")"
_t_eq "latest: same major" "1.9.0" "$(ab::semver::latest "1.1.0" "1.9.0" "1.3.0")"
_t_eq "oldest: 3 versions" "1.0.0" "$(ab::semver::oldest "1.0.0" "2.0.0" "1.5.0")"
_t_eq "oldest: pre-release is lowest" "1.0.0-alpha" \
  "$(ab::semver::oldest "1.0.0" "1.0.0-alpha" "2.0.0")"

# sort ascending
sorted="$(ab::semver::sort "2.0.0" "1.0.0" "1.5.0")"
_t_eq "sort asc: first line" "1.0.0" "$(printf '%s' "${sorted}" | head -1)"
_t_eq "sort asc: last line" "2.0.0" "$(printf '%s' "${sorted}" | tail -1)"

# sort descending
sorted_desc="$(ab::semver::sort --desc "1.0.0" "2.0.0" "1.5.0")"
_t_eq "sort desc: first line" "2.0.0" "$(printf '%s' "${sorted_desc}" | head -1)"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
