#!/usr/bin/env bash
# =============================================================================
# Test Suite: bench module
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

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import bench

_noop() { :; }
_slow() { sleep 0.05; }

printf '\n\033[1;33m── time_ms ──\033[0m\n'
_is_numeric() { [[ "$1" =~ ^[0-9]+$ ]]; }
ms="$(ab::bench::time_ms _noop)"
_t_true "time_ms: is numeric" _is_numeric "${ms}"

printf '\n\033[1;33m── run ──\033[0m\n'
output="$(ab::bench::run "noop-5x" 5 _noop)"
_t_true "run: output contains noop-5x" grep -q "noop-5x" <<<"${output}"
_t_true "run: output contains iters=5" grep -q "iters=5" <<<"${output}"
_t_true "run: output contains avg=" grep -q "avg=" <<<"${output}"

printf '\n\033[1;33m── stats ──\033[0m\n'
stats_out="$(ab::bench::stats "test-stats" 10 20 15 12 18)"
_t_true "stats: contains min=" grep -q "min=" <<<"${stats_out}"
_t_true "stats: contains max=" grep -q "max=" <<<"${stats_out}"
_t_true "stats: contains avg=" grep -q "avg=" <<<"${stats_out}"
_t_true "stats: contains n=5" grep -q "n=5" <<<"${stats_out}"

printf '\n\033[1;33m── baseline + assert_faster ──\033[0m\n'
ab::bench::baseline "noop" _slow 2>/dev/null
_t_true "assert_faster: noop is faster than slow" ab::bench::assert_faster "noop" _noop

printf '\n\033[1;33m── warmup ──\033[0m\n'
ab::bench::warmup 3 _noop
_t_ok "warmup 3x: no error"

# ---------------------------------------------------------------------------
# Batch-6 hardening (2.3.23): usage gates instead of raw "$2: unbound
# variable" deaths under `set -u`.
# ---------------------------------------------------------------------------
_t_set_e_message() {
  local name="$1" want="$2" prelude="$3" call="$4"
  local childf out
  childf="$(mktemp /tmp/ab_sete_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf '%s\n' "${prelude}"
    printf '%s 2>&1 || true\n' "${call}"
    printf 'echo SETE-CHILD-DONE\n'
  } >"${childf}"
  out="$(bash "${childf}" 2>/dev/null || true)"
  rm -f "${childf}"
  if [[ "${out}" == *"${want}"* ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "${want}" "designed message missing"
  fi
}

printf '\n\033[1;33m── usage gates (2.3.23) ──\033[0m\n'
_t_set_e_message "run: missing args -> usage line" \
  "usage: ab::bench::run" "ab::import bench >/dev/null 2>&1" "ab::bench::run"
_t_set_e_message "run: non-numeric ITERATIONS rejected" \
  "ITERATIONS must be a number" "ab::import bench >/dev/null 2>&1" "ab::bench::run t abc _noop"
_t_set_e_message "compare: too-few args -> usage line" \
  "usage: ab::bench::compare" "ab::import bench >/dev/null 2>&1" "ab::bench::compare a _noop b"
_t_set_e_message "warmup: missing args -> usage line" \
  "usage: ab::bench::warmup" "ab::import bench >/dev/null 2>&1" "ab::bench::warmup"
_t_set_e_message "baseline: missing args -> usage line" \
  "usage: ab::bench::baseline" "ab::import bench >/dev/null 2>&1" "ab::bench::baseline"
_t_set_e_message "assert_faster: missing args -> usage line" \
  "usage: ab::bench::assert_faster" "ab::import bench >/dev/null 2>&1" "ab::bench::assert_faster"

_UGRC=0
ab::bench::run >/dev/null 2>&1 || _UGRC=$?
_t_eq "run: usage gate returns rc=1" "1" "${_UGRC}"

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
