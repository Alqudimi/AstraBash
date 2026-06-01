# Performance Tuning

Techniques for maximizing AstraBash script performance.

---

## Boot Mode Selection

The single biggest performance factor is boot mode:

| Mode | Boot Time | Use When |
|---|---|---|
| `ultra` | ~5ms | Pre-built cache exists, maximum performance |
| `minimal` | ~10ms | Only kernel needed, no modules |
| `fast` | ~50ms | Default, good balance |
| `preload` | ~200ms | Module-heavy scripts benefit from eager loading |
| `scan` | ~120ms | Development, after adding new modules |

```bash
# Select the optimal mode
export AB_BOOT_MODE=ultra    # best for production with pre-built cache
export AB_BOOT_MODE=minimal  # fastest for scripts that don't use modules

# Generate the ultra-mode cache
ab generate   # creates generated/manifests.cache + generated/autoload.map
```

### Profile Your Boot Time

```bash
AB_PROFILER_ENABLED=1 source astrabash.sh
# → [profiler] compat.sh: 2.3ms
# → [profiler] registry.sh: 1.8ms
# → ...
# → [profiler] TOTAL boot: 48ms

# Compare all modes
for mode in ultra minimal fast scan preload; do
  printf '%-12s: ' "${mode}"
  time AB_BOOT_MODE="${mode}" bash -c 'source astrabash.sh' 2>&1 | grep real
done
```

---

## Module Import Optimization

### Import Only What You Need

```bash
# ❌ SLOW: imports all modules
ab::import everything

# ✅ FAST: import only what you use
ab::import str arr log
```

### Lazy Import for Conditional Modules

```bash
process_with_notification() {
  # Import notify only if needed (lazy)
  if ab::capability::has notify; then
    ab::import notify   # imported once, cached on subsequent calls
    ab::notify::success "Done" "$1"
  fi
}
```

### Import Once in Shell Sessions

```bash
# For interactive shells: import at startup in .bashrc/.zshrc
source ~/astrabash/astrabash.sh
ab::import str log color arr   # frequently-used modules pre-loaded

# These are now instant for all subsequent commands
# ab::str::trim "  hello  " is as fast as a native function call
```

---

## Avoiding Subshell Overhead

Every `$()` command substitution creates a subshell. This is the most common performance bottleneck:

```bash
# ❌ SLOW: 3 subshells per loop iteration
for item in "${items[@]}"; do
  TRIMMED="$(ab::str::trim "${item}")"
  UPPER="$(ab::str::upper "${TRIMMED}")"
  RESULT="${RESULTS[@]} ${UPPER}"
done

# ✅ FAST: use output variables (no subshell)
for item in "${items[@]}"; do
  ab::str::trim_into TRIMMED "${item}"    # stores result in $TRIMMED
  ab::str::upper_into UPPER "${TRIMMED}"  # stores result in $UPPER
  RESULTS+=("${UPPER}")
done
```

### Profile Subshell Impact

```bash
ab::import bench

# Measure subshell overhead
subshell_version() {
  RESULT="$(ab::str::trim "  hello  ")"
}

nosubshell_version() {
  ab::str::trim_into RESULT "  hello  "
}

ab::bench::compare 10000 subshell_version nosubshell_version
# → subshell_version:   mean=0.8ms  total=8s
# → nosubshell_version: mean=0.01ms total=0.1s
# → Winner: nosubshell_version (80x faster)
```

---

## Associative Array Performance

```bash
# ❌ SLOW: uses a subshell to count
COUNT="$(echo "${#my_map[@]}")"  # or: COUNT=$(wc -l <<< "$(declare -p my_map)")

# ✅ FAST: compat layer, no subshell
ab::compat::assoc_count my_map COUNT   # COUNT=${COUNT} with no subshell fork

# ❌ SLOW: nested subshells for map operations
for key in $(ab::compat::assoc_keys my_map); do
  VALUE="$(ab::compat::assoc_get my_map "${key}")"
  echo "${key}=${VALUE}"
done

# ✅ FAST: use nameref or direct access
ab::compat::assoc_keys_into my_map KEYS   # no subshell
for key in "${KEYS[@]}"; do
  ab::compat::assoc_get_into my_map "${key}" VALUE   # no subshell
  echo "${key}=${VALUE}"
done
```

---

## String Processing at Scale

```bash
# ❌ SLOW: loop over lines with external commands
count_words() {
  local count=0
  while IFS=' ' read -r word; do
    count=$(( count + 1 ))
  done < <(tr ' ' '\n' <<< "${1}")
  echo "${count}"
}

# ✅ FAST: use awk/sed for bulk processing
count_words() {
  echo "${1}" | awk 'BEGIN{RS=" "} NF{count++} END{print count}'
}

# ✅ For AstraBash operations, mapfile + array operations are faster than loops
mapfile -t LINES < <(ab::str::lines "${LARGE_TEXT}")
ab::arr::filter_into LINES is_nonempty NONEMPTY_LINES
ab::arr::map_into NONEMPTY_LINES ab::str::trim TRIMMED_LINES
```

---

## Parallel Processing Performance

```bash
# ❌ SLOW: sequential processing
for file in "${FILES[@]}"; do
  process_file "${file}"
done

# ✅ FAST: parallel with worker pool
ab::task::set_max_jobs "$(nproc)"  # use all available CPUs
ab::task::run_parallel process_file "${FILES[@]}"
# → up to N-CPU speedup

# For I/O-bound work, more workers than CPUs can help
ab::task::set_max_jobs "$(( $(nproc) * 4 ))"
```

---

## Caching Expensive Operations

```bash
# Cache results that are expensive to compute
_HOSTNAME_CACHE=""
get_hostname() {
  if [[ -z "${_HOSTNAME_CACHE}" ]]; then
    _HOSTNAME_CACHE="$(hostname -f)"  # expensive: DNS lookup
  fi
  printf '%s' "${_HOSTNAME_CACHE}"
}

# Use the built-in cache module for TTL-based caching
ab::import cache

get_expensive_value() {
  local cache_key="my-expensive-key"

  if ab::cache::has "${cache_key}"; then
    ab::cache::get "${cache_key}"
    return
  fi

  local result
  result="$(compute_expensive_value)"   # only runs if cache miss
  ab::cache::set "${cache_key}" "${result}" 300   # cache for 5 minutes
  printf '%s' "${result}"
}
```

---

## Memory Efficiency

```bash
# ❌ SLOW: read entire large file into variable
BIG_FILE="$(cat /var/log/large.log)"   # allocates memory for whole file

# ✅ FAST: process line by line with streaming
while IFS= read -r line; do
  process_line "${line}"
done < /var/log/large.log

# Or with pipeline (but note: $() creates a subshell for the pipe)
# For very large files, use process substitution:
while IFS= read -r line; do
  process_line "${line}"
done < <(grep "ERROR" /var/log/large.log)
```

---

## Benchmarking Your Changes

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import bench log

# Establish a baseline
BASELINE_FILE="/tmp/astrabash-baseline.txt"

benchmark_critical_path() {
  # Replace with your actual hot path
  ab::str::trim "  hello  "
  ab::str::upper "world"
  ab::arr::contains ITEMS "needle"
}

ab::bench::run "critical-path" 10000 benchmark_critical_path

# Check for regression against saved baseline
if [[ -f "${BASELINE_FILE}" ]]; then
  BASELINE_MEAN="$(cat "${BASELINE_FILE}")"
  CURRENT_MEAN="$(ab::bench::get_stat "critical-path" mean)"

  REGRESSION_FACTOR=1.15  # allow up to 15% slower

  if (( $(echo "${CURRENT_MEAN} > ${BASELINE_MEAN} * ${REGRESSION_FACTOR}" | bc -l) )); then
    ab::log::error "PERFORMANCE REGRESSION!"
    ab::log::error "  Baseline: ${BASELINE_MEAN}ms"
    ab::log::error "  Current:  ${CURRENT_MEAN}ms"
    exit 1
  fi

  ab::log::success "Performance OK: ${CURRENT_MEAN}ms (baseline: ${BASELINE_MEAN}ms)"
else
  # Save new baseline
  ab::bench::get_stat "critical-path" mean > "${BASELINE_FILE}"
  ab::log::info "Baseline saved: $(cat "${BASELINE_FILE}")ms"
fi
```

---

## Quick Reference: Performance Checklist

- [ ] Use `AB_BOOT_MODE=ultra` in production (with pre-built cache)
- [ ] Import only modules you use (`ab::import str log` not `ab::import *`)
- [ ] Replace `$(subshell)` with `_into` variants in hot loops
- [ ] Use `ab::compat::assoc_count` (not `${#map[@]}`) for associative arrays
- [ ] Parallelize with `ab::task::run_parallel` for CPU/I/O-bound batch work
- [ ] Cache expensive computations with `ab::cache::set/get`
- [ ] Profile with `AB_PROFILER_ENABLED=1` to find bottlenecks
- [ ] Benchmark before/after changes with `ab::bench::run`

---

## See Also

- [Performance Guide](../docs/performance/index.md) — detailed profiling guide
- [bench module](../docs/api/modules/bench.md) — benchmarking API
- [task module](../docs/api/modules/task.md) — parallel task execution
