#!/usr/bin/env bash
# =============================================================================
# Test Suite: schema module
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
  local n="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${n}" || _t_fail "${n}" "true" "false"
}
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}" "false" "true"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import schema

printf '\n\033[1;33m── Basic validation ──\033[0m\n'

ab::schema::new sch1
ab::schema::field sch1 "name" "required" "type:string" "minlen:2" "maxlen:50"
ab::schema::field sch1 "age" "required" "type:int" "min:0" "max:150"
ab::schema::field sch1 "email" "required" "type:email"

declare -A DATA1=([name]="Alice" [age]="30" [email]="alice@example.com")
ab::schema::validate sch1 DATA1
_t_true "valid data: is_valid" ab::schema::is_valid sch1

printf '\n\033[1;33m── Required field missing ──\033[0m\n'
declare -A DATA2=([name]="" [age]="25" [email]="bob@example.com")
ab::schema::validate sch1 DATA2 || true
_t_false "missing name: not valid" ab::schema::is_valid sch1
errs="$(ab::schema::errors sch1)"
_t_true "error contains 'required'" grep -q "required" <<<"${errs}"

printf '\n\033[1;33m── Type validation ──\033[0m\n'
declare -A DATA3=([name]="Carol" [age]="not-a-number" [email]="carol@test.com")
ab::schema::validate sch1 DATA3 || true
_t_false "bad int type: not valid" ab::schema::is_valid sch1

printf '\n\033[1;33m── Email validation ──\033[0m\n'
declare -A DATA4=([name]="Dave" [age]="40" [email]="not-an-email")
ab::schema::validate sch1 DATA4 || true
_t_false "bad email: not valid" ab::schema::is_valid sch1

printf '\n\033[1;33m── Default values ──\033[0m\n'
ab::schema::new sch2
ab::schema::field sch2 "mode" "default:production"
ab::schema::field sch2 "port" "default:8080" "type:int"

declare -A DATA5=([mode]="" [port]="")
ab::schema::validate sch2 DATA5
_t_eq "default mode applied" "production" "${DATA5[mode]}"
_t_eq "default port applied" "8080" "${DATA5[port]}"

printf '\n\033[1;33m── Pattern validation ──\033[0m\n'
ab::schema::new sch3
ab::schema::field sch3 "code" "required" "pattern:^[A-Z]{3}[0-9]{3}$"

declare -A DATA6=([code]="ABC123")
ab::schema::validate sch3 DATA6 || true
_t_true "pattern match: valid" ab::schema::is_valid sch3

declare -A DATA7=([code]="abc123")
ab::schema::validate sch3 DATA7 || true
_t_false "pattern no match: invalid" ab::schema::is_valid sch3

printf '\n\033[1;33m── validate_env ──\033[0m\n'
ab::schema::new sch4
ab::schema::field sch4 "HOME" "required"
ab::schema::validate_env sch4
_t_true "env HOME is set: valid" ab::schema::is_valid sch4

printf '\n\033[1;33m── describe ──\033[0m\n'
desc="$(ab::schema::describe sch1 2>&1)"
_t_true "describe: contains Schema" grep -q "Schema" <<<"${desc}"
_t_true "describe: contains name" grep -q "name" <<<"${desc}"

ab::schema::destroy sch1
ab::schema::destroy sch2
ab::schema::destroy sch3
ab::schema::destroy sch4
_t_ok "destroy: all ok"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
