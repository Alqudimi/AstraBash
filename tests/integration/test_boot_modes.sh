#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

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
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Consolidate fast-mode tests into ONE subshell to minimize spawn cost (~2.4s per spawn)
_t_hdr "fast boot mode: str, idempotency, AB_ROOT_DIR, AB_VERSION, double-source"
fast_out="$(AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 bash -c "
  source '${AB_ROOT_DIR}/astrabash.sh'
  ab::import str
  trim_result=\$(ab::str::trim '  hello  ')
  upper_result=\$(ab::str::upper hello)
  printf 'trim:%s\n' \"\${trim_result}\"
  printf 'upper:%s\n' \"\${upper_result}\"
  printf 'version:%s\n' \"\${AB_VERSION}\"
  printf 'root_dir:%s\n' \"\${AB_ROOT_DIR}\"
  source '${AB_ROOT_DIR}/astrabash.sh'
  ab::import str; ab::import str
  printf 'double_src:ok\n'
" 2>/dev/null)"

trim_got="$(printf '%s' "${fast_out}" | grep '^trim:' | cut -d: -f2)"
upper_got="$(printf '%s' "${fast_out}" | grep '^upper:' | cut -d: -f2)"
version_got="$(printf '%s' "${fast_out}" | grep '^version:' | cut -d: -f2)"
root_got="$(printf '%s' "${fast_out}" | grep '^root_dir:' | cut -d: -f2)"
double_got="$(printf '%s' "${fast_out}" | grep '^double_src:' | cut -d: -f2)"

_t_eq "fast: str::trim works" "hello" "${trim_got}"
_t_eq "fast: str::upper works" "HELLO" "${upper_got}"
_t_true "fast: AB_VERSION is 2.x.x" bash -c "[[ '${version_got}' =~ ^2\. ]]"
_t_true "fast: AB_ROOT_DIR is directory" bash -c "[[ -d '${root_got}' ]]"
_t_eq "fast: double-source safe" "ok" "${double_got}"

# Consolidate minimal-mode tests
_t_hdr "minimal boot mode: kernel-only, no pre-loaded modules"
minimal_out="$(AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 bash -c "
  source '${AB_ROOT_DIR}/astrabash.sh'
  printf 'version:%s\n' \"\${AB_VERSION}\"
  ab::registry::is_loaded str 2>/dev/null && printf 'str_loaded:yes\n' || printf 'str_loaded:no\n'
" 2>/dev/null)"
min_ver="$(printf '%s' "${minimal_out}" | grep '^version:' | cut -d: -f2)"
str_loaded="$(printf '%s' "${minimal_out}" | grep '^str_loaded:' | cut -d: -f2)"
_t_true "minimal: boots with version" bash -c "[[ -n '${min_ver}' ]]"
_t_eq "minimal: str not pre-loaded" "no" "${str_loaded}"

# Consolidate scan-mode tests
_t_hdr "scan boot mode: module discovery + explicit import"
scan_out="$(AB_BOOT_MODE=scan AB_PLUGINS_ENABLED=0 bash -c "
  source '${AB_ROOT_DIR}/astrabash.sh'
  ab::import str
  printf 'upper:%s\n' \"\$(ab::str::upper hello)\"
  ab::import math
  printf 'add:%s\n' \"\$(ab::math::add 3 4)\"
" 2>/dev/null)"
scan_upper="$(printf '%s' "${scan_out}" | grep '^upper:' | cut -d: -f2)"
scan_add="$(printf '%s' "${scan_out}" | grep '^add:' | cut -d: -f2)"
_t_eq "scan: str::upper works" "HELLO" "${scan_upper}"
_t_eq "scan: math::add works" "7" "${scan_add}"

# Preload mode
_t_hdr "preload boot mode: stubs installed at boot"
preload_out="$(AB_BOOT_MODE=preload AB_PLUGINS_ENABLED=0 AB_AUTOLOAD_STUBS=1 bash -c "
  source '${AB_ROOT_DIR}/astrabash.sh'
  printf 'trim:%s\n' \"\$(ab::str::trim '  preload  ')\"
" 2>/dev/null)"
preload_trim="$(printf '%s' "${preload_out}" | grep '^trim:' | cut -d: -f2)"
_t_eq "preload: str::trim via stub" "preload" "${preload_trim}"

# Zsh compatibility
_t_hdr "Zsh compatibility"
if command -v zsh &>/dev/null; then
  zsh_out="$(AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 zsh -c "
    source '${AB_ROOT_DIR}/astrabash.sh'
    ab::import str
    ab::str::trim '  zsh_hello  '
  " 2>/dev/null)"
  _t_eq "zsh: str::trim works" "zsh_hello" "${zsh_out}"
else
  _t_ok "zsh not available — skipped"
fi

# ab::doctor (single spawn)
_t_hdr "ab::doctor health check"
doctor_rc=0
AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 bash -c \
  "source '${AB_ROOT_DIR}/astrabash.sh'; ab::doctor" \
  >/dev/null 2>&1 || doctor_rc=$?
_t_eq "ab::doctor exits 0" "0" "${doctor_rc}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
