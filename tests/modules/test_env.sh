#!/usr/bin/env bash
# =============================================================================
# Test Suite: env module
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

# Load runtime + env module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import env

# ---------------------------------------------------------------------------
_t_hdr "get / has / set"

export _AB_TEST_EXISTING="hello"
unset _AB_TEST_MISSING 2>/dev/null || true

_t_eq "get: existing var" "hello" "$(ab::env::get _AB_TEST_EXISTING)"
_t_eq "get: missing → default" "default" "$(ab::env::get _AB_TEST_MISSING "default")"
_t_eq "get: missing → empty" "" "$(ab::env::get _AB_TEST_MISSING)"
_t_true "has: set var" ab::env::has _AB_TEST_EXISTING
_t_false "has: unset var" ab::env::has _AB_TEST_MISSING

ab::env::set _AB_TEST_SET "world"
_t_eq "set: assigns value" "world" "$(ab::env::get _AB_TEST_SET)"
ab::env::set _AB_TEST_SET "updated"
_t_eq "set: overwrites value" "updated" "$(ab::env::get _AB_TEST_SET)"

# ---------------------------------------------------------------------------
_t_hdr "unset"

export _AB_TEST_UNSET="gone"
ab::env::unset _AB_TEST_UNSET
_t_false "unset: var removed" ab::env::has _AB_TEST_UNSET

ab::env::unset _AB_NON_EXISTENT_VAR_XYZ # must not error
_t_ok "unset: idempotent on missing var"

# ---------------------------------------------------------------------------
_t_hdr "require"

export _AB_REQUIRE_OK="yes"
unset _AB_REQUIRE_MISSING 2>/dev/null || true

_t_true "require: present var passes" ab::env::require _AB_REQUIRE_OK
_t_false "require: missing var fails" ab::env::require _AB_REQUIRE_MISSING
_t_false "require: one of two missing" ab::env::require _AB_REQUIRE_OK _AB_REQUIRE_MISSING

# ---------------------------------------------------------------------------
_t_hdr "is_truthy / is_falsy"

for val in 1 true yes on enabled; do
  export _AB_TRUTHY_TEST="${val}"
  _t_true "is_truthy(${val})" ab::env::is_truthy _AB_TRUTHY_TEST
  _t_false "is_falsy(${val})" ab::env::is_falsy _AB_TRUTHY_TEST
done

for val in 0 false no off disabled; do
  export _AB_FALSY_TEST="${val}"
  _t_false "is_truthy(${val})" ab::env::is_truthy _AB_FALSY_TEST
  _t_true "is_falsy(${val})" ab::env::is_falsy _AB_FALSY_TEST
done

# Case-insensitive check
export _AB_TRUTHY_CASE="TRUE"
_t_true "is_truthy: case-insensitive (TRUE)" ab::env::is_truthy _AB_TRUTHY_CASE

# ---------------------------------------------------------------------------
_t_hdr "interpolate / expand"

export _AB_INTERP_NAME="AstraBash"
export _AB_INTERP_VER="2.1.0"

_t_eq "interpolate: \$VAR" "AstraBash" "$(ab::env::interpolate '$_AB_INTERP_NAME')"
_t_eq "interpolate: \${VAR}" "AstraBash" "$(ab::env::interpolate '${_AB_INTERP_NAME}')"
_t_eq "interpolate: two vars" "AstraBash v2.1.0" "$(ab::env::interpolate '${_AB_INTERP_NAME} v${_AB_INTERP_VER}')"
_t_eq "interpolate: literal text" "no vars here" "$(ab::env::interpolate 'no vars here')"
_t_eq "expand: alias works" "AstraBash" "$(ab::env::expand '${_AB_INTERP_NAME}')"

# ---------------------------------------------------------------------------
_t_hdr "defaults"

unset _AB_DEF_A _AB_DEF_B 2>/dev/null || true
ab::env::defaults "_AB_DEF_A=alpha" "_AB_DEF_B=beta"
_t_eq "defaults: sets missing A" "alpha" "$(ab::env::get _AB_DEF_A)"
_t_eq "defaults: sets missing B" "beta" "$(ab::env::get _AB_DEF_B)"

export _AB_DEF_A="original"
ab::env::defaults "_AB_DEF_A=should_not_change"
_t_eq "defaults: does not overwrite existing" "original" "$(ab::env::get _AB_DEF_A)"

# ---------------------------------------------------------------------------
_t_hdr "from_file"

_tmp_env="$(mktemp /tmp/ab_test_env_XXXXXX)"
cat >"${_tmp_env}" <<'ENVFILE'
# comment line
_AB_FILE_A=loaded_a
_AB_FILE_B="quoted value"
_AB_FILE_C='single quoted'
export _AB_FILE_D=with_export
ENVFILE

unset _AB_FILE_A _AB_FILE_B _AB_FILE_C _AB_FILE_D 2>/dev/null || true
ab::env::from_file "${_tmp_env}" --export

_t_eq "from_file: plain value" "loaded_a" "$(ab::env::get _AB_FILE_A)"
_t_eq "from_file: double-quoted" "quoted value" "$(ab::env::get _AB_FILE_B)"
_t_eq "from_file: single-quoted" "single quoted" "$(ab::env::get _AB_FILE_C)"
_t_eq "from_file: export prefix" "with_export" "$(ab::env::get _AB_FILE_D)"

rm -f "${_tmp_env}"

# ---------------------------------------------------------------------------
_t_hdr "to_file"

export _AB_SAVE_X="value_x"
export _AB_SAVE_Y="value_y"
_tmp_out="$(mktemp /tmp/ab_test_env_out_XXXXXX)"
ab::env::to_file "${_tmp_out}" "_AB_SAVE_"

_t_true "to_file: file created" test -f "${_tmp_out}"
_t_true "to_file: contains X var" grep -q "_AB_SAVE_X=" "${_tmp_out}"
_t_true "to_file: contains Y var" grep -q "_AB_SAVE_Y=" "${_tmp_out}"

rm -f "${_tmp_out}"

# ---------------------------------------------------------------------------
_t_hdr "snapshot / restore / diff"

export _AB_SNAP_A="before"
unset _AB_SNAP_NEW 2>/dev/null || true

ab::env::snapshot

export _AB_SNAP_A="after"
export _AB_SNAP_NEW="added"

_t_eq "after snapshot: A changed" "after" "$(ab::env::get _AB_SNAP_A)"
_t_true "after snapshot: NEW exists" ab::env::has _AB_SNAP_NEW

ab::env::restore

_t_eq "restore: A reverted" "before" "$(ab::env::get _AB_SNAP_A)"
_t_false "restore: NEW removed" ab::env::has _AB_SNAP_NEW

# ---------------------------------------------------------------------------
_t_hdr "push / pop"

export _AB_STACK_V="initial"
ab::env::push

export _AB_STACK_V="pushed"
_t_eq "push: value changed to pushed" "pushed" "$(ab::env::get _AB_STACK_V)"

ab::env::pop
_t_eq "pop: value restored to initial" "initial" "$(ab::env::get _AB_STACK_V)"

# ---------------------------------------------------------------------------
_t_hdr "list / list_prefix"

export _AB_LS_FOO="1"
export _AB_LS_BAR="2"
export _AB_LS_BAZ="3"

_ls_all="$(ab::env::list)"
[[ "${_ls_all}" == *"_AB_LS_FOO"* ]] &&
  _t_ok "list: output non-empty" ||
  _t_fail "list: output non-empty" "_AB_LS_FOO present" "not found"

_ls_pre="$(ab::env::list_prefix _AB_LS_)"
[[ "${_ls_pre}" == *"FOO=1"* ]] &&
  _t_ok "list_prefix: FOO found" ||
  _t_fail "list_prefix: FOO found" "FOO=1" "${_ls_pre:0:40}"
[[ "${_ls_pre}" == *"BAR=2"* ]] &&
  _t_ok "list_prefix: BAR found" ||
  _t_fail "list_prefix: BAR found" "BAR=2" "${_ls_pre:0:40}"
[[ "${_ls_pre}" != *"_AB_LS_"* ]] &&
  _t_ok "list_prefix: no cross-leak" ||
  _t_fail "list_prefix: no cross-leak" "no prefix in keys" "prefix found"

# ---------------------------------------------------------------------------
_t_hdr "set -e robustness: invalid identifiers and readonly vars (2.3.8)"

# Snippets run in a REAL set -euo pipefail shell: PASS = exit 0.
# Pre-fix: ${!key:-} on an invalid name aborted with "bad substitution";
# export/unset on invalid/readonly names failed unguarded.
_ab_env_sete() { # _ab_env_sete BODY — exit 0 = survived
  AB_ROOT_DIR="${AB_ROOT_DIR}" AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 \
    bash -c '
set -euo pipefail
source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import env 2>/dev/null
'"$1"'
exit 0
' >/dev/null 2>&1
}

_env_rc="$( _ab_env_sete '
readonly ROVAR=1
ab::env::unset ROVAR NORMAL_VAR
unset ROVAR 2>/dev/null || true'; echo $? )"
[[ "${_env_rc}" == "0" ]] && _t_ok "unset: readonly var skipped, caller survives" || _t_fail "unset: readonly var aborted" "exit 0" "rc=${_env_rc}"

_env_rc="$( _ab_env_sete '
ab::env::snapshot
readonly NEWRO=1
export NEWRO
ab::env::restore || true'; echo $? )"
[[ "${_env_rc}" == "0" ]] && _t_ok "restore: readonly var added since snapshot does not abort" || _t_fail "restore: readonly var aborted" "exit 0" "rc=${_env_rc}"

_env_rc="$( _ab_env_sete '
ab::env::defaults BAD-KEY=x GOODKEY=y || true
[[ -n "${GOODKEY:-}" ]] || exit 3'; echo $? )"
[[ "${_env_rc}" == "0" ]] && _t_ok "defaults: invalid pair warned+skipped, valid pair set" || _t_fail "defaults: invalid pair aborted" "exit 0" "rc=${_env_rc}"

_env_rc="$( _ab_env_sete '
printf "BAD-KEY=fv\nFILEGOOD=fv2\n" > /tmp/env_sete_a.env
ab::env::defaults /tmp/env_sete_a.env || true
[[ -n "${FILEGOOD:-}" ]] || exit 3
rm -f /tmp/env_sete_a.env'; echo $? )"
[[ "${_env_rc}" == "0" ]] && _t_ok "defaults: file path with invalid key skips it, valid key set" || _t_fail "defaults: file invalid key aborted" "exit 0" "rc=${_env_rc}"

_env_rc="$( _ab_env_sete '
printf "BAD-KEY=1\nFFGOOD=2\n" > /tmp/env_sete_b.env
ab::env::from_file /tmp/env_sete_b.env || true
[[ -n "${FFGOOD:-}" ]] || exit 3
rm -f /tmp/env_sete_b.env'; echo $? )"
[[ "${_env_rc}" == "0" ]] && _t_ok "from_file: invalid identifier warned+skipped, valid set" || _t_fail "from_file: invalid identifier aborted" "exit 0" "rc=${_env_rc}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
