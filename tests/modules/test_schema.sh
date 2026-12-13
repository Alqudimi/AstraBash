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


printf '\n\033── Regression: injection & set -e hardening (2.3.10) ──\033\n'

# 7) Caller array named like an internal local must not be shadowed.
#    (Reproduced before the fix: an array named `ok` made the internal eval
#    hit the local scalar and die with "port: unbound variable" under set -u.)
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new sh1
  ab::schema::field sh1 port "type:int" "min:1" "max:65535"
  declare -A ok=([port]="5432")
  ab::schema::validate sh1 ok && echo "accepted" || echo "rejected"
' 2>/dev/null)"
_t_eq "caller array named ok is not shadowed" "${_T_R}" "accepted"

# 8) coerce must process EVERY field, including the last one
#    (printf-without-newline dropped the last field from the while-read).
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new sh2
  ab::schema::field sh2 count "type:int"
  ab::schema::field sh2 enabled "type:bool"
  declare -A raw=([count]="3.7" [enabled]="1")
  ab::schema::coerce sh2 raw
  printf "%s|%s" "${raw[count]}" "${raw[enabled]}"
' 2>/dev/null)"
_t_eq "coerce processes the last field too" "${_T_R}" "3|true"

# 9) describe must list every field, including the last one.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new sh3
  ab::schema::field sh3 first "required"
  ab::schema::field sh3 last "required"
  ab::schema::describe sh3
' 2>/dev/null | grep -c "last")"
_t_eq "describe lists the last field" "${_T_R}" "1"
# Every scenario below runs in a hardened subshell (set -euo pipefail) exactly
# like a real user script. Canary files prove command substitution payloads
# are stored as data, never executed.
_T_CANARY_DIR="$(mktemp -d /tmp/ab_schema_t.XXXXXX)"

# 1) Field name containing $(cmd) must be rejected at ab::schema::field.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new tinj
  if ab::schema::field tinj "evil[\$(touch '"${_T_CANARY_DIR}"'/c1)]" required 2>/dev/null; then echo accepted; else echo rejected; fi
' 2>/dev/null)"
_t_eq "field name with \$(cmd) is rejected" "${_T_R}" "rejected"
if [[ ! -e "${_T_CANARY_DIR}/c1" ]]; then _t_ok "field-name injection: canary not executed"; else _t_fail "field-name injection: CANARY EXECUTED" "" ""; fi

# 2) default: values with $(cmd) must be stored literally, never executed.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new tdef
  ab::schema::field tdef k "default:\$(touch '"${_T_CANARY_DIR}"'/c3)"
  declare -A dd=()
  ab::schema::validate tdef dd
  printf "%s" "${dd[k]}"
' 2>/dev/null)"
_t_eq "default value with \$(cmd) stored literally" "${_T_R}" '$(touch '"${_T_CANARY_DIR}"'/c3)'
if [[ ! -e "${_T_CANARY_DIR}/c3" ]]; then _t_ok "default-value injection: canary not executed"; else _t_fail "default-value injection: CANARY EXECUTED" "" ""; fi

# 3) validate/coerce reject unsafe array names with a loud rc=1 (not a
#    cryptic "bad substitution" abort that kills callers under set -e).
_t_false "validate rejects unsafe array name" ab::schema::validate sch1 "bad name with spaces"
_t_false "coerce rejects unsafe array name" ab::schema::coerce sch1 "bad-name-here"

# 4) validate_env with a dotted field name survives set -e (the old
#    ${!fname} aborted with "invalid variable name" and killed the caller).
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new tenv
  ab::schema::field tenv "db.host" "default:localhost"
  ab::schema::validate_env tenv 2>/dev/null
  echo ALIVE
' 2>/dev/null)"
_t_eq "validate_env dotted field survives set -e" "${_T_R}" "ALIVE"

# 5) validate_env still exports valid identifiers with their default.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new tenv2
  ab::schema::field tenv2 AB_T_PORT "default:8080"
  ab::schema::validate_env tenv2 2>/dev/null
  printf "%s" "${AB_T_PORT:-}"
' 2>/dev/null)"
_t_eq "validate_env exports valid identifier" "${_T_R}" "8080"

# 6) Dotted field names on associative arrays keep working end-to-end.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import schema >/dev/null 2>&1
  ab::schema::new tdot
  ab::schema::field tdot "db.host" required
  declare -A dtd=([db.host]="myhost")
  ab::schema::validate tdot dtd && echo VALID || echo INVALID
' 2>/dev/null)"
_t_eq "dotted field name validates" "${_T_R}" "VALID"

rm -rf "${_T_CANARY_DIR}"
_t_ok "canary directory cleaned up"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
