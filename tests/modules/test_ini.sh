#!/usr/bin/env bash
# =============================================================================
# Tests: ini module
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
source "${AB_ROOT_DIR}/modules/ini/ini.sh"
# json helpers are needed for the to_json escaping round-trip (2.3.11).
source "${AB_ROOT_DIR}/modules/json/json.sh"

# Create a temporary INI file for testing
_INI_TMP="$(mktemp /tmp/test_ab_ini.XXXXXX.ini)"
cat >"${_INI_TMP}" <<'INIEOF'
; AstraBash test INI file
[database]
host = localhost
port = 5432
name = mydb
password = s3cr3t

[server]
host = 0.0.0.0
port = 8080
debug = true

# Global key (no section)
version = 1.0.0
INIEOF

_sect "INI: load file"
ab::ini::load "test" "${_INI_TMP}"
_ok "load completed without error"

_sect "INI: get values"
host="$(ab::ini::get "test" "database" "host")"
[[ "${host}" == "localhost" ]] && _ok "get database.host = localhost" || _fail "get failed: ${host}"

port="$(ab::ini::get "test" "database" "port")"
[[ "${port}" == "5432" ]] && _ok "get database.port = 5432" || _fail "get failed: ${port}"

name="$(ab::ini::get "test" "database" "name")"
[[ "${name}" == "mydb" ]] && _ok "get database.name = mydb" || _fail "get failed: ${name}"

server_port="$(ab::ini::get "test" "server" "port")"
[[ "${server_port}" == "8080" ]] && _ok "get server.port = 8080" || _fail "get failed: ${server_port}"

_sect "INI: default values"
missing="$(ab::ini::get "test" "database" "missing_key" "default_val")"
[[ "${missing}" == "default_val" ]] && _ok "get missing key returns default" || _fail "default failed: ${missing}"

_sect "INI: has / is_set"
ab::ini::has "test" "database" "host" && _ok "has returns true for existing key" || _fail "has failed for existing key"
ab::ini::has "test" "database" "nonexistent" && _fail "has should return false for missing key" || _ok "has correctly returns false for missing key"

_sect "INI: list sections"
sections="$(ab::ini::list_sections "test")"
[[ "${sections}" == *"database"* ]] && _ok "list_sections includes database" || _fail "list_sections missing database"
[[ "${sections}" == *"server"* ]] && _ok "list_sections includes server" || _fail "list_sections missing server"

_sect "INI: list keys"
keys="$(ab::ini::list_keys "test" "database")"
[[ "${keys}" == *"host"* ]] && _ok "list_keys includes host" || _fail "list_keys missing host"
[[ "${keys}" == *"port"* ]] && _ok "list_keys includes port" || _fail "list_keys missing port"

_sect "INI: set and get new value"
ab::ini::set "test" "database" "ssl" "true"
ssl="$(ab::ini::get "test" "database" "ssl")"
[[ "${ssl}" == "true" ]] && _ok "set+get new key works" || _fail "set+get failed: ${ssl}"

ab::ini::set "test" "database" "port" "5433"
new_port="$(ab::ini::get "test" "database" "port")"
[[ "${new_port}" == "5433" ]] && _ok "set updates existing key" || _fail "set update failed: ${new_port}"

_sect "INI: save to file"
_SAVE_TMP="$(mktemp /tmp/test_ab_ini_save.XXXXXX.ini)"
ab::ini::save "test" "${_SAVE_TMP}"
[[ -f "${_SAVE_TMP}" ]] && _ok "save creates file" || _fail "save failed: no file"
[[ -s "${_SAVE_TMP}" ]] && _ok "saved file is non-empty" || _fail "saved file is empty"
rm -f "${_SAVE_TMP}"

_sect "INI: dump"
dump_out="$(ab::ini::dump "test")"
[[ "${dump_out}" == *"[database]"* ]] && _ok "dump shows [database] section" || _fail "dump missing database section"

_sect "INI: to_json"
json_out="$(ab::ini::to_json "test")"
[[ "${json_out}" == *'"database"'* ]] && _ok "to_json includes database key" || _fail "to_json missing database"
[[ "${json_out}" == *'"host"'* ]] && _ok "to_json includes host field" || _fail "to_json missing host"

_sect "INI: to_json escaping (2.3.11 regression)"
_eq() { [[ "$2" == "$3" ]] && _ok "$1" || _fail "$1: got [$2] want [$3]"; }
# 2.3.10 and earlier escaped ONLY double quotes — a value containing a
# backslash emitted "\p" (which JSON decodes as an escape) and values with
# newlines/control characters produced JSON that failed every parser.
ab::ini::set "esc" "app" "bs" 'C:\path\to'
ab::ini::set "esc" "app" "nl" "$(printf 'line1\nline2')"
ab::ini::set "esc" "app" "tab" "$(printf 'a\tb')"
ab::ini::set "esc" "app" "qt" 'say "hi"'
ab::ini::set "esc" "app" "ctl" "$(printf 'a\x01b')"
esc_out="$(ab::ini::to_json "esc")"
if ab::json::validate "${esc_out}" >/dev/null 2>&1; then
  _ok "to_json output with hostile values is valid JSON"
else
  _fail "to_json output invalid JSON with hostile values"
fi
_eq "backslash round-trips" 'C:\path\to' "$(ab::json::get "${esc_out}" 'app.bs')"
_eq "newline escapes and round-trips" "$(printf 'line1\nline2')" "$(ab::json::get "${esc_out}" 'app.nl')"
_eq "tab escapes and round-trips" "$(printf 'a\tb')" "$(ab::json::get "${esc_out}" 'app.tab')"
_eq "quote round-trips" 'say "hi"' "$(ab::json::get "${esc_out}" 'app.qt')"
_eq "control char as \\uXXXX round-trips" "$(printf 'a\x01b')" "$(ab::json::get "${esc_out}" 'app.ctl')"
[[ "${esc_out}" == *'\\path'* ]] && _ok "backslash emitted doubled" || _fail "backslash not doubled in output"
[[ "${esc_out}" == *"\u0001"* ]] && _ok "control char emitted as \\uXXXX" || _fail "control char not escaped as \\uXXXX"

_sect "INI: unset key"
ab::ini::set "test" "server" "temp_key" "temp_val"
ab::ini::unset "test" "server" "temp_key"
unset_val="$(ab::ini::get "test" "server" "temp_key" "")"
[[ -z "${unset_val}" ]] && _ok "unset removes key" || _fail "unset failed: ${unset_val}"

_sect "INI: merge"
ab::ini::set "src" "extra" "new_key" "new_val"
ab::ini::merge "test" "src"
merged="$(ab::ini::get "test" "extra" "new_key")"
[[ "${merged}" == "new_val" ]] && _ok "merge copies keys from src to dest" || _fail "merge failed: ${merged}"

# Cleanup
rm -f "${_INI_TMP}"


_sect "INI: to_env invalid identifier hardening (2.3.10)"
# INI keys are free-form data; a key like my-key is not a valid shell
# identifier and the old unguarded export killed callers under set -e.
_T_INI2="$(mktemp -d /tmp/ab_ini_t2.XXXXXX)"
printf '[db]\nmy-key = v1\nokkey = v2\n' > "${_T_INI2}/app.ini"
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import ini >/dev/null 2>&1
  ab::ini::load t2env "'"${_T_INI2}"'/app.ini" >/dev/null 2>&1
  ab::ini::to_env t2env db "P2_"
  printf "%s|%s" "ALIVE" "${P2_OKKEY:-}"
' 2>/dev/null)"
[[ "${_T_R}" == "ALIVE|v2" ]] && _ok "to_env: hyphen key skipped, valid key exported, caller alive" || _fail "to_env hardening: got '${_T_R}'"

# Valid-identifier keys still export normally (no behavior change).
ab::ini::set "t2direct" "sec" "GOOD_KEY" "gv"
ab::ini::to_env "t2direct" "sec" "T2_"
[[ "${T2_GOOD_KEY:-}" == "gv" ]] && _ok "to_env: valid identifier still exported" || _fail "to_env: valid key lost"

rm -rf "${_T_INI2}"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
