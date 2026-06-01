# Performance Guide

Deep coverage of AstraBash performance: boot modes, profiling, benchmarking, optimization patterns, and regression detection.

---

## Overview

AstraBash is designed for production use where performance matters. The framework achieves this through:

- **Lazy loading** — modules load only when first imported
- **Four boot modes** — trade startup cost for feature availability
- **Cached autoload map** — O(1) function-to-module lookup
- **Zero-subshell compat layer** — cross-shell operations without process spawns
- **File-based state** — cross-process communication without polling overhead

---

## Boot Modes

Set `AB_BOOT_MODE` **before** sourcing `astrabash.sh`:

```bash
export AB_BOOT_MODE=fast
source astrabash.sh
```

| Mode | Bare Metal | Replit/Cloud | Behavior |
|---|---|---|---|
| `ultra` | **~5ms** | ~2.1s | Zero-find: reads only `manifests.cache` + `autoload.map` |
| `minimal` | **~10ms** | ~0.1s | Kernel only — no modules, no plugins loaded |
| `fast` | **~50ms** | ~2.4s | Reads `generated/autoload.map` for lazy on-demand loading |
| `scan` | **~120ms** | ~2.9s | Re-scans all `manifest.sh` files — rebuilds registry |
| `preload` | **~200ms** | ~3.5s | `fast` + eagerly sources all non-lazy modules |

> **Cloud note:** The high Replit times reflect subshell spawn overhead (~50ms/spawn on containerized Linux), not AstraBash itself. On physical hardware or in long-running processes, these times are 10–50× lower.

### Choosing the Right Mode

```bash
# Interactive shell usage (balance of speed and features)
export AB_BOOT_MODE=fast

# Minimal utility scripts — only need lock or signal
export AB_BOOT_MODE=minimal
ab::import lock   # import only what this script needs

# After adding a new module (rebuild registry)
export AB_BOOT_MODE=scan

# Production scripts that use many modules (pay boot cost once)
export AB_BOOT_MODE=preload

# Maximum speed — use when manifests.cache exists and is current
export AB_BOOT_MODE=ultra
```

### Generating the Autoload Map

`fast` and `ultra` modes require `generated/autoload.map` and `generated/manifests.cache`:

```bash
# Generate both
bash bin/ab generate

# Verify generation succeeded
ab::registry::list_modules | wc -w   # should be 29+
```

If the map is missing, the runtime silently falls back to `scan` mode and logs a warning to stderr.

---

## The Profiler

AstraBash has a built-in profiler that instruments every `ab::import` call.

### Enable Profiling

```bash
# Profile a full boot
AB_PROFILER_ENABLED=1 source astrabash.sh

# Profile a specific script
AB_PROFILER_ENABLED=1 bash my-script.sh

# Profile via CLI
ab profile my-script.sh
```

### Profiler API

```bash
# Checkpoint — record a named milestone with time-since-boot
ab::profiler::checkpoint "database_connected"
ab::profiler::checkpoint "data_loaded"

# Summary — one-liner boot summary (always available)
ab::profiler::summary
# → [profiler] boot=47ms modules=3 events=2

# Top N slowest operations
ab::profiler::top_n 5
# → 1. task      45ms
#    2. log       12ms
#    3. str        8ms
#    4. arr        5ms
#    5. math       3ms
```

### Interpreting Profiler Output

```
[profiler] Module load times:
  log      : 12ms   ← lightweight: no deps, no state
  str      : 8ms    ← lightweight: string ops only
  task     : 45ms   ← expensive: loads worker machinery
  total    : 67ms
```

If `task` dominates, consider:
1. Using `AB_BOOT_MODE=minimal` and importing `task` lazily
2. Pre-generating the autoload map for faster module resolution
3. Using `ab::task::run_parallel` instead of many individual `run_async` calls

---

## Benchmarking

### Quick Boot Benchmark

```bash
make benchmark
# Runs 5 cold boots and 5 fast boots, prints median time
```

### Full Advanced Benchmark Suite

```bash
make bench-advanced
# Covers:
#   boot times (all modes)
#   module load latency
#   str/math/arr/store/task under load
#   parallel task throughput
#   event throughput
#   lock contention
#   memory usage
```

### Manual Timing

```bash
# Time a single boot
time bash -c 'source astrabash.sh; ab::import log' 2>/dev/null

# Time fast boot
bash bin/ab generate 2>/dev/null
time bash -c 'AB_BOOT_MODE=fast source astrabash.sh; ab::import log' 2>/dev/null

# Time ultra boot
time bash -c 'AB_BOOT_MODE=ultra source astrabash.sh; ab::import log' 2>/dev/null
```

### Baseline Metrics (Physical Linux x86_64)

| Metric | Target | Notes |
|---|---|---|
| Minimal boot | < 10ms | Kernel + compat only |
| Fast boot | < 50ms | With autoload map |
| Ultra boot | < 5ms | Manifests.cache + map |
| `str::trim` (1000×) | < 200ms | Pure-shell, no subshells |
| `math::add` (500×) | < 100ms | Arithmetic only |
| `arr push/pop` (200×) | < 300ms | Array manipulation |
| 5 parallel tasks | < 500ms | Background job overhead |
| Module import (cached) | < 1ms | Load guard fast-path |
| Event emit (100×) | < 50ms | Pure-shell dispatch |
| Lock acquire/release (100×) | < 500ms | `mkdir` + `rm` each |

---

## Optimization Patterns

### 1. Batch All Imports at Script Top

```bash
#!/usr/bin/env bash
source astrabash.sh

# ✅ One-time resolution at startup
ab::import log str math arr task

# ❌ Scattered imports — each call incurs a map lookup
for file in "${files[@]}"; do
  ab::import str   # redundant after first call, but still a lookup
  ab::str::trim "${file}"
done
```

### 2. Avoid Subshells in Tight Loops

```bash
# ❌ Spawns a subshell for every element — very slow
for item in "${items[@]}"; do
  result=$(ab::str::upper "${item}")   # $() = subshell spawn
done

# ✅ Pure-bash where possible — zero subshells
ab::import str
for item in "${items[@]}"; do
  result="${item^^}"   # bash builtin, no spawn
done

# ✅ Or use arr::map — batched operation
ab::import arr str
ab::arr::map items ab::str::upper
```

### 3. Minimal Boot for Utility Scripts

```bash
#!/usr/bin/env bash
# Script that only needs string ops — never load task machinery
AB_BOOT_MODE=minimal
AB_PLUGINS_ENABLED=0
source /path/to/astrabash.sh

ab::import str   # only what this script needs — ~8ms load
```

### 4. Pre-generate Map in CI

```bash
# In .github/workflows/ci.yml (before tests):
- name: Generate autoload map
  run: bash bin/ab generate

- name: Run tests (fast boot)
  run: AB_BOOT_MODE=fast bash tests/runner.sh
```

### 5. Use `store` for Repeated Computations

```bash
ab::import store

compute_expensive_result() {
  local key="result_${1}"

  # Cache hit — return immediately
  if ab::store::has "${key}"; then
    ab::store::get "${key}"
    return 0
  fi

  # Cache miss — compute and cache
  local result
  result="$(expensive_computation "$1")"
  ab::store::set "${key}" "${result}" 3600   # cache for 1 hour
  printf '%s' "${result}"
}
```

### 6. Task Pooling for CPU-Bound Work

```bash
ab::import task

# ❌ Uncontrolled parallelism — spawns too many processes
for file in "${files[@]}"; do
  ab::task::run_async process_file "${file}"
done

# ✅ Controlled pool — respects CPU count
ab::task::set_max_jobs "$(nproc)"
printf '%s\n' "${files[@]}" | ab::task::run_pool "$(nproc)" process_file
```

### 7. Use `lock::with` for Auto-Release

```bash
# ❌ Lock held if function exits early
ab::lock::acquire "resource"
do_risky_work     # could exit non-zero
ab::lock::release "resource"   # never reached on failure!

# ✅ RAII-style — always released
ab::lock::with "resource" do_risky_work
```

---

## Regression Detection

Run benchmarks before and after a change to catch performance regressions:

```bash
# Capture baseline
make bench-advanced 2>&1 | tee /tmp/bench-before.txt

# Make your change...

# Compare
make bench-advanced 2>&1 | tee /tmp/bench-after.txt
diff /tmp/bench-before.txt /tmp/bench-after.txt
```

**Regression threshold:** A > 20% slowdown in any metric warrants investigation before merging.

### Automated Regression in CI

The benchmark workflow (`.github/workflows/benchmark.yml`) runs on every push to `main` and compares against the previous run. It posts a comment to pull requests when a metric regresses > 15%.

---

## Memory Usage

AstraBash uses shell variables for state — no heap allocation in the traditional sense. Key memory consumers:

| Component | Memory | Notes |
|---|---|---|
| Runtime kernel | ~500KB | 14 subsystems loaded |
| Each module | ~50–200KB | Depends on complexity |
| Task state | ~10KB/task | Files in `/tmp/astrabash.tasks.$$` |
| Lock state | ~1KB/lock | Directories in `$AB_LOCK_DIR` |
| Store | ~1KB/entry | In-memory assoc array |
| Autoload map | ~20KB | `generated/autoload.map` file |

To profile memory:
```bash
# Measure RSS after boot
bash -c '
  source astrabash.sh
  ab::import log str task arr
  cat /proc/$$/status | grep VmRSS
'
```

---

## Profiling Methodology

1. **Identify the bottleneck** using `ab::profiler::top_n 10`
2. **Isolate** the slow function in a benchmark loop
3. **Profile** with `bash -x` or `set -x` to see every executed line
4. **Measure** with `ab::compat::hrtime_ms` before/after
5. **Optimize** — common fixes:
   - Replace `$(...)` command substitution with pure-shell
   - Batch imports at startup
   - Use `minimal` boot mode
   - Cache results in `store`
6. **Verify** with `make bench-advanced` before/after

### Custom Profiling with `hrtime_ms`

```bash
ab::import str
ab::import log

_start=$(ab::compat::hrtime_ms)

for _ in {1..1000}; do
  ab::str::trim "  hello world  "
done

_elapsed=$(( $(ab::compat::hrtime_ms) - _start ))
ab::log::info "1000 trims took ${_elapsed}ms"
```

---

## See Also

- [Boot Sequence](../runtime/boot-sequence.md) — what happens during each boot mode
- [Profiling Guide](../profiling/index.md) — profiler API reference
- [Benchmarking](../../tests/bench_advanced.sh) — benchmark suite source
- [Performance: Makefile targets](../../Makefile) — `make benchmark`, `make bench-advanced`
