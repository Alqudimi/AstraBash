#!/usr/bin/env bash
# =============================================================================
# Test Suite: runtime registry (module registration bookkeeping)
# =============================================================================
set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32mPASS\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31mFAIL\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_hdr() { printf '\n\033[1;36m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE=minimal source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/runtime/compat.sh"
source "${AB_ROOT_DIR}/runtime/registry.sh"

_t_hdr "registry basics"
_t_true "register a module" ab::registry::register_module "qa_reg_mod" "modules/qa_reg_mod"
_t_true "mark_loaded flips ts" ab::registry::mark_loaded "qa_reg_mod"
_reg_out="$(ab::registry::list_loaded)"
[[ "${_reg_out}" == *"qa_reg_mod"* ]] && _t_ok "module is loaded-listed" || _t_fail "module is loaded-listed" "qa_reg_mod in output" "${_reg_out:-(empty)}"

_t_hdr "set -e bare-call contract (2.3.11 regression)"
# list_loaded() must end rc=0 even when the LAST registered module has ts=0
# (trailing [[ ts != 0 ]] && printf made the loop return 1 and killed bare
# callers under set -e — scan_trailing_and 2026-12-15). register_module
# records ts=0, so a freshly registered module reproduces the state.
_bare_rc=0
bash -c 'set -euo pipefail
  cd '"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source astrabash.sh >/dev/null 2>&1 || true
  source runtime/compat.sh
  source runtime/registry.sh
  ab::registry::register_module qa_zero_ts modules/qa_zero_ts
  ab::registry::list_loaded >/dev/null || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "list_loaded: ts=0 entry rc=0 (was rc=1)" || _t_fail "list_loaded rc" "0" "${_bare_rc}"

_t_hdr "ts=0 modules are not listed as loaded"
out="$(bash -c 'cd '"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source astrabash.sh >/dev/null 2>&1 || true
  source runtime/compat.sh
  source runtime/registry.sh
  ab::registry::register_module qa_zero_ts modules/qa_zero_ts
  ab::registry::list_loaded')"
[[ "${out}" != *"qa_zero_ts"* ]] && _t_ok "ts=0 excluded from list_loaded" || _t_fail "ts=0 excluded" "not in output" "${out}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
