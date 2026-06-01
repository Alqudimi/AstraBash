#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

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
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_false() {
  local n="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "All module manifests are valid"
MANIFEST_ERRORS=0
while IFS= read -r -d '' mf; do
  id="" version="" exports=""
  eval "$(bash -c "source '${mf}' 2>/dev/null
    printf 'id=%q; version=%q; exports=%q' \
      \"\${AB_MODULE_ID:-}\" \"\${AB_MODULE_VERSION:-}\" \"\${AB_MODULE_EXPORTS[*]:-}\"")"
  if [[ -z "${id}" || -z "${version}" || -z "${exports}" ]]; then
    printf '  INVALID: %s (id=%s ver=%s exports=%s)\n' "${mf}" "${id}" "${version}" "${exports}" >&2
    MANIFEST_ERRORS=$((MANIFEST_ERRORS + 1))
  fi
done < <(find "${AB_ROOT_DIR}/modules" -name "manifest.sh" -print0 2>/dev/null)
_t_eq "all manifests valid (0 errors)" "0" "${MANIFEST_ERRORS}"

_t_hdr "manifest::validate API"
_t_true "validate str manifest" ab::manifest::validate "${AB_ROOT_DIR}/modules/str/manifest.sh"
_t_true "validate math manifest" ab::manifest::validate "${AB_ROOT_DIR}/modules/math/manifest.sh"
_t_true "validate task manifest" ab::manifest::validate "${AB_ROOT_DIR}/modules/task/manifest.sh"
_t_false "validate nonexistent manifest fails" ab::manifest::validate "/nonexistent/path/manifest.sh"

_t_hdr "All manifest IDs are registered"
while IFS= read -r -d '' mf; do
  id=""
  eval "$(bash -c "source '${mf}' 2>/dev/null; printf 'id=%q' \"\${AB_MODULE_ID:-}\"")"
  [[ -z "${id}" ]] && continue
  if ab::registry::is_registered "${id}"; then
    _t_ok "registered: ${id}"
  else
    _t_fail "registered: ${id}" "registered" "not registered"
  fi
done < <(find "${AB_ROOT_DIR}/modules" -name "manifest.sh" -print0 2>/dev/null | sort -z)

_t_hdr "Module metadata accessible"
ab::import str
_t_true "str version set" bash -c "[[ -n '$(ab::registry::get_meta str version)' ]]"
_t_true "str description set" bash -c "[[ -n '$(ab::registry::get_meta str description)' ]]"
_t_eq "str lazy flag" "1" "$(ab::registry::get_meta str lazy)"

_t_hdr "Exports are registered in func map"
ab::import math
_t_true "ab::math::add in func map" ab::registry::func_registered "ab::math::add"
_t_eq "ab::math::add owner is math" "math" "$(ab::registry::func_owner "ab::math::add")"

_t_hdr "Manifest scan_dir"
tmp_scan_result="$(mktemp)"
ab::manifest::scan_dir "${AB_ROOT_DIR}/modules" 2>"${tmp_scan_result}" || true
scan_out="$(cat "${tmp_scan_result}")"
rm -f "${tmp_scan_result}"
_t_true "scan_dir produces output" bash -c "[[ -n '${scan_out}' ]]"
_t_true "scan_dir reports loaded count" bash -c "[[ '${scan_out}' == *'Scanned'* ]]"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
