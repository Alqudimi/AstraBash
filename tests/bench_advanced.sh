#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/bench_advanced.sh
# =============================================================================
# Advanced benchmark suite: boot time, module load latency, I/O throughput,
# concurrency, and runtime overhead profiling.
# =============================================================================
set -euo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Memory guard (2.3.25): this suite was historically OOM-killed (exit 137) on
# limited-memory machines. Root cause — the arr::map bench called
# `ab::arr::map _bench_arr _double` with NO result array, and map's documented
# default is to write back in place, so every iteration doubled every element:
# 200 iterations = 2^200 chars per element (canary-reproduced 2026-12-18:
# RSS exploded past 4 GiB and the kernel killed the run). The benches now use
# dedicated result arrays; this ulimit bounds any future regression to a loud
# "memory exhausted" allocation error instead of a silent kernel OOM kill.
# 1 GiB is ample — each forked child gets its own address space under this
# limit (boot probe bash ≈10 MB, python3 crypto backend ≈30 MB, verified
# green against boot/crypto/store paths before wiring).
if ! ulimit -v 1048576 2>/dev/null; then
  printf '[bench] WARN: could not set the 1 GiB memory guard; running unbounded\n' >&2
fi

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import str
ab::import math
ab::import arr
ab::import store
ab::import crypto

_bench_ms() {
  if [[ "${BASH_VERSINFO[0]:-0}" -ge 5 ]]; then
    local raw="${EPOCHREALTIME/./}"
    printf '%s' "${raw:0:13}"
  else
    date +%s%3N
  fi
}

_bench_run() {
  local name="$1" iters="${2:-500}"
  shift 2
  local t0 t1 elapsed ips
  t0="$(_bench_ms)"
  local i=0
  while [[ "${i}" -lt "${iters}" ]]; do
    "$@" >/dev/null 2>&1 || true
    i=$((i + 1))
  done
  t1="$(_bench_ms)"
  elapsed=$((t1 - t0))
  if [[ "${elapsed}" -gt 0 ]]; then
    ips=$((iters * 1000 / elapsed))
  else
    ips="∞"
  fi
  printf "  %-44s  %5d iter  %5dms  %6s iter/s\n" \
    "${name}" "${iters}" "${elapsed}" "${ips}"
}

printf "\n"
printf "╔══════════════════════════════════════════════════════════════════╗\n"
printf "║          AstraBash Advanced Benchmarks                          ║\n"
printf "╚══════════════════════════════════════════════════════════════════╝\n\n"

printf "── Boot time ──\n"
for boot_mode in fast minimal scan; do
  t0="$(_bench_ms)"
  AB_BOOT_MODE="${boot_mode}" AB_PLUGINS_ENABLED=0 bash -c \
    "source '${AB_ROOT_DIR}/astrabash.sh'" 2>/dev/null
  t1="$(_bench_ms)"
  printf "  %-44s  %5d ms\n" "boot (mode=${boot_mode})" "$((t1 - t0))"
done

printf "\n── Module load latency ──\n"
for mod in str math arr json log fmt; do
  t0="$(_bench_ms)"
  for i in 1 2 3 4 5; do
    bash -c "AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 source '${AB_ROOT_DIR}/astrabash.sh'
             ab::import ${mod}" 2>/dev/null
  done
  t1="$(_bench_ms)"
  printf "  %-44s  avg %4d ms\n" "ab::import ${mod} (5 cold loads)" "$(((t1 - t0) / 5))"
done

printf "\n── String operations ──\n"
_bench_run "str::trim (medium string)" 1000 ab::str::trim "  hello world, this is a test  "
_bench_run "str::upper (10 chars)" 1000 ab::str::upper "helloworld"
_bench_run "str::lower (10 chars)" 1000 ab::str::lower "HELLOWORLD"
_bench_run "str::slug (phrase)" 500 ab::str::slug "Hello World Example"
_bench_run "str::contains (hit)" 1000 ab::str::contains "hello world" "world"
_bench_run "str::contains (miss)" 1000 ab::str::contains "hello world" "xyz"
_bench_run "str::replace_all" 500 ab::str::replace_all "aababcabc" "a" "z"
_bench_run "str::len" 1000 ab::str::len "hello world 123"
_bench_run "str::pad_left (20 cols)" 500 ab::str::pad_left "test" 20
_bench_run "str::truncate" 500 ab::str::truncate "a long string here" 8
_bench_run "str::is_empty: false" 1000 ab::str::is_empty "hello"
_bench_run "str::starts_with: true" 1000 ab::str::starts_with "hello" "hel"
_bench_run "str::ends_with: true" 1000 ab::str::ends_with "hello" "llo"

printf "\n── Math operations ──\n"
_bench_run "math::add" 1000 ab::math::add 12345 67890
_bench_run "math::sub" 1000 ab::math::sub 99999 12345
_bench_run "math::mul" 500 ab::math::mul 1234 5678
_bench_run "math::div" 500 ab::math::div 999999 7
_bench_run "math::mod" 1000 ab::math::mod 999 7
_bench_run "math::pow 2^20" 200 ab::math::pow 2 20
_bench_run "math::abs" 1000 ab::math::abs -42
_bench_run "math::max" 1000 ab::math::max 9 3 1 7 5
_bench_run "math::min" 1000 ab::math::min 9 3 1 7 5
_bench_run "math::clamp" 1000 ab::math::clamp 150 0 100
_bench_run "math::is_even" 1000 ab::math::is_even 42

printf "\n── Array operations ──\n"
declare -a _bench_arr=(alpha beta gamma delta epsilon zeta eta theta iota kappa)
# filter/map mutate their result array IN PLACE when no result name is given
# (documented arr contract). Benching them against _bench_arr itself meant
# every iteration grew the array — map doubled it — until the process was
# OOM-killed (2.3.25 root cause). Each mutating bench now targets a dedicated
# result array: _bench_arr stays constant across iterations, every benchmark
# measures the same workload, and the suite is safe on limited-memory hosts.
declare -a _bench_filter_out=() _bench_map_out=()
_bench_run "arr::contains (hit)" 500 ab::arr::contains "_bench_arr" "gamma"
_bench_run "arr::contains (miss)" 500 ab::arr::contains "_bench_arr" "omega"
_bench_run "arr::index_of (mid)" 500 ab::arr::index_of "_bench_arr" "delta"
_bench_run "arr::join" 500 ab::arr::join "_bench_arr" ","
_bench_run "arr::count" 1000 ab::arr::count "_bench_arr"
_bench_run "arr::first" 1000 ab::arr::first "_bench_arr"
_bench_run "arr::last" 1000 ab::arr::last "_bench_arr"
_is_long() { [[ ${#1} -gt 4 ]]; }
_bench_run "arr::filter (fn)" 200 ab::arr::filter "_bench_arr" "_is_long" "_bench_filter_out"
_double() { printf '%s%s' "$1" "$1"; }
_bench_run "arr::map (fn)" 200 ab::arr::map "_bench_arr" "_double" "_bench_map_out"

printf "\n── Crypto operations ──\n"
_bench_run "crypto::sha256" 100 ab::crypto::sha256 "hello world benchmark string"
_bench_run "crypto::base64_encode" 200 ab::crypto::base64_encode "hello world benchmark"
_bench_run "crypto::base64_decode" 200 ab::crypto::base64_decode "aGVsbG8gd29ybGQ="
_bench_run "crypto::uuid" 100 ab::crypto::uuid
_bench_run "crypto::random_hex 16" 100 ab::crypto::random_hex 16
_bench_run "crypto::random_hex 32" 100 ab::crypto::random_hex 32

printf "\n── Store I/O ──\n"
ab::store::open "bench_store"
_bench_store_set() { ab::store::set "bench_key" "bench_value" 0 "bench_store"; }
_bench_store_get() { ab::store::get "bench_key" "bench_store" >/dev/null; }
ab::store::set "bench_key" "bench_value" 0 "bench_store"
_bench_run "store::set (L1+L2)" 200 _bench_store_set
_bench_run "store::get (L1 hit)" 500 _bench_store_get
ab::store::destroy "bench_store"

printf "\n── Runtime overhead ──\n"
_bench_run "ab::import (cached: str)" 500 ab::import str
_bench_run "ab::import (cached: math)" 500 ab::import math
_bench_run "ab::loaded (true)" 1000 ab::loaded str
_bench_run "ab::available (true)" 1000 ab::available ab::str::trim
_bench_run "ab::available (false)" 1000 ab::available ab::nonexistent_fn_xyz
_bench_run "events::emit (no handlers)" 500 ab::events::emit "BENCH_EMPTY_EVENT"
_bench_run "registry::is_registered" 1000 ab::registry::is_registered str
_bench_run "registry::is_loaded" 1000 ab::registry::is_loaded str
_bench_run "compat::hrtime_ms" 500 ab::compat::hrtime_ms

printf "\n"
