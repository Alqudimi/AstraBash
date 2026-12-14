#!/usr/bin/env bash
# =============================================================================
# Test Suite: store module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import store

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

TEST_STORE="test_store_$$"

# ---------------------------------------------------------------------------
_t_hdr "Open / set / get"

ab::store::open "${TEST_STORE}"
ab::store::set "key1" "value1" 0 "${TEST_STORE}"
V="$(ab::store::get "key1" "${TEST_STORE}")"
_t_eq "set/get basic" "value1" "${V}"

ab::store::set "key2" "hello world" 0 "${TEST_STORE}"
V2="$(ab::store::get "key2" "${TEST_STORE}")"
_t_eq "set/get with spaces" "hello world" "${V2}"

ab::store::set "key3" "" 0 "${TEST_STORE}"
V3="$(ab::store::get "key3" "${TEST_STORE}" 2>/dev/null)"
_t_eq "set/get empty value" "" "${V3}"

# ---------------------------------------------------------------------------
_t_hdr "Has / delete"

_t_true "has: existing key" ab::store::has "key1" "${TEST_STORE}"
_t_false "has: missing key" ab::store::has "nonexistent_key_xyz" "${TEST_STORE}"

ab::store::delete "key1" "${TEST_STORE}"
_t_false "has: after delete" ab::store::has "key1" "${TEST_STORE}"

# ---------------------------------------------------------------------------
_t_hdr "Keys / count"

ab::store::clear "${TEST_STORE}"
ab::store::set "a" "1" 0 "${TEST_STORE}"
ab::store::set "b" "2" 0 "${TEST_STORE}"
ab::store::set "c" "3" 0 "${TEST_STORE}"

COUNT="$(ab::store::count "${TEST_STORE}")"
_t_eq "count: 3 keys" "3" "${COUNT}"

KEYS="$(ab::store::keys "${TEST_STORE}")"
[[ "${KEYS}" == *"a"* ]] && _t_ok "keys: contains 'a'" || _t_fail "keys: contains 'a'"
[[ "${KEYS}" == *"b"* ]] && _t_ok "keys: contains 'b'" || _t_fail "keys: contains 'b'"

# ---------------------------------------------------------------------------
_t_hdr "Increment / decrement"

ab::store::clear "${TEST_STORE}"
ab::store::set "counter" "10" 0 "${TEST_STORE}"
ab::store::incr "counter" 5 "${TEST_STORE}"
_t_eq "incr by 5" "15" "$(ab::store::get "counter" "${TEST_STORE}")"

ab::store::decr "counter" 3 "${TEST_STORE}"
_t_eq "decr by 3" "12" "$(ab::store::get "counter" "${TEST_STORE}")"

ab::store::incr "new_counter" 1 "${TEST_STORE}"
_t_eq "incr from zero" "1" "$(ab::store::get "new_counter" "${TEST_STORE}")"

# ---------------------------------------------------------------------------
_t_hdr "Append"

ab::store::clear "${TEST_STORE}"
ab::store::append "list" "first" " " "${TEST_STORE}"
ab::store::append "list" "second" " " "${TEST_STORE}"
ab::store::append "list" "third" " " "${TEST_STORE}"
_t_eq "append joins with separator" "first second third" "$(ab::store::get "list" "${TEST_STORE}")"

# ---------------------------------------------------------------------------
_t_hdr "TTL"

ab::store::set "expiring" "value" 1 "${TEST_STORE}"
_t_true "has: before expiry" ab::store::has "expiring" "${TEST_STORE}"
sleep 2
_t_false "has: after expiry" ab::store::has "expiring" "${TEST_STORE}"

# Non-expiring key
ab::store::set "permanent" "data" 0 "${TEST_STORE}"
TTL="$(ab::store::ttl_get "permanent" "${TEST_STORE}")"
_t_eq "ttl_get: no TTL returns -1" "-1" "${TTL}"

# ---------------------------------------------------------------------------
_t_hdr "Transactions"

ab::store::clear "${TEST_STORE}"
ab::store::set "pre_tx" "original" 0 "${TEST_STORE}"

ab::store::transaction_begin
ab::store::set "pre_tx" "modified" 0 "${TEST_STORE}"
ab::store::set "new_in_tx" "new" 0 "${TEST_STORE}"
ab::store::transaction_rollback 2>/dev/null

# After rollback, changes should not be applied
_t_eq "rollback: pre_tx unchanged" "original" "$(ab::store::get "pre_tx" "${TEST_STORE}")"
_t_false "rollback: new_in_tx not set" ab::store::has "new_in_tx" "${TEST_STORE}"

ab::store::transaction_begin
ab::store::set "tx_key" "tx_value" 0 "${TEST_STORE}"
ab::store::transaction_commit

_t_eq "commit: tx_key persisted" "tx_value" "$(ab::store::get "tx_key" "${TEST_STORE}")"

# ---------------------------------------------------------------------------
_t_hdr "Clear / destroy"

ab::store::clear "${TEST_STORE}"
COUNT_AFTER="$(ab::store::count "${TEST_STORE}")"
_t_eq "clear removes all keys" "0" "${COUNT_AFTER}"

ab::store::destroy "${TEST_STORE}"
_t_false "destroy: store dir removed" test -d "${_AB_STORE_BASE_DIR}/${TEST_STORE}"

# ---------------------------------------------------------------------------
_t_hdr "Import (no-eval: file content must never execute)"

_IMP_DIR="$(mktemp -d /tmp/ab_store_imp.XXXXXX)"
_IMP_FILE="${_IMP_DIR}/import.env"
_IMP_MARKER="${_IMP_DIR}/pwned.marker"
cat >"${_IMP_FILE}" <<'EOF'
# comment line must be skipped

PLAIN=hello
SPACED=hello world   two
DQUOTED="double quoted"
SQUOTED='single quoted'
export EXPORTED=yes
EVIL=$(printf pwned > __MARKER__)
BACKTICK=`__MARKER__2`
INJ_KEY"; rm -rf __MARKER__3=naughty
EOF
sed -i "s|__MARKER__3|${_IMP_DIR}/m3|; s|__MARKER__2|${_IMP_MARKER}.bt|; s|__MARKER__|${_IMP_MARKER}|" "${_IMP_FILE}"

IMP_STORE="import_store_$$"
ab::store::open "${IMP_STORE}"
ab::store::import "${_IMP_FILE}" "${IMP_STORE}"

_t_eq "import: plain value" "hello" "$(ab::store::get PLAIN "${IMP_STORE}")"
_t_eq "import: spaces preserved verbatim" "hello world   two" "$(ab::store::get SPACED "${IMP_STORE}")"
_t_eq "import: double quotes stripped" "double quoted" "$(ab::store::get DQUOTED "${IMP_STORE}")"
_t_eq "import: single quotes stripped" "single quoted" "$(ab::store::get SQUOTED "${IMP_STORE}")"
_t_eq "import: export prefix handled" "yes" "$(ab::store::get EXPORTED "${IMP_STORE}")"

# THE SECURITY ASSERTION: embedded command substitutions / backticks must be
# stored LITERALLY and must NOT have been executed.
_t_eq "import: \$( ) stored literally, not executed" \
  '$(printf pwned > '"${_IMP_MARKER}"')' \
  "$(ab::store::get EVIL "${IMP_STORE}")"
[[ ! -e "${_IMP_MARKER}" ]] && _t_ok "security: \$( ) did NOT execute" || _t_fail "security: \$( ) did NOT execute" "no marker file" "marker exists"
[[ ! -e "${_IMP_MARKER}.bt" ]] && _t_ok "security: backticks did NOT execute" || _t_fail "security: backticks did NOT execute" "no marker" "marker exists"
[[ ! -e "${_IMP_DIR}/m3" ]] && _t_ok "security: injection via key did NOT execute" || _t_fail "security: injection via key did NOT execute" "no marker" "marker exists"
_ab_hostile_key='INJ_KEY"; rm -rf '"${_IMP_DIR}"'/m3'
_ab_inj_val="$(ab::compat::assoc_get _AB_STORE_L1 "${IMP_STORE}:${_ab_hostile_key}" 2>/dev/null || printf '')"
_t_eq "security: hostile key stored as plain data" "naughty" "${_ab_inj_val}"

rm -rf "${_IMP_DIR}"
ab::store::destroy "${IMP_STORE}" 2>/dev/null || true

# ---------------------------------------------------------------------------
_t_hdr "set -e robustness: L2 reads degrade instead of aborting (2.3.8)"

# Deterministic reproduction of the TOCTOU-class abort: `head` is mocked
# to fail while the L2 file exists. Pre-fix, the unguarded substitution
# (expiry/value reads) killed the whole script under set -e; the fixed
# code degrades to empty expiry/value and keeps going. Every snippet
# runs in a REAL set -euo pipefail shell: PASS = exit 0 (a documented
# rc-1 contract is fine — aborting the caller is not).

_ab_store_sete_body() { # _ab_store_sete_body BODY — exit 0 = survived
  AB_ROOT_DIR="${AB_ROOT_DIR}" AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 \
    bash -c '
set -euo pipefail
source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import store 2>/dev/null
head() { return 1; }
ab::store::destroy sete1 >/dev/null 2>&1 || true
ab::store::open sete1 >/dev/null 2>&1
ab::store::set k1 v1 >/dev/null 2>&1
'"$1"'
ab::store::destroy sete1 >/dev/null 2>&1 || true
exit 0
' >/dev/null 2>&1
}

_t_eq "store: get() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::get k1 >/dev/null'; echo $? )"
_t_eq "store: keys() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::keys sete1 >/dev/null'; echo $? )"
_t_eq "store: values() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::values sete1 >/dev/null'; echo $? )"
_t_eq "store: dump() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::dump sete1 >/dev/null'; echo $? )"
_t_eq "store: ttl_get() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::ttl_get k1 sete1 >/dev/null'; echo $? )"
_t_eq "store: evict_expired() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::evict_expired sete1 >/dev/null'; echo $? )"
_t_eq "store: export() survives failing L2 head under set -e" "0" \
  "$( _ab_store_sete_body 'ab::store::export sete1 >/dev/null'; echo $? )"

ab::store::destroy sete1 >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): list_stores() must always
# end rc=0 (a dir removed between glob and -d check returned 1 before).
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/store/store.sh"
  ab::store::list_stores >/dev/null || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "store::list_stores: bare call rc=0" || _t_fail "store::list_stores: rc" "0" "${_bare_rc}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
