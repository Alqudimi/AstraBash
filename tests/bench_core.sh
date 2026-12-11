#!/usr/bin/env bash
# =============================================================================
# AstraBash Core Benchmarks
# =============================================================================
# Measures fundamental runtime performance: boot time, string ops, array ops,
# cache read/write, event dispatch, and registry lookups.
#
# Usage:
#   bash tests/bench_core.sh
#   bash tests/bench_core.sh --runs 10    # override run count
#   bash tests/bench_core.sh --quiet      # minimal output
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# ---------------------------------------------------------------------------
# Parse args
# ---------------------------------------------------------------------------
_RUNS=5
_QUIET=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --runs)
      _RUNS="$2"
      shift
      ;;
    --quiet) _QUIET=1 ;;
    *) ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
_C_CYAN="\033[1;36m"
_C_GREEN="\033[0;32m"
_C_YELLOW="\033[0;33m"
_C_GRAY="\033[0;90m"
_C_RESET="\033[0m"

_now_ms() {
  if [[ "${BASH_VERSINFO[0]:-0}" -ge 5 ]]; then
    local _er="${EPOCHREALTIME}"
    printf '%d' "$((${_er/./} / 1000))"
  else
    date +%s%3N 2>/dev/null || printf '%d' "$(($(date +%s) * 1000))"
  fi
}

_bench() {
  local label="$1" runs="${2:-${_RUNS}}"
  shift 2
  local total=0 min=99999 max=0 i t0 t1 elapsed
  for ((i = 0; i < runs; i++)); do
    t0="$(_now_ms)"
    "$@" >/dev/null 2>&1 || true
    t1="$(_now_ms)"
    elapsed=$((t1 - t0))
    total=$((total + elapsed))
    ((elapsed < min)) && min=$elapsed
    ((elapsed > max)) && max=$elapsed
  done
  local avg=$((total / runs))
  if [[ "${_QUIET}" == "0" ]]; then
    # >&2: the progress table must NOT mix into stdout — callers capture
    # the function's stdout as the numeric average (ms_xxx=$(_bench ...)).
    printf '  %-45s  avg=%4dms  min=%4dms  max=%4dms\n' \
      "${label}" "${avg}" "${min}" "${max}" >&2
  fi
  printf '%d' "${avg}"
}

_section() {
  # if-form: under `set -e`, a trailing `[[ ... ]] && cmd` returns 1 when the
  # guard is false (quiet mode) and aborts the whole benchmark run.
  if [[ "${_QUIET}" == "0" ]]; then
    printf '\n%b%s%b\n' "${_C_CYAN}" "$1" "${_C_RESET}"
  fi
}

_result() {
  local label="$1" ms="$2" threshold="$3"
  if ((ms <= threshold)); then
    [[ "${_QUIET}" == "0" ]] && printf '  %b✔%b %-45s  %dms (≤%dms)\n' \
      "${_C_GREEN}" "${_C_RESET}" "${label}" "${ms}" "${threshold}"
    return 0
  else
    [[ "${_QUIET}" == "0" ]] && printf '  %b✖%b %-45s  %dms (>%dms — slow)\n' \
      "${_C_YELLOW}" "${_C_RESET}" "${label}" "${ms}" "${threshold}"
    return 1
  fi
}

# ---------------------------------------------------------------------------
BENCH_PASSED=0
BENCH_FAILED=0
BENCH_WARNED=0

_check() {
  local label="$1" ms="$2" warn_ms="$3" fail_ms="${4:-0}"
  if ((fail_ms > 0 && ms > fail_ms)); then
    BENCH_FAILED=$((BENCH_FAILED + 1))
    printf '  \033[0;31m✖ FAIL\033[0m  %-40s %dms (limit: %dms)\n' "${label}" "${ms}" "${fail_ms}"
  elif ((ms > warn_ms)); then
    BENCH_WARNED=$((BENCH_WARNED + 1))
    printf '  \033[0;33m⚠ SLOW\033[0m  %-40s %dms (warn: %dms)\n' "${label}" "${ms}" "${warn_ms}"
  else
    BENCH_PASSED=$((BENCH_PASSED + 1))
    printf '  \033[0;32m✔ PASS\033[0m  %-40s %dms\n' "${label}" "${ms}"
  fi
}

# ---------------------------------------------------------------------------
printf '\n%b══ AstraBash Core Benchmarks ══%b\n' "${_C_CYAN}" "${_C_RESET}"
printf '%b  Runs per benchmark: %d%b\n\n' "${_C_GRAY}" "${_RUNS}" "${_C_RESET}"

# ---------------------------------------------------------------------------
_section "1. Boot Time"

_scan_boot() {
  AB_BOOT_MODE=scan AB_PLUGINS_ENABLED=0 bash -c \
    "source '${AB_ROOT_DIR}/astrabash.sh'" 2>/dev/null
}
_fast_boot() {
  AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 bash -c \
    "source '${AB_ROOT_DIR}/astrabash.sh'" 2>/dev/null
}
_minimal_boot() {
  AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 bash -c \
    "source '${AB_ROOT_DIR}/astrabash.sh'" 2>/dev/null
}
_ultra_boot() {
  AB_BOOT_MODE=ultra AB_PLUGINS_ENABLED=0 bash -c \
    "source '${AB_ROOT_DIR}/astrabash.sh'" 2>/dev/null
}

ms_scan=$(_bench "scan boot (rescan all manifests)" "${_RUNS}" _scan_boot)
ms_fast=$(_bench "fast boot (autoload.map)" "${_RUNS}" _fast_boot)
ms_minimal=$(_bench "minimal boot (kernel only)" "${_RUNS}" _minimal_boot)
ms_ultra=$(_bench "ultra boot (manifests.cache)" "${_RUNS}" _ultra_boot)

_check "boot: minimal" "${ms_minimal}" 200 1000
_check "boot: ultra" "${ms_ultra}" 300 1500
_check "boot: fast" "${ms_fast}" 400 2000
_check "boot: scan" "${ms_scan}" 800 4000

# ---------------------------------------------------------------------------
_section "2. String Operations"

# Source runtime for in-process benchmarks
AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import str 2>/dev/null || true

_bench_str_upper() {
  local i
  for ((i = 0; i < 1000; i++)); do ab::str::upper "hello world benchmark" >/dev/null; done
}
_bench_str_trim() {
  local i
  for ((i = 0; i < 1000; i++)); do ab::str::trim "  hello world  " >/dev/null; done
}
_bench_str_replace() {
  local i
  for ((i = 0; i < 1000; i++)); do ab::str::replace_all "hello world" "l" "L" >/dev/null; done
}
_bench_str_contains() {
  local i rc
  for ((i = 0; i < 1000; i++)); do ab::str::contains "hello world benchmark" "world" || true; done
}

ms_upper=$(_bench "str::upper ×1000" 3 _bench_str_upper)
ms_trim=$(_bench "str::trim ×1000" 3 _bench_str_trim)
ms_replace=$(_bench "str::replace_all ×1000" 3 _bench_str_replace)
ms_contains=$(_bench "str::contains ×1000" 3 _bench_str_contains)

_check "str::upper ×1000" "${ms_upper}" 2000 10000
_check "str::trim ×1000" "${ms_trim}" 2000 10000
_check "str::replace_all ×1000" "${ms_replace}" 2000 10000
_check "str::contains ×1000" "${ms_contains}" 1000 5000

# ---------------------------------------------------------------------------
_section "3. Array Operations"

ab::import arr 2>/dev/null || true

_bench_arr_push() {
  local -a arr=()
  local i
  for ((i = 0; i < 500; i++)); do ab::arr::push arr "item_${i}"; done
}
_bench_arr_contains() {
  local -a arr=(alpha beta gamma delta epsilon)
  local i
  for ((i = 0; i < 500; i++)); do ab::arr::contains arr "gamma" || true; done
}
_bench_arr_unique() {
  local -a arr=(a b a c b d c e a f b g)
  local i
  for ((i = 0; i < 200; i++)); do ab::arr::unique arr >/dev/null; done
}

ms_arr_push=$(_bench "arr::push ×500" 3 _bench_arr_push)
ms_arr_contains=$(_bench "arr::contains ×500" 3 _bench_arr_contains)
ms_arr_unique=$(_bench "arr::unique ×200" 3 _bench_arr_unique)

_check "arr::push ×500" "${ms_arr_push}" 2000 10000
_check "arr::contains ×500" "${ms_arr_contains}" 1000 5000
_check "arr::unique ×200" "${ms_arr_unique}" 1000 5000

# ---------------------------------------------------------------------------
_section "4. Cache (L1 in-memory)"

ab::cache::l1::flush 2>/dev/null || true

_bench_cache_set() {
  local i
  for ((i = 0; i < 500; i++)); do ab::cache::l1::set "key_${i}" "value_${i}"; done
}
_bench_cache_get() {
  local i
  for ((i = 0; i < 500; i++)); do ab::cache::l1::get "key_${i}" >/dev/null; done
}
_bench_cache_has() {
  local i
  for ((i = 0; i < 500; i++)); do ab::cache::l1::has "key_${i}" || true; done
}

# Pre-populate for get/has benchmarks
for ((i = 0; i < 500; i++)); do ab::cache::l1::set "key_${i}" "value_${i}"; done

ms_cache_set=$(_bench "l1::set ×500" 3 _bench_cache_set)
ms_cache_get=$(_bench "l1::get ×500" 3 _bench_cache_get)
ms_cache_has=$(_bench "l1::has ×500" 3 _bench_cache_has)

_check "cache l1::set ×500" "${ms_cache_set}" 500 5000
_check "cache l1::get ×500" "${ms_cache_get}" 200 2000
_check "cache l1::has ×500" "${ms_cache_has}" 200 2000

# ---------------------------------------------------------------------------
_section "5. Events (Dispatch)"

_bench_event_emit() {
  local i
  ab::events::on "bench.ev" "_bench_ev_handler" 2>/dev/null || true
  for ((i = 0; i < 200; i++)); do ab::events::emit "bench.ev" >/dev/null 2>&1 || true; done
}
_bench_ev_handler() { :; }

ms_events=$(_bench "events::emit ×200 (with 1 handler)" 3 _bench_event_emit)
_check "events::emit ×200" "${ms_events}" 1000 5000

# ---------------------------------------------------------------------------
_section "6. Registry Lookups"

_bench_registry_stats() {
  local i
  for ((i = 0; i < 500; i++)); do ab::registry::stats >/dev/null; done
}
_bench_registry_list() {
  local i
  for ((i = 0; i < 200; i++)); do ab::registry::list_modules >/dev/null; done
}

ms_reg_stats=$(_bench "registry::stats ×500" 3 _bench_registry_stats)
ms_reg_list=$(_bench "registry::list_modules ×200" 3 _bench_registry_list)

_check "registry::stats ×500" "${ms_reg_stats}" 1000 5000
_check "registry::list_modules ×200" "${ms_reg_list}" 500 3000

# ---------------------------------------------------------------------------
_section "7. Math Operations"

ab::import math 2>/dev/null || true

_bench_math() {
  local i
  for ((i = 0; i < 500; i++)); do
    ab::math::add 42 58 >/dev/null
    ab::math::pow 2 10 >/dev/null
    ab::math::clamp 15 0 10 >/dev/null
  done
}

ms_math=$(_bench "math ops ×500 (add+pow+clamp)" 3 _bench_math)
_check "math ops ×500" "${ms_math}" 2000 10000

# ---------------------------------------------------------------------------
_section "8. Format Operations"

ab::import format 2>/dev/null || true

_bench_format() {
  local i
  for ((i = 0; i < 500; i++)); do
    ab::format::bytes 1073741824 >/dev/null
    ab::format::number 1234567 >/dev/null
    ab::format::duration_s 3661 >/dev/null
    ab::format::percent 75 100 >/dev/null
  done
}

ms_format=$(_bench "format ops ×500 (bytes+number+duration+percent)" 3 _bench_format)
_check "format ops ×500" "${ms_format}" 2000 10000

# ---------------------------------------------------------------------------
printf '\n%b══ Benchmark Results ══%b\n' "${_C_CYAN}" "${_C_RESET}"
printf '  \033[0;32mPassed:  %d\033[0m\n' "${BENCH_PASSED}"
printf '  \033[0;33mWarned:  %d\033[0m\n' "${BENCH_WARNED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${BENCH_FAILED}"
printf '\n'

if [[ "${BENCH_FAILED}" -gt 0 ]]; then
  printf '\033[0;31mSome benchmarks exceeded hard limits.\033[0m\n\n'
  exit 1
fi

if [[ "${BENCH_WARNED}" -gt 0 ]]; then
  printf '\033[0;33mSome benchmarks are slow but within limits.\033[0m\n\n'
fi

printf '\033[0;32mAll benchmarks within limits.\033[0m\n\n'
