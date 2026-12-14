#!/usr/bin/env bash
# =============================================================================
# Tests: dotenv module
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_PASS=0
_FAIL=0
_ok() {
  printf "\033[0;32m  ✔ %s\033[0m\n" "$*"
  _PASS=$((_PASS + 1))
}
_fail() {
  printf "\033[0;31m  ✖ %s\033[0m\n" "$*"
  _FAIL=$((_FAIL + 1))
}
_sect() { printf "\n\033[1;36m── %s ──\033[0m\n" "$*"; }

AB_BOOT_MODE=minimal source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/modules/dotenv/dotenv.sh"

# Create a temp .env file
_ENV_TMP="$(mktemp /tmp/test_ab_dotenv.XXXXXX)"
cat >"${_ENV_TMP}" <<'ENVEOF'
# AstraBash test .env
APP_NAME=AstraBash
APP_VERSION=2.2.0
DB_HOST=localhost
DB_PORT=5432
DB_PASSWORD="my secret password"
QUOTED_SINGLE='single quoted'
EXPORT_VAR=should_export
DEBUG=false
EMPTY_VAR=
ENVEOF

_sect "dotenv: get values"
name="$(ab::dotenv::get "${_ENV_TMP}" "APP_NAME")"
[[ "${name}" == "AstraBash" ]] && _ok "get APP_NAME = AstraBash" || _fail "get failed: ${name}"

version="$(ab::dotenv::get "${_ENV_TMP}" "APP_VERSION")"
[[ "${version}" == "2.2.0" ]] && _ok "get APP_VERSION = 2.2.0" || _fail "get failed: ${version}"

host="$(ab::dotenv::get "${_ENV_TMP}" "DB_HOST")"
[[ "${host}" == "localhost" ]] && _ok "get DB_HOST = localhost" || _fail "get failed: ${host}"

_sect "dotenv: quoted values"
password="$(ab::dotenv::get "${_ENV_TMP}" "DB_PASSWORD")"
[[ "${password}" == "my secret password" ]] && _ok "double-quoted value parsed correctly" || _fail "double-quote parse failed: '${password}'"

single="$(ab::dotenv::get "${_ENV_TMP}" "QUOTED_SINGLE")"
[[ "${single}" == "single quoted" ]] && _ok "single-quoted value parsed correctly" || _fail "single-quote parse failed: '${single}'"

_sect "dotenv: default value"
missing="$(ab::dotenv::get "${_ENV_TMP}" "NO_SUCH_KEY" "default_fallback")"
[[ "${missing}" == "default_fallback" ]] && _ok "missing key returns default" || _fail "default failed: ${missing}"

_sect "dotenv: set and read back"
ab::dotenv::set "${_ENV_TMP}" "NEW_KEY" "new_value"
new_val="$(ab::dotenv::get "${_ENV_TMP}" "NEW_KEY")"
[[ "${new_val}" == "new_value" ]] && _ok "set + get new key works" || _fail "set+get failed: ${new_val}"

# Update existing key
ab::dotenv::set "${_ENV_TMP}" "APP_NAME" "UpdatedApp"
updated="$(ab::dotenv::get "${_ENV_TMP}" "APP_NAME")"
[[ "${updated}" == "UpdatedApp" ]] && _ok "set updates existing key" || _fail "set update failed: ${updated}"

_sect "dotenv: unset key"
ab::dotenv::set "${_ENV_TMP}" "TEMP_KEY" "temp"
ab::dotenv::unset "${_ENV_TMP}" "TEMP_KEY"
after_unset="$(ab::dotenv::get "${_ENV_TMP}" "TEMP_KEY" "")"
[[ -z "${after_unset}" ]] && _ok "unset removes key" || _fail "unset failed: ${after_unset}"

_sect "dotenv: list"
list_out="$(ab::dotenv::list "${_ENV_TMP}")"
[[ "${list_out}" == *"DB_HOST="* ]] && _ok "list shows DB_HOST" || _fail "list missing DB_HOST"
[[ "${list_out}" == *"DEBUG="* ]] && _ok "list shows DEBUG" || _fail "list missing DEBUG"

_sect "dotenv: to_json"
json="$(ab::dotenv::to_json "${_ENV_TMP}")"
[[ "${json}" == *'"DB_HOST"'* ]] && _ok "to_json includes DB_HOST" || _fail "to_json missing DB_HOST"
[[ "${json}" == "{"* ]] && _ok "to_json starts with {" || _fail "to_json format wrong"

_sect "dotenv: validate"
ab::dotenv::validate "${_ENV_TMP}" "APP_NAME" "DB_HOST" 2>/dev/null && _ok "validate passes for existing keys" || _fail "validate failed for existing keys"
ab::dotenv::validate "${_ENV_TMP}" "NO_SUCH_KEY" 2>/dev/null && _fail "validate should fail for missing key" || _ok "validate correctly fails for missing key"

_sect "dotenv: load (export)"
# Test in subshell to avoid polluting test environment
result="$(
  ab::dotenv::load "${_ENV_TMP}"
  printf '%s' "${DB_PORT:-MISSING}"
)"
[[ "${result}" == "5432" ]] && _ok "load exports DB_PORT to env" || _fail "load export failed: ${result}"

_sect "dotenv: template"
result="$(ab::dotenv::template "${_ENV_TMP}" 'Host: ${DB_HOST}:${DB_PORT}')"
[[ "${result}" == "Host: localhost:5432" ]] && _ok "template substitutes variables" || _fail "template failed: ${result}"

# ---------------------------------------------------------------------------
_sect "dotenv: set -e robustness (2.3.8)"

# Every snippet runs in a REAL set -euo pipefail shell: PASS = exit 0.
# (A documented rc-1 contract is fine — aborting the caller is not.)
_ab_dotenv_sete() { # _ab_dotenv_sete BODY — exit 0 = survived
  AB_ROOT_DIR="${AB_ROOT_DIR}" AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 \
    bash -c '
set -euo pipefail
source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import dotenv 2>/dev/null
'"$1"'
exit 0
' >/dev/null 2>&1
}

# validate() exists to REPORT missing keys — pre-fix, the unguarded get()
# substitution aborted the caller under set -e before any error message.
_dot_rc="$( _ab_dotenv_sete 'ab::dotenv::validate /nonexistent.env MISSING_KEY || true'; echo $? )"
[[ "${_dot_rc}" == "0" ]] && _ok "validate: missing key reports rc=1 instead of aborting" || _fail "validate: missing key aborted (rc=${_dot_rc})"

_dot_rc="$( _ab_dotenv_sete '
printf "GOOD=1\n" > /tmp/dotenv_sete_a.env
ab::dotenv::validate /tmp/dotenv_sete_a.env MISSING_KEY || true
rm -f /tmp/dotenv_sete_a.env'; echo $? )"
[[ "${_dot_rc}" == "0" ]] && _ok "validate: existing file, missing key does not abort" || _fail "validate: existing file aborted (rc=${_dot_rc})"

# .env keys like SOME-KEY are invalid shell identifiers: pre-fix export
# failed and killed the caller; fixed code warns and skips.
_dot_rc="$( _ab_dotenv_sete '
printf "BAD-KEY=1\nGOOD=2\n" > /tmp/dotenv_sete_b.env
ab::dotenv::load /tmp/dotenv_sete_b.env || true
[[ -n "${GOOD:-}" ]] || exit 3
rm -f /tmp/dotenv_sete_b.env'; echo $? )"
[[ "${_dot_rc}" == "0" ]] && _ok "load: invalid identifier warned+skipped, GOOD exported" || _fail "load: invalid identifier aborted (rc=${_dot_rc})"

# Unwritable target directory: fail fast with rc=1 (touch/redirect/mv
# all failed unguarded pre-fix).
_dot_rc="$( _ab_dotenv_sete '
mkdir -p /tmp/dotenv_ro_dir && chmod 555 /tmp/dotenv_ro_dir
ab::dotenv::set /tmp/dotenv_ro_dir/x.env KEY VAL || true
ab::dotenv::unset /tmp/dotenv_ro2_x.env KEY || true
chmod 755 /tmp/dotenv_ro_dir
rm -rf /tmp/dotenv_ro_dir'; echo $? )"
[[ "${_dot_rc}" == "0" ]] && _ok "set/unset: unwritable dir returns rc=1 instead of aborting" || _fail "set/unset: unwritable dir aborted (rc=${_dot_rc})"

# diff() with missing files: rc=1 error, not a redirection abort.
_dot_rc="$( _ab_dotenv_sete 'ab::dotenv::diff /nonexistent_a.env /nonexistent_b.env || true'; echo $? )"
[[ "${_dot_rc}" == "0" ]] && _ok "diff: missing file returns rc=1 instead of aborting" || _fail "diff: missing file aborted (rc=${_dot_rc})"

# ---------------------------------------------------------------------------
# set -e bare-call contract: list() with a stray last line must not return 1
# (2.3.11 regression — trailing [[ ]] && printf made the loop rc=1)
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/dotenv/dotenv.sh"
  printf "A=1\n# comment\ngarbage\n" > /tmp/test_dotenv_garbage.$$.env
  ab::dotenv::list /tmp/test_dotenv_garbage.$$.env >/dev/null || exit 99
  rm -f /tmp/test_dotenv_garbage.$$.env' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _ok "list: garbage line rc=0 (was rc=1)" || _fail "list: garbage line rc=${_bare_rc} (want 0)"

# Cleanup
rm -f "${_ENV_TMP}"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
