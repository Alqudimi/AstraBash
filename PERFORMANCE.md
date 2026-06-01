# AstraBash Performance Guide

Complete reference for understanding, measuring, and optimizing AstraBash performance.

---

## Boot Performance

### Boot Mode Comparison

| Mode | Bare Metal | Cloud/Container | Behavior |
|---|---|---|---|
| `fast` | < 50ms | ~2,400ms | Lazy loading via `autoload.map` |
| `minimal` | < 10ms | ~100ms | Kernel only — no modules |
| `scan` | < 80ms | ~2,900ms | Re-scans all manifests |
| `preload` | < 200ms | ~3,500ms | Eager-loads all non-lazy modules |
| `ultra` | < 5ms | ~80ms | Zero-subshell from `manifests.cache` |

> **Note:** Cloud environment overhead (~50ms per subshell spawn) dominates on Replit, GitHub Actions free tier, and similar platforms. On physical Linux hardware, all boot modes are dramatically faster.

### Choosing the Right Boot Mode

```bash
# Interactive shells — balance of features and speed
export AB_BOOT_MODE=fast

# Lightweight utility scripts
export AB_BOOT_MODE=minimal
ab::import str   # only what you need

# After adding/removing modules
AB_BOOT_MODE=scan bash bin/ab generate

# Long-running scripts that use many modules
export AB_BOOT_MODE=preload

# Maximum speed — requires regenerated manifests.cache
export AB_BOOT_MODE=ultra
```

---

## The Profiler

### Enabling Profiling

```bash
# Profile a script
AB_PROFILER_ENABLED=1 bash my-script.sh

# Profile a single session
AB_PROFILER_ENABLED=1 source astrabash.sh
# profiler output emitted to stderr at boot completion
```

### Profiler API

```bash
ab::import profiler   # or loaded automatically when AB_PROFILER_ENABLED=1

# Record a named checkpoint
ab::profiler::checkpoint "after-db-setup"

# Show top N slowest operations (default N=10)
ab::profiler::top_n 5

# Print a summary report
ab::profiler::summary
```

### Sample Profiler Output

```
[profiler] AstraBash Boot Profile
  kernel        :   4ms
  compat        :   2ms
  registry      :   3ms
  events        :   2ms
  autoload      :  18ms   ← reading autoload.map
  log (import)  :  12ms
  str (import)  :   8ms
  task (import) :  45ms   ← expensive: loads worker infrastructure
  ─────────────────────
  total boot    :  94ms
  
[profiler] Top 3 slowest:
  1. task        : 45ms
  2. autoload    : 18ms
  3. log         : 12ms
```

---

## Benchmarking

### Built-In Benchmarks

```bash
# Quick boot benchmark (cold + fast, 5 runs each)
make benchmark

# Full advanced benchmark suite
make bench-advanced
# Covers: boot times, str/math/arr/store/task under load,
#         parallel task throughput, event throughput, lock contention
```

### Manual Timing

```bash
# Time a minimal boot
time bash -c 'AB_BOOT_MODE=minimal source astrabash.sh; echo ok' 2>/dev/null

# Time a fast boot
bash bin/ab generate 2>/dev/null
time bash -c 'AB_BOOT_MODE=fast source astrabash.sh; echo ok' 2>/dev/null

# Time a module import
time bash -c '
  AB_BOOT_MODE=fast source astrabash.sh
  ab::import task
  echo ok
' 2>/dev/null
```

### Benchmark Baselines (Physical Linux, Bash 5.2)

| Metric | Baseline | Regression Threshold |
|---|---|---|
| Minimal boot | < 10ms | > 25ms |
| Fast boot | < 50ms | > 100ms |
| `str::trim` (1000×) | < 200ms | > 500ms |
| `math::add` (500×) | < 100ms | > 250ms |
| `arr` push/pop (200×) | < 150ms | > 400ms |
| `store::set` (100×) | < 300ms | > 750ms |
| 5 parallel tasks | < 500ms | > 1500ms |
| Event emit (1000×) | < 50ms | > 125ms |
| Lock acquire/release (100×) | < 200ms | > 500ms |

A > 20% regression in any metric warrants investigation before merging.

### Regression Detection Workflow

```bash
# Save baseline before a change
make bench-advanced 2>&1 | tee /tmp/bench-before.txt

# Make your change...

# Compare after the change
make bench-advanced 2>&1 | tee /tmp/bench-after.txt
diff /tmp/bench-before.txt /tmp/bench-after.txt
```

---

## Optimization Techniques

### 1. Avoid Subshell Spawns in Loops

Each `$()` spawns a subshell (~50ms on cloud, ~1ms on bare metal):

```bash
# SLOW — subshell per iteration
for file in "${files[@]}"; do
  result="$(ab::str::trim "${file}")"
  result="$(ab::str::upper "${result}")"
done

# FAST — use built-ins where possible
for file in "${files[@]}"; do
  result="${file#"${file%%[![:space:]]*}"}"
  result="${result%"${result##*[![:space:]]}"}"
  result="${result^^}"
done
```

### 2. Batch Imports at the Top

The module registry check is O(1), but importing at scattered call sites adds overhead from guard checks:

```bash
# CORRECT — import everything at the top once
ab::import log str math arr task store

# Suboptimal — imports sprinkled through the script
some_function() {
  ab::import str   # guard check per call
  ab::str::trim "$1"
}
```

### 3. Use `minimal` Boot for Utility Scripts

```bash
#!/usr/bin/env bash
# A script that only uses string manipulation
AB_BOOT_MODE=minimal
AB_PLUGINS_ENABLED=0
source /opt/astrabash/astrabash.sh

ab::import str   # only what we need
```

This saves the full module discovery phase.

### 4. Pre-Generate Autoload Map in CI

```bash
# In your CI setup step (before tests)
bash bin/ab generate
AB_BOOT_MODE=fast bash tests/runner.sh
```

### 5. Cache Expensive Operations

Use the built-in store for values that are expensive to compute:

```bash
ab::import store

get_expensive_value() {
  local cached
  cached="$(ab::store::get "expensive_result")"
  if [[ -n "${cached}" ]]; then
    printf '%s' "${cached}"
    return
  fi

  # Expensive computation
  local result
  result="$(run_expensive_command)"
  ab::store::set "expensive_result" "${result}" 3600  # cache 1 hour
  printf '%s' "${result}"
}
```

### 6. Parallel Task Execution for I/O-Bound Work

```bash
ab::import task

# Sequential — total = sum of individual times
process "file1.csv"
process "file2.csv"
process "file3.csv"

# Parallel — total = max of individual times
ab::task::run_async process "file1.csv"; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async process "file2.csv"; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async process "file3.csv"; T3="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}"; ab::task::wait "${T2}"; ab::task::wait "${T3}"

# Or use run_parallel for N concurrent jobs
ab::task::run_parallel --jobs 4 \
  "process file1.csv" \
  "process file2.csv" \
  "process file3.csv" \
  "process file4.csv"
```

### 7. Lock Granularity

Hold locks for the minimum time necessary:

```bash
# SLOW — holds lock while doing expensive computation
ab::lock::acquire "resource"
result="$(expensive_computation)"
write_result "${result}"
ab::lock::release "resource"

# FAST — compute outside lock, lock only for write
result="$(expensive_computation)"
ab::lock::acquire "resource"
write_result "${result}"
ab::lock::release "resource"
```

### 8. Event System — Avoid Handler Fan-Out

Each `ab::events::emit` calls all registered handlers synchronously:

```bash
# EXPENSIVE — emit in a tight loop
for item in "${items[@]}"; do
  ab::events::emit "ITEM_PROCESSED" "${item}"
done

# BETTER — emit once with batch data
ab::events::emit "BATCH_PROCESSED" "${#items[@]}"
```

---

## Memory Usage

AstraBash stores module state in shell variables (no heap allocation). Approximate memory:

| Component | Memory |
|---|---|
| Kernel + compat | ~200KB |
| Each module (loaded) | ~50–200KB |
| autoload.map (fast mode) | ~50KB |
| Task state (per task) | ~10KB (5 files in /tmp) |
| Lock state (per lock) | ~1KB (lock dir + 3 files) |

For scripts loading all 29 modules in `preload` mode, total process memory is typically < 20MB (dominated by the Bash process itself).

---

## Performance Anti-Patterns

| Anti-Pattern | Impact | Fix |
|---|---|---|
| `TID="$(ab::task::run_async ...)"` | Blocks task from running | Direct call + `_AB_TASK_LAST_ID` |
| `$(ab::str::upper "${x}")` in tight loop | O(n) subshell spawns | Bash built-in `"${x^^}"` |
| `ab::import` inside function body | Guard-check overhead per call | Import at script top |
| `AB_BOOT_MODE=scan` always | Slow boot every run | Use `fast`; `scan` after changes only |
| Many small lock/release cycles | Context-switch overhead | Batch work inside one lock |
| Sequential curl calls | Sum of network times | Use parallel tasks |
| `for i in $(seq 1 N)` | Subshell spawn | Use `for i in {1..N}` |

---

## Measuring in Production

Enable lightweight timing without the full profiler:

```bash
#!/usr/bin/env bash
AB_BOOT_MODE=fast
source astrabash.sh
ab::import log

_start="$(ab::compat::hrtime_ms)"

# ... your work ...

_end="$(ab::compat::hrtime_ms)"
ab::log::info "Total elapsed: $(( _end - _start ))ms"
```
