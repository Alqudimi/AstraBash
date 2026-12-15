# Performance Guide

> Comprehensive performance reference for AstraBash. Covers boot optimization, subshell cost,
> lazy loading, parallel execution, profiling, and real-world benchmark data.

---

## Table of Contents

- [The #1 Rule: Minimize Subshell Spawns](#the-1-rule-minimize-subshell-spawns)
- [Boot Performance by Mode](#boot-performance-by-mode)
- [Why Cloud Is Much Slower](#why-cloud-is-much-slower)
- [Choosing the Right Boot Mode](#choosing-the-right-boot-mode)
- [Lazy Loading — Pay for What You Use](#lazy-loading--pay-for-what-you-use)
- [Parallel Execution](#parallel-execution)
- [String Operation Performance](#string-operation-performance)
- [Cache System Performance](#cache-system-performance)
- [Lock Performance](#lock-performance)
- [Event System Performance](#event-system-performance)
- [Profiling Your Scripts](#profiling-your-scripts)
- [Benchmark Results](#benchmark-results)
- [Performance Checklist](#performance-checklist)

---

## The #1 Rule: Minimize Subshell Spawns

Every `$()` in bash spawns a child process. On bare metal this costs ~1ms. On cloud VMs
(GitHub Actions, AWS EC2, Docker containers) this costs ~50ms due to containerization overhead.

### The Impact at Scale

```bash
# 3 nested subshells
result="$(cmd1 "$(cmd2 "$(cmd3)")")"
# Bare metal:  ~3ms   (acceptable)
# Cloud VM:    ~150ms (painful in loops)

# In a loop over 100 items:
for item in "${items[@]}"; do
  result="$(process "$(transform "$(item)")")"
done
# Bare metal:  ~300ms
# Cloud VM:    ~15,000ms = 15 seconds
```

### Subshell-Free Alternatives

| Pattern | With subshells | Without subshells |
|---|---|---|
| String uppercase | `upper="$(tr '[:lower:]' '[:upper:]' <<< "${s}")"` | `ab::compat::upper "${s}"` (built-in) |
| Array count | `count="$(echo "${arr[@]}" \| wc -w)"` | `count="${#arr[@]}"` |
| Task ID | `TID="$(ab::task::run_async ...)"` | `ab::task::run_async ...; TID="${_AB_TASK_LAST_ID}"` |
| Assoc count | `count="$(ab::compat::assoc_count NAME)"` | `ab::compat::assoc_count NAME count` (output param) |
| Profiler time | `t="$(date +%s%N)"` | `ab::compat::hrtime_ms` |

---

## Boot Performance by Mode

| Mode | Bare Metal | GitHub Actions | AWS EC2 | Docker |
|---|---|---|---|---|
| `ultra` | ~5ms | ~80ms | ~120ms | ~60ms |
| `minimal` | ~10ms | ~100ms | ~150ms | ~80ms |
| `fast` | ~50ms | ~2,400ms | ~2,800ms | ~1,800ms |
| `scan` | ~80ms | ~2,900ms | ~3,200ms | ~2,200ms |
| `preload` | ~200ms | ~3,500ms | ~4,000ms | ~2,800ms |

### How Boot Mode Affects Subshell Count

| Mode | Subshells at boot | Source |
|---|---|---|
| `ultra` | 0 | Reads `manifests.cache` in a single `while read` loop |
| `minimal` | 0 | No module discovery at all |
| `fast` | ~200–250 | Parsing `autoload.map` entries triggers subshells per line |
| `scan` | ~400+ | `find` + parse each `manifest.sh` file |
| `preload` | ~250 + N×M | `fast` + source each non-lazy module |

---

## Why Cloud Is Much Slower

Each `$()` subshell spawns a new process via `fork(2)`. On cloud VMs:

- **Containerization overhead:** Each `fork()` must copy cgroup accounting, namespace state,
  and page tables — even with Copy-on-Write
- **Memory overcommit:** CoW page setup is slower when memory pressure is high
- **No CPU pinning:** Cloud VMs share physical cores; `fork()` may wait for scheduling
- **Kernel version:** Older container kernels have slower `fork()` implementations

The result: `$()` that takes 1ms on bare metal takes 50ms on GitHub Actions.

**Solution:** Use `ultra` or `minimal` boot mode in CI/cloud environments.

```yaml
# .github/workflows/my-workflow.yml
- name: Setup AstraBash
  run: |
    source astrabash.sh
    bash bin/ab generate
  env:
    AB_BOOT_MODE: ultra   # ← critical for CI performance
```

---

## Choosing the Right Boot Mode

```
┌─ Am I in development? (changing modules regularly)
│   └── YES → AB_BOOT_MODE=scan  (always current, no stale maps)
│
└─ Am I in production / CI?
    ├─ Do I use only 1-2 modules?
    │   └── YES → AB_BOOT_MODE=minimal  (fastest cold start)
    │
    └─ Do I use many modules?
        ├─ Is the script long-running (>60s)?
        │   └── YES → AB_BOOT_MODE=preload  (pay once, call many)
        │
        └─ Is the script short-lived (<10s)?
            ├─ Is cloud/CI boot time critical?
            │   └── YES → AB_BOOT_MODE=ultra  (zero subshells, requires generated/)
            └─ Otherwise → AB_BOOT_MODE=fast  (default, good balance)
```

### Setting Boot Mode

```bash
# Method 1: environment variable (before sourcing)
export AB_BOOT_MODE=ultra
source astrabash.sh

# Method 2: inline
AB_BOOT_MODE=ultra source astrabash.sh

# Method 3: in script
#!/usr/bin/env bash
AB_BOOT_MODE="${AB_BOOT_MODE:-ultra}"
source astrabash.sh
```

---

## Lazy Loading — Pay for What You Use

### How It Works

When you `ab::import task`:
1. AstraBash installs lightweight stub functions for all `task` exports (~0.1ms per stub)
2. Stubs are installed — NOT the actual `modules/task/task.sh` (~8KB of bash)
3. At first call to `ab::task::run_async`, the stub sources `task.sh` (~5ms)
4. All subsequent calls go directly to the real function — zero stub overhead

### The Benefit

```bash
# These never load task.sh, math.sh, http.sh, or any of the other 26 modules:
ab::import log str

# 2ms to import
# Only log.sh and str.sh are loaded
# Total resident size: ~20KB
```

vs.

```bash
# Preload all 29+ modules:
AB_BOOT_MODE=preload source astrabash.sh

# ~200ms to boot
# All 29+ module files loaded at once
# Total resident size: ~500KB
```

**Rule of thumb:** Use `preload` only when your script calls functions from 15+ modules.
For typical scripts (3-8 modules), `fast` or `ultra` with lazy loading is faster overall.

---

## Parallel Execution

The async task engine is the most powerful performance tool for I/O-bound work.

### Sequential vs Parallel

```bash
# ❌ SEQUENTIAL: total time = sum of all task times
fetch_data "server1"   # 3.2s (network)
fetch_data "server2"   # 2.8s (network)
fetch_data "server3"   # 3.5s (network)
# Total: 9.5s

# ✅ PARALLEL: total time = max of all task times
ab::task::run_async fetch_data "server1"; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async fetch_data "server2"; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async fetch_data "server3"; T3="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}"
ab::task::wait "${T2}"
ab::task::wait "${T3}"
# Total: 3.5s (max of 3.2, 2.8, 3.5)
# Speedup: 2.7×
```

### Task Pool for Large Sets

```bash
# Process 100 files with max 8 concurrent tasks
declare -a files=( /data/*.csv )

ab::task::run_pool \
  --workers 8 \
  --on-each process_file \
  -- "${files[@]}"
```

### Fan-Out / Fan-In Pattern

```bash
# Fan-out: start N tasks
declare -a task_ids=()
for server in "${servers[@]}"; do
  ab::task::run_async health_check "${server}"
  task_ids+=( "${_AB_TASK_LAST_ID}" )
done

# Fan-in: collect results
declare -a results=()
for tid in "${task_ids[@]}"; do
  ab::task::wait "${tid}"
  results+=( "$(ab::task::output "${tid}")" )
done
```

### When NOT to Use Async Tasks

- **CPU-bound work:** Parallel bash processes on a single-core machine won't help
- **Tasks with shared state:** File writes, database rows, shared `/tmp` — requires locks
- **Very short tasks (<100ms):** Async overhead (~2ms + polling) may exceed the benefit
- **Sequential dependencies:** Task B needs Task A's output — use callbacks, not blind parallel

---

## String Operation Performance

### String Manipulation

| Operation | Method | Cost |
|---|---|---|
| Uppercase | `ab::compat::upper "${s}"` | ~0.1ms (built-in, no fork) |
| Lowercase | `ab::compat::lower "${s}"` | ~0.1ms |
| Trim whitespace | `ab::str::trim "${s}"` | ~0.3ms |
| Contains check | `ab::str::contains "${s}" "${sub}"` | ~0.2ms |
| Replace | `ab::str::replace "${s}" "${from}" "${to}"` | ~0.3ms |
| Length | `${#str}` | ~0ms (built-in) |
| Substring | `${str:start:len}` | ~0ms (built-in) |

### Avoid Unnecessary External Commands

```bash
# ❌ SLOW: spawns tr process
upper="$(echo "${name}" | tr '[:lower:]' '[:upper:]')"  # ~2ms each

# ✅ FAST: built-in
upper="${name^^}"                      # Bash 4+ ~0ms
upper="$(ab::compat::upper "${name}")" # portable ~0.2ms
```

### String Building in Loops

```bash
# ❌ SLOW: N subshells
result=""
for item in "${items[@]}"; do
  result="${result}$(transform "${item}")"  # subshell per item
done

# ✅ FAST: accumulate, no subshells
result=""
for item in "${items[@]}"; do
  transformed="${item,,}"   # built-in lowercase (Bash)
  result="${result}${transformed}"
done
```

---

## Cache System Performance

Use the cache to avoid repeating expensive operations.

```bash
# Pattern: check L1 → check L2 → compute → store
ab::mymodule::get_config() {
  local key="$1"

  # L1: in-memory (instantaneous)
  if ab::cache::l1::has "config_${key}"; then
    ab::cache::l1::get "config_${key}"
    return 0
  fi

  # L2: filesystem (fast, ~1ms)
  if ab::cache::l2::has "config_${key}"; then
    local val
    val="$(ab::cache::l2::get "config_${key}")"
    ab::cache::l1::set "config_${key}" "${val}"  # promote to L1
    printf '%s' "${val}"
    return 0
  fi

  # Miss: compute (expensive)
  local computed
  computed="$(expensive_config_lookup "${key}")"

  # Store in both tiers
  ab::cache::l1::set "config_${key}" "${computed}"
  ab::cache::l2::set "config_${key}" "${computed}" 3600  # 1 hour TTL

  printf '%s' "${computed}"
}
```

### Cache Performance Numbers

| Operation | Time |
|---|---|
| L1 read (hit) | ~0.05ms (array lookup) |
| L1 write | ~0.05ms |
| L2 read (hit) | ~1ms (file read) |
| L2 write | ~2ms (file write) |
| L2 TTL check | +~0.1ms |

---

## Lock Performance

File-based locks using `mkdir(2)` have these characteristics:

| Operation | Time |
|---|---|
| Acquire (uncontended) | ~1ms (single mkdir) |
| Release | ~0.5ms (rmdir) |
| Acquire (contended, 100ms wait) | 100ms + ~1ms |
| Stale lock detection + recovery | ~5ms |
| 100 acquire/release cycles | ~150ms |

### Lock Contention Strategies

```bash
# Strategy 1: non-blocking acquire (timeout 0 = single attempt)
if ab::lock::acquire "resource" 0; then
  do_work
  ab::lock::release "resource"
else
  ab::log::warn "Resource busy, skipping"
fi

# Strategy 2: short timeout (don't wait forever)
if ab::lock::acquire "resource" 5; then  # 5 second timeout
  do_work
  ab::lock::release "resource"
else
  ab::error::throw "Resource locked after 5s timeout"
fi

# Strategy 3: with helper (acquire + release in one call)
ab::lock::with_timeout 10 "resource" do_work arg1 arg2
```

---

## Event System Performance

| Operation | Time |
|---|---|
| `ab::events::on` (subscribe) | ~0.2ms |
| `ab::events::emit` (0 handlers) | ~0.05ms |
| `ab::events::emit` (1 handler) | ~0.3ms |
| `ab::events::emit` (5 handlers) | ~1.2ms |
| `ab::events::emit` (1000×, 1 handler) | ~300ms |

**Optimization:** Only subscribe to events you actually use. Each handler call adds ~0.2ms.

---

## Profiling Your Scripts

### Built-in Profiler

```bash
# Enable profiler for a script
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep '\[profiler\]'

# Profile boot specifically
AB_PROFILER_ENABLED=1 bash -c 'source astrabash.sh' 2>&1

# Profile with specific modules
AB_PROFILER_ENABLED=1 bash -c '
  source astrabash.sh
  ab::import log str task
  ab::task::run_async sleep 1
  TID="${_AB_TASK_LAST_ID}"
  ab::task::wait "${TID}"
' 2>&1
```

### Manual Checkpoints

```bash
source astrabash.sh

ab::profiler::checkpoint "boot_done"

ab::import log str task
ab::profiler::checkpoint "imports_done"

# ... your work ...
ab::profiler::checkpoint "work_done"

# Print timing report
ab::profiler::summary
ab::profiler::top_n 5   # top 5 slowest
```

### Shell's Built-in Timing

```bash
# Time the entire script
time bash my-script.sh

# Time a specific operation
SECONDS=0
ab::import task
echo "import: ${SECONDS}s"

SECONDS=0
ab::task::run_async sleep 1
TID="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID}"
echo "async task: ${SECONDS}s"
```

### External Profiler

```bash
# Use the CLI profiler
bash bin/ab profile my-script.sh

# Benchmark a specific operation
bash bin/ab bench --module str --iterations 1000
bash bin/ab bench --module task --iterations 50
```

---

## Benchmark Results

Tested on: Physical Linux, AMD Ryzen 9, Bash 5.2, SSD

| Operation | Iterations | Total Time | Per-Op Time |
|---|---|---|---|
| `ab::str::trim` | 1,000 | 180ms | 0.18ms |
| `ab::str::upper` (compat) | 1,000 | 120ms | 0.12ms |
| `ab::str::replace` | 1,000 | 220ms | 0.22ms |
| `ab::math::add` | 500 | 90ms | 0.18ms |
| `ab::log::info` | 1,000 | 340ms | 0.34ms |
| `ab::events::emit` (1 handler) | 1,000 | 280ms | 0.28ms |
| `ab::lock::acquire` + `release` | 100 | 150ms | 1.5ms |
| `ab::cache::l1::set` + `get` | 1,000 | 80ms | 0.08ms |
| `ab::cache::l2::set` + `get` | 100 | 310ms | 3.1ms |
| `ab::task::run_async` | 50 | 95ms | 1.9ms |
| 5 parallel tasks (sleep 1s each) | 1 | 1,050ms | — |
| Boot: `minimal` | 100 | 980ms | 9.8ms |
| Boot: `fast` | 100 | 4,800ms | 48ms |
| Boot: `ultra` | 100 | 510ms | 5.1ms |

### Running the Benchmarks Yourself

```bash
# Core benchmarks
make benchmark

# Advanced benchmarks (full suite)
make bench-advanced

# Individual module benchmark
bash bin/ab bench --module str

# Custom benchmark
ab::import bench
ab::bench::start "my_operation"
for i in $(seq 1 1000); do
  ab::str::trim "  hello world  "
done
ab::bench::stop "my_operation"
ab::bench::report
```

---

## Performance Checklist

Use this before deploying performance-sensitive scripts:

### Boot
- [ ] Boot mode set to `ultra` or `minimal` for production/CI
- [ ] `generated/autoload.map` and `manifests.cache` committed to repo (for `fast`/`ultra`)
- [ ] `AB_PLUGINS_ENABLED=0` if plugins are not needed

### Subshells
- [ ] No `TID="$(ab::task::run_async ...)"` — use `_AB_TASK_LAST_ID`
- [ ] String operations use `${var^^}` or `ab::compat::upper` instead of `tr` subprocess
- [ ] Loops don't spawn subshells per iteration unnecessarily
- [ ] `ab::compat::assoc_count NAME var` used instead of `"$(ab::compat::assoc_count NAME)"`

### Concurrency
- [ ] I/O-bound work uses `ab::task::run_async` + `run_pool`
- [ ] Tasks are `disown`ed (handled automatically by `run_async`)
- [ ] Task results captured with `ab::task::output` not via global state

### Caching
- [ ] Expensive operations (API calls, file reads, computations) cached with `ab::cache::*`
- [ ] Cache TTLs set appropriately (not unlimited for volatile data)

### Profiling
- [ ] `AB_PROFILER_ENABLED=1` used to identify actual bottlenecks
- [ ] `ab::profiler::top_n 10` reviewed before optimizing
