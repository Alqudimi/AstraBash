#!/usr/bin/env bash
# =============================================================================
# Test Suite: path module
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

# Load runtime + path module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import path

# ---------------------------------------------------------------------------
_t_hdr "join"

_t_eq "join: basic 3 parts" "/foo/bar/baz" "$(ab::path::join /foo bar baz)"
_t_eq "join: trailing slash stripped" "/foo/bar" "$(ab::path::join /foo/ bar)"
_t_eq "join: double slash collapsed" "/foo/bar/baz" "$(ab::path::join /foo/ bar/ baz)"
_t_eq "join: absolute second resets" "/absolute" "$(ab::path::join /foo/bar /absolute)"
_t_eq "join: single component" "/foo" "$(ab::path::join /foo)"
_t_eq "join: relative base" "a/b/c" "$(ab::path::join a b c)"
_t_eq "join: empty second part" "/foo" "$(ab::path::join /foo "")"

# ---------------------------------------------------------------------------
_t_hdr "normalize"

_t_eq "normalize: no-op clean path" "/a/b/c" "$(ab::path::normalize /a/b/c)"
_t_eq "normalize: remove .." "/a/c/d" "$(ab::path::normalize /a/b/../c/./d)"
_t_eq "normalize: remove ." "/a/b" "$(ab::path::normalize /a/./b)"
_t_eq "normalize: double slash" "/a/b" "$(ab::path::normalize //a//b)"
_t_eq "normalize: root" "/" "$(ab::path::normalize /)"
_t_eq "normalize: relative .." "a" "$(ab::path::normalize a/b/..)"
_t_eq "normalize: just dot" "." "$(ab::path::normalize .)"
_t_eq "normalize: up from rel" "." "$(ab::path::normalize a/..)"

# ---------------------------------------------------------------------------
_t_hdr "dirname"

_t_eq "dirname: file in dir" "/foo/bar" "$(ab::path::dirname /foo/bar/baz.txt)"
_t_eq "dirname: file at root" "/" "$(ab::path::dirname /baz.txt)"
_t_eq "dirname: no slash" "." "$(ab::path::dirname baz.txt)"
_t_eq "dirname: trailing slash" "/foo/bar" "$(ab::path::dirname /foo/bar/baz/)"
_t_eq "dirname: root dir" "/" "$(ab::path::dirname /foo)"

# ---------------------------------------------------------------------------
_t_hdr "basename"

_t_eq "basename: file with ext" "baz.sh" "$(ab::path::basename /foo/bar/baz.sh)"
_t_eq "basename: strip suffix" "baz" "$(ab::path::basename /foo/bar/baz.sh .sh)"
_t_eq "basename: no slash" "baz.txt" "$(ab::path::basename baz.txt)"
_t_eq "basename: trailing slash" "bar" "$(ab::path::basename /foo/bar/)"
_t_eq "basename: root" "/" "$(ab::path::basename /)"

# ---------------------------------------------------------------------------
_t_hdr "extension"

_t_eq "extension: .sh" ".sh" "$(ab::path::extension /foo/bar.sh)"
_t_eq "extension: .tar.gz" ".tar.gz" "$(ab::path::extension /foo/archive.tar.gz)"
_t_eq "extension: .tar.bz2" ".tar.bz2" "$(ab::path::extension /foo/archive.tar.bz2)"
_t_eq "extension: .tar.xz" ".tar.xz" "$(ab::path::extension /foo/archive.tar.xz)"
_t_eq "extension: no extension" "" "$(ab::path::extension /foo/Makefile)"
_t_eq "extension: dotfile (hidden)" "" "$(ab::path::extension /foo/.hidden)"
_t_eq "extension: .txt" ".txt" "$(ab::path::extension /path/to/file.txt)"

# ---------------------------------------------------------------------------
_t_hdr "strip_extension / with_extension"

_t_eq "strip_extension: .sh" "/foo/bar" "$(ab::path::strip_extension /foo/bar.sh)"
_t_eq "strip_extension: .tar.gz" "/foo/archive" "$(ab::path::strip_extension /foo/archive.tar.gz)"
_t_eq "strip_extension: no ext" "/foo/Makefile" "$(ab::path::strip_extension /foo/Makefile)"
_t_eq "strip_extension: relative" "script" "$(ab::path::strip_extension script.sh)"

_t_eq "with_extension: replace" "/foo/bar.txt" "$(ab::path::with_extension /foo/bar.sh txt)"
_t_eq "with_extension: add dot" "/foo/bar.md" "$(ab::path::with_extension /foo/bar .md)"
_t_eq "with_extension: tar.gz→.zip" "/foo/archive.zip" "$(ab::path::with_extension /foo/archive.tar.gz .zip)"

# ---------------------------------------------------------------------------
_t_hdr "is_absolute / is_relative / exists"

_t_true "is_absolute: /usr/local" ab::path::is_absolute "/usr/local"
_t_true "is_absolute: /" ab::path::is_absolute "/"
_t_false "is_absolute: relative" ab::path::is_absolute "foo/bar"
_t_false "is_absolute: dot-relative" ab::path::is_absolute "./foo"

_t_true "is_relative: foo/bar" ab::path::is_relative "foo/bar"
_t_true "is_relative: ./foo" ab::path::is_relative "./foo"
_t_false "is_relative: /abs/path" ab::path::is_relative "/abs/path"

# exists: test against real filesystem paths
_t_true "exists: /tmp" ab::path::exists "/tmp"
_t_true "exists: current dir" ab::path::exists "."
_t_false "exists: non-existent" ab::path::exists "/this_path_does_not_exist_ab_test_xyz"

# ---------------------------------------------------------------------------
_t_hdr "expand"

original_home="${HOME}"
_t_eq "expand: ~ → HOME" "${HOME}" "$(ab::path::expand "~")"
# shellcheck disable=SC2088
_t_eq "expand: ~/dir" "${HOME}/dir" "$(ab::path::expand "~/dir")"
_t_eq "expand: no tilde" "/abs/path" "$(ab::path::expand "/abs/path")"

export _AB_PATH_TEST_VAR="/injected/path"
_t_eq "expand: \$VAR in path" "/injected/path/sub" "$(ab::path::expand "\$_AB_PATH_TEST_VAR/sub")"

# ---------------------------------------------------------------------------
_t_hdr "resolve"

_t_eq "resolve: abs path unchanged" "/abs/path" "$(ab::path::resolve "/abs/path")"
_t_eq "resolve: rel to PWD" "${PWD}/foo" "$(ab::path::resolve "foo")"
_t_eq "resolve: rel with .." "$(ab::path::normalize "${PWD}/../other")" \
  "$(ab::path::resolve "../other")"
_t_eq "resolve: with explicit base" "/base/foo/bar" "$(ab::path::resolve "foo/bar" "/base")"

# ---------------------------------------------------------------------------
_t_hdr "relative"

_t_eq "relative: sibling dir" "../d/e" "$(ab::path::relative /a/b/c /a/b/d/e)"
_t_eq "relative: parent" "../.." "$(ab::path::relative /a/b/c /a)"
_t_eq "relative: descend into child" "c/d" "$(ab::path::relative /a/b /a/b/c/d)"
_t_eq "relative: same path" "." "$(ab::path::relative /a/b /a/b)"
_t_eq "relative: root → deep" "a/b/c" "$(ab::path::relative / /a/b/c)"
_t_eq "relative: deep → root" "../../.." "$(ab::path::relative /a/b/c /)"

# ---------------------------------------------------------------------------
_t_hdr "common_prefix"

_t_eq "common_prefix: 2 siblings" "/a/b" "$(ab::path::common_prefix /a/b/c /a/b/d)"
_t_eq "common_prefix: same path" "/a/b/c" "$(ab::path::common_prefix /a/b/c /a/b/c)"
_t_eq "common_prefix: root only" "/" "$(ab::path::common_prefix /foo /bar)"
_t_eq "common_prefix: 3 paths" "/a/b" "$(ab::path::common_prefix /a/b/c /a/b/d /a/b/e)"

# ---------------------------------------------------------------------------
_t_hdr "is_subpath"

_t_true "is_subpath: child under parent" ab::path::is_subpath "/foo" "/foo/bar/baz"
_t_true "is_subpath: same path" ab::path::is_subpath "/foo/bar" "/foo/bar"
_t_false "is_subpath: sibling" ab::path::is_subpath "/foo/bar" "/foo/baz"
_t_false "is_subpath: parent not child" ab::path::is_subpath "/foo/bar" "/foo"
_t_false "is_subpath: prefix but not dir" ab::path::is_subpath "/foo" "/foobar"

# ---------------------------------------------------------------------------
_t_hdr "split / depth"

split_out="$(ab::path::split /a/b/c)"
_t_eq "split: first component" "a" "$(printf '%s\n' "${split_out}" | head -1)"
_t_eq "split: last component" "c" "$(printf '%s\n' "${split_out}" | tail -1)"
_t_eq "split: component count" "3" "$(printf '%s\n' "${split_out}" | wc -l | tr -d ' ')"

_t_eq "depth: /a/b/c" "3" "$(ab::path::depth /a/b/c)"
_t_eq "depth: /" "0" "$(ab::path::depth /)"
_t_eq "depth: single component" "1" "$(ab::path::depth /foo)"

# ---------------------------------------------------------------------------
_t_hdr "sanitize"

_t_eq "sanitize: spaces → underscore" "foo_bar" "$(ab::path::sanitize "foo bar")"
_t_eq "sanitize: special chars" "foo_bar" "$(ab::path::sanitize "foo@bar")"
_t_eq "sanitize: slashes preserved" "/foo/bar" "$(ab::path::sanitize "/foo/bar")"
_t_eq "sanitize: dots preserved" "file.txt" "$(ab::path::sanitize "file.txt")"
_t_eq "sanitize: hyphens preserved" "foo-bar" "$(ab::path::sanitize "foo-bar")"
_t_eq "sanitize: custom replacement" "foo-bar" "$(ab::path::sanitize "foo bar" "-")"

# ---------------------------------------------------------------------------
_t_hdr "temp / temp_dir"

tmp_file="$(ab::path::temp .sh)"
_t_true "temp: path is string" test -n "${tmp_file}"
_t_true "temp: is_absolute" ab::path::is_absolute "${tmp_file}"
_t_eq "temp: suffix preserved" ".sh" "$(ab::path::extension "${tmp_file}")"

tmp_dir="$(ab::path::temp_dir ab_test)"
_t_true "temp_dir: exists" test -d "${tmp_dir}"
_t_true "temp_dir: is_absolute" ab::path::is_absolute "${tmp_dir}"
rmdir "${tmp_dir}" 2>/dev/null || true

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): split() with trailing or
# double slash (empty parts) must NOT return 1 — it killed bare callers.
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/path/path.sh"
  ab::path::split "a/b/" >/dev/null || exit 99
  ab::path::split "a//b" >/dev/null || exit 98' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "path::split: trailing/double slash rc=0 (was rc=1)" || _t_fail "path::split: slash rc" "0" "${_bare_rc}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
