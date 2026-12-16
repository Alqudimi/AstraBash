#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: bench — Micro-benchmarking utilities
# =============================================================================
[[ -n "${_AB_MOD_BENCH_LOADED:-}" ]] && return 0
_AB_MOD_BENCH_LOADED=1

# ---------------------------------------------------------------------------
# Internal: get milliseconds with sub-ms precision where available
# ---------------------------------------------------------------------------
_ab_bench_now_ms() {
  if [[ "${AB_SHELL:-bash}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    local er="${EPOCHREALTIME}"
    printf '%d' "$((${er/./} / 1000))"
  else
    printf '%d' "$(($(date +%s%N 2>/dev/null || date +%s000000000) / 1000000))"
  fi
}

_ab_bench_now_ns() {
  if [[ "${AB_SHELL:-bash}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    local er="${EPOCHREALTIME}"
    printf '%d' "${er/./}000"
  else
    date +%s%N 2>/dev/null || date +%s000000000
  fi
}

# ---------------------------------------------------------------------------
# ab::bench::time_ms CMD [ARGS...] — print elapsed milliseconds
# ---------------------------------------------------------------------------
ab::bench::time_ms() {
  local t0 t1
  t0="$(_ab_bench_now_ms)"
  "$@" >/dev/null 2>&1 || true
  t1="$(_ab_bench_now_ms)"
  printf '%d' "$((t1 - t0))"
}

# ---------------------------------------------------------------------------
# ab::bench::time_ns CMD [ARGS...] — print elapsed nanoseconds
# ---------------------------------------------------------------------------
ab::bench::time_ns() {
  local t0 t1
  t0="$(_ab_bench_now_ns)"
  "$@" >/dev/null 2>&1 || true
  t1="$(_ab_bench_now_ns)"
  printf '%d' "$((t1 - t0))"
}

# ---------------------------------------------------------------------------
# ab::bench::run NAME ITERATIONS CMD [ARGS...]
# Run CMD N times, print statistics (min/max/avg/total)
# ---------------------------------------------------------------------------
ab::bench::run() {
  if (( $# < 2 )); then
    printf '[bench::run] usage: ab::bench::run NAME ITERATIONS CMD [ARGS...]\n' >&2
    return 1
  fi
  if [[ ! "${2}" =~ ^[0-9]+$ ]]; then
    printf '[bench::run] ITERATIONS must be a number, got: %s\n' "${2}" >&2
    return 1
  fi
  local name="$1" iters="$2"
  shift 2
  local times=() total=0 min=999999999 max=0

  local i elapsed
  for ((i = 0; i < iters; i++)); do
    elapsed="$(ab::bench::time_ms "$@")"
    times+=("${elapsed}")
    total=$((total + elapsed))
    if ((elapsed < min)); then
      min="${elapsed}"
    fi
    if ((elapsed > max)); then
      max="${elapsed}"
    fi
  done

  local avg
  if ((iters > 0)); then
    avg=$((total / iters))
  else
    avg=0
  fi

  printf '\033[1;36m[bench] %s\033[0m  iters=%d  min=%dms  max=%dms  avg=%dms  total=%dms\n' \
    "${name}" "${iters}" "${min}" "${max}" "${avg}" "${total}"
}

# ---------------------------------------------------------------------------
# ab::bench::warmup ITERATIONS CMD [ARGS...] — run N warm-up iterations
# ---------------------------------------------------------------------------
ab::bench::warmup() {
  if (( $# < 2 )); then
    printf '[bench::warmup] usage: ab::bench::warmup ITERATIONS CMD [ARGS...]\n' >&2
    return 1
  fi
  if [[ ! "${1}" =~ ^[0-9]+$ ]]; then
    printf '[bench::warmup] ITERATIONS must be a number, got: %s\n' "${1}" >&2
    return 1
  fi
  local iters="$1"
  shift
  local i
  for ((i = 0; i < iters; i++)); do
    "$@" >/dev/null 2>&1 || true
  done
}

# ---------------------------------------------------------------------------
# ab::bench::compare NAME_A CMD_A -- NAME_B CMD_B [ITERATIONS]
# Compare two commands and print which is faster
# ---------------------------------------------------------------------------
ab::bench::compare() {
  if (( $# < 4 )); then
    printf '[bench::compare] usage: ab::bench::compare NAME_A CMD_A NAME_B CMD_B [ITERATIONS]\n' >&2
    return 1
  fi
  local name_a="$1" cmd_a="$2" name_b="$3" cmd_b="$4" iters="${5:-10}"
  if [[ ! "${iters}" =~ ^[0-9]+$ ]]; then
    printf '[bench::compare] ITERATIONS must be a number, got: %s\n' "${iters}" >&2
    return 1
  fi

  local total_a=0 total_b=0 i elapsed

  for ((i = 0; i < iters; i++)); do
    elapsed="$(ab::bench::time_ms "${cmd_a}")"
    total_a=$((total_a + elapsed))
    elapsed="$(ab::bench::time_ms "${cmd_b}")"
    total_b=$((total_b + elapsed))
  done

  local avg_a avg_b
  if ((iters > 0)); then
    avg_a=$((total_a / iters))
  else
    avg_a=0
  fi
  if ((iters > 0)); then
    avg_b=$((total_b / iters))
  else
    avg_b=0
  fi

  printf '\033[1;36m[bench::compare]\033[0m  iters=%d\n' "${iters}"
  printf '  \033[1m%-20s\033[0m  avg=%dms  total=%dms\n' "${name_a}" "${avg_a}" "${total_a}"
  printf '  \033[1m%-20s\033[0m  avg=%dms  total=%dms\n' "${name_b}" "${avg_b}" "${total_b}"

  if ((avg_a < avg_b)); then
    local pct
    if ((avg_b > 0)); then
      pct=$(((avg_b - avg_a) * 100 / avg_b))
    else
      pct=0
    fi
    printf '  \033[0;32m%s is faster by ~%d%%\033[0m\n' "${name_a}" "${pct}"
  elif ((avg_b < avg_a)); then
    local pct
    if ((avg_a > 0)); then
      pct=$(((avg_a - avg_b) * 100 / avg_a))
    else
      pct=0
    fi
    printf '  \033[0;32m%s is faster by ~%d%%\033[0m\n' "${name_b}" "${pct}"
  else
    printf '  \033[0;33mBoth are equal\033[0m\n'
  fi
}

# ---------------------------------------------------------------------------
# ab::bench::stats NAME VALUES... — compute and print stats for raw ms values
# ---------------------------------------------------------------------------
ab::bench::stats() {
  local name="$1"
  shift
  local values=("$@")
  local n="${#values[@]}"
  if ((n == 0)); then
    return 1
  fi

  local total=0 min="${values[0]}" max="${values[0]}" v
  for v in "${values[@]}"; do
    total=$((total + v))
    if ((v < min)); then
      min="${v}"
    fi
    if ((v > max)); then
      max="${v}"
    fi
  done

  local avg=$((total / n))

  # Standard deviation (integer approximation)
  local sum_sq=0 diff
  for v in "${values[@]}"; do
    diff=$((v - avg))
    sum_sq=$((sum_sq + diff * diff))
  done
  local variance=$((sum_sq / n))
  # Integer sqrt via Newton's method
  local s="${variance}" prev=0
  while ((s > 0 && s != prev)); do
    prev="${s}"
    s=$(((s + variance / s) / 2))
  done
  local stddev="${s}"

  printf '\033[1;36m[bench::stats] %s\033[0m  n=%d  min=%dms  max=%dms  avg=%dms  stddev=~%dms\n' \
    "${name}" "${n}" "${min}" "${max}" "${avg}" "${stddev}"
}

# ---------------------------------------------------------------------------
# ab::bench::report NAME ITERATIONS CMD [ARGS...] — verbose report to stdout
# ---------------------------------------------------------------------------
ab::bench::report() {
  if (( $# < 2 )); then
    printf '[bench::report] usage: ab::bench::report NAME ITERATIONS CMD [ARGS...]\n' >&2
    return 1
  fi
  if [[ ! "${2}" =~ ^[0-9]+$ ]]; then
    printf '[bench::report] ITERATIONS must be a number, got: %s\n' "${2}" >&2
    return 1
  fi
  local name="$1" iters="$2"
  shift 2
  local times=() i elapsed

  printf '\033[1m[bench] Running: %s\033[0m  (%d iterations)\n' "${name}" "${iters}"
  for ((i = 0; i < iters; i++)); do
    elapsed="$(ab::bench::time_ms "$@")"
    times+=("${elapsed}")
    printf '  run %3d: %dms\n' "$((i + 1))" "${elapsed}"
  done
  ab::bench::stats "${name}" "${times[@]}"
}

# ---------------------------------------------------------------------------
# ab::bench::baseline NAME CMD [ARGS...] — store baseline for later comparison
# ---------------------------------------------------------------------------
declare -gA _AB_BENCH_BASELINES=()

ab::bench::baseline() {
  if (( $# < 2 )); then
    printf '[bench::baseline] usage: ab::bench::baseline NAME CMD [ARGS...]\n' >&2
    return 1
  fi
  local name="$1"
  shift
  local ms
  ms="$(ab::bench::time_ms "$@")"
  _AB_BENCH_BASELINES["${name}"]="${ms}"
  printf '\033[2m[bench::baseline] %s = %dms\033[0m\n' "${name}" "${ms}" >&2
}

# ---------------------------------------------------------------------------
# ab::bench::assert_faster NAME CMD [ARGS...] — fail if slower than baseline
# ---------------------------------------------------------------------------
ab::bench::assert_faster() {
  if (( $# < 2 )); then
    printf '[bench::assert_faster] usage: ab::bench::assert_faster NAME CMD [ARGS...]\n' >&2
    return 1
  fi
  local name="$1"
  shift
  local baseline="${_AB_BENCH_BASELINES["${name}"]:-}"
  [[ -z "${baseline}" ]] && {
    printf '[bench::assert_faster] no baseline for %s\n' "${name}" >&2
    return 1
  }
  local ms
  ms="$(ab::bench::time_ms "$@")"
  if ((ms > baseline)); then
    printf '\033[0;31m[bench::assert_faster] FAIL: %s took %dms > baseline %dms\033[0m\n' \
      "${name}" "${ms}" "${baseline}" >&2
    return 1
  fi
  printf '\033[0;32m[bench::assert_faster] PASS: %s took %dms <= baseline %dms\033[0m\n' \
    "${name}" "${ms}" "${baseline}"
}
