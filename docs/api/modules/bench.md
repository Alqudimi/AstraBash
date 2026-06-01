# bench — Benchmarking

The `bench` module measures and compares performance of shell functions and scripts.

```bash
ab::import bench
```

---

## Running Benchmarks

### `ab::bench::run NAME N FUNCTION [ARGS...]`

Run FUNCTION N times and report statistics.

```bash
ab::bench::run "str::trim" 1000 ab::str::trim "  hello world  "
# Output:
# bench: str::trim — 1000 iterations
#   min:   0.042ms
#   max:   0.891ms
#   mean:  0.058ms
#   p50:   0.055ms
#   p95:   0.089ms
#   p99:   0.134ms
#   total: 58.3ms
```

### `ab::bench::run_bash NAME N SCRIPT`

Benchmark a bash snippet.

```bash
ab::bench::run_bash "array-create" 100 '
  declare -a arr
  for i in {1..100}; do
    arr+=("item_${i}")
  done
'
```

---

## Comparison

### `ab::bench::compare ITERATIONS FUNCTION_A FUNCTION_B [ARGS...]`

Compare two implementations.

```bash
trim_v1() { echo "${1#"${1%%[![:space:]]*}"}"; }
trim_v2() { ab::str::trim "$1"; }

ab::bench::compare 5000 trim_v1 trim_v2 "  hello world  "
# Output:
# bench: comparison (5000 iterations)
#   trim_v1:  mean=0.098ms  total=490ms
#   trim_v2:  mean=0.061ms  total=305ms
#   Winner: trim_v2 (1.6x faster)
```

### `ab::bench::compare_all ITERATIONS FUNCTIONS...`

Compare multiple implementations.

```bash
ab::bench::compare_all 1000 impl_a impl_b impl_c impl_d
```

---

## Timing Utilities

### `ab::bench::time FUNCTION [ARGS...]`

Time a single function call. Prints elapsed milliseconds.

```bash
MS="$(ab::bench::time expensive_operation arg1 arg2)"
ab::log::info "Took: ${MS}ms"
```

### `ab::bench::time_block LABEL`

Start timing a code block (call twice: start, stop).

```bash
ab::bench::time_block "database-query"
run_complex_query
ab::bench::time_block "database-query"   # → [bench] database-query: 145ms
```

### `ab::bench::start_timer NAME`

Start a named timer.

```bash
ab::bench::start_timer "boot"
source astrabash.sh
ab::bench::stop_timer "boot"   # → [bench] boot: 48ms
```

### `ab::bench::stop_timer NAME`

Stop timer and print elapsed.

---

## Boot Performance

```bash
# Benchmark AstraBash boot modes
ab::bench::boot_modes
# Output:
# Boot mode benchmark (5 samples each):
#   ultra:   mean=5.2ms   min=4.8ms   max=6.1ms
#   minimal: mean=10.4ms  min=9.8ms   max=11.2ms
#   fast:    mean=48.3ms  min=45.1ms  max=52.7ms
#   scan:    mean=118ms   min=112ms   max=127ms
#   preload: mean=197ms   min=189ms   max=215ms
```

---

## Reports

### `ab::bench::report NAME`

Print a full report for a named benchmark.

```bash
ab::bench::run "my-function" 1000 my_function
ab::bench::report "my-function"
```

### `ab::bench::export NAME FILE [FORMAT]`

Export benchmark results to file. Format: `text` (default), `csv`, `json`.

```bash
ab::bench::export "my-function" results.json json
```

---

## Regression Testing

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import bench log

# Run benchmark
ab::bench::run "str::trim" 5000 ab::str::trim "  test  "
MEAN="$(ab::bench::get_stat "str::trim" mean)"

# Compare against baseline
BASELINE=0.065  # ms — from previous release
THRESHOLD=1.2   # allow up to 20% slower

if (( $(echo "${MEAN} > ${BASELINE} * ${THRESHOLD}" | bc -l) )); then
  ab::log::error "REGRESSION: str::trim is ${MEAN}ms (baseline: ${BASELINE}ms)"
  exit 1
else
  ab::log::success "Performance OK: ${MEAN}ms (baseline: ${BASELINE}ms)"
fi
```

---

## See Also

- [Performance Guide](../../docs/performance/index.md) — full profiling and benchmarking guide
- [profiler API](../../wiki/Runtime-API-Reference.md#profiler) — boot time profiling
- [time module](time.md) — high-resolution timestamps
