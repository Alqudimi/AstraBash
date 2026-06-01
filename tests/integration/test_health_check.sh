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

_t_hdr "Runtime directory structure"
_t_true "runtime/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/runtime' ]]"
_t_true "modules/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/modules' ]]"
_t_true "tests/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/tests' ]]"
_t_true "generated/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/generated' ]]"
_t_true "bin/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/bin' ]]"
_t_true "plugins/ exists" bash -c "[[ -d '${AB_ROOT_DIR}/plugins' ]]"

_t_hdr "Runtime subsystems all present"
for subsystem in compat registry error cache profiler events signal lock capability manifest resolver autoload plugin kernel; do
  f="${AB_ROOT_DIR}/runtime/${subsystem}.sh"
  if [[ -f "${f}" ]]; then
    _t_ok "runtime/${subsystem}.sh exists"
  else
    _t_fail "runtime/${subsystem}.sh exists" "file" "missing"
  fi
done

_t_hdr "Runtime subsystems: syntax valid (bash -n)"
for subsystem in compat registry error cache profiler events signal lock capability manifest resolver autoload plugin kernel; do
  f="${AB_ROOT_DIR}/runtime/${subsystem}.sh"
  [[ -f "${f}" ]] || continue
  if bash -n "${f}" 2>/dev/null; then
    _t_ok "syntax: runtime/${subsystem}.sh"
  else
    _t_fail "syntax: runtime/${subsystem}.sh" "valid" "syntax error"
  fi
done

_t_hdr "All modules have both manifest.sh and implementation"
while IFS= read -r mod_dir; do
  mod_name="$(basename "${mod_dir}")"
  if [[ -f "${mod_dir}/manifest.sh" ]]; then
    _t_ok "${mod_name}: manifest.sh present"
  else
    _t_fail "${mod_name}: manifest.sh present" "exists" "missing"
  fi
  if [[ -f "${mod_dir}/${mod_name}.sh" ]]; then
    _t_ok "${mod_name}: ${mod_name}.sh present"
  else
    _t_fail "${mod_name}: ${mod_name}.sh present" "exists" "missing"
  fi
done < <(find "${AB_ROOT_DIR}/modules" -mindepth 1 -maxdepth 1 -type d | sort)

_t_hdr "Module syntax valid (bash -n)"
while IFS= read -r -d '' sh_file; do
  if bash -n "${sh_file}" 2>/dev/null; then
    _t_ok "syntax: ${sh_file#${AB_ROOT_DIR}/}"
  else
    _t_fail "syntax: ${sh_file#${AB_ROOT_DIR}/}" "valid" "syntax error"
  fi
done < <(find "${AB_ROOT_DIR}/modules" -name "*.sh" -print0 2>/dev/null | sort -z)

_t_hdr "Generated assets present and non-empty"
for asset in autoload.map index.sh; do
  apath="${AB_ROOT_DIR}/generated/${asset}"
  if [[ -f "${apath}" && -s "${apath}" ]]; then
    _t_ok "generated/${asset} exists and non-empty"
  else
    _t_fail "generated/${asset} exists and non-empty" "present" "missing or empty"
  fi
done

_t_hdr "Autoload map: entry count"
map_count="$(grep -c '|' "${AB_ROOT_DIR}/generated/autoload.map" 2>/dev/null || echo 0)"
_t_true "autoload.map has >100 entries" bash -c "[[ ${map_count} -gt 100 ]]"

_t_hdr "bin/ab is executable"
_t_true "bin/ab is executable" bash -c "[[ -x '${AB_ROOT_DIR}/bin/ab' ]]"

_t_hdr "bin/ab --version works"
ver_out="$(bash "${AB_ROOT_DIR}/bin/ab" version 2>/dev/null || true)"
_t_true "bin/ab version: non-empty output" bash -c "[[ -n '${ver_out}' ]]"
_t_true "bin/ab version: contains version string" bash -c "[[ '${ver_out}' == *'AstraBash'* || '${ver_out}' == *'2.'* ]]"

_t_hdr "Makefile present and valid"
_t_true "Makefile exists" bash -c "[[ -f '${AB_ROOT_DIR}/Makefile' ]]"
_t_true "Makefile has test target" bash -c "grep -q '^test:' '${AB_ROOT_DIR}/Makefile'"
_t_true "Makefile has help target" bash -c "grep -q '^help:' '${AB_ROOT_DIR}/Makefile'"

_t_hdr "Registry: all modules registered"
module_count="$(ab::registry::list_modules | wc -w | tr -d ' ')"
_t_true "registry: >=20 modules registered" bash -c "[[ ${module_count} -ge 20 ]]"

_t_hdr "No circular dependencies"
_t_true "resolver::check_cycles clean" ab::resolver::check_cycles

_t_hdr "Boot events fired"
hist="$(ab::events::history 100)"
_t_true "BOOT_START emitted" bash -c "[[ '${hist}' == *'BOOT_START'* ]]"
_t_true "BOOT_COMPLETE emitted" bash -c "[[ '${hist}' == *'BOOT_COMPLETE'* ]]"

_t_hdr "Cache subsystem operational"
ab::cache::set "health_check_key" "health_check_val"
got="$(ab::cache::get "health_check_key")"
_t_eq "cache set/get works" "health_check_val" "${got}"
ab::cache::delete "health_check_key"

_t_hdr "Lock dir accessible"
export AB_LOCK_DIR="/tmp/astrabash.locks.health.$$"
source "${AB_ROOT_DIR}/runtime/lock.sh" 2>/dev/null || true
ab::lock::acquire "health_check_lock" 5
_t_ok "lock acquired"
ab::lock::release "health_check_lock"
_t_ok "lock released"
ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}" 2>/dev/null || true

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
