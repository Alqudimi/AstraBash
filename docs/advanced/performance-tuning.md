# Advanced Performance Tuning

Deep techniques for squeezing maximum performance from AstraBash in production environments.

---

## Understanding Shell Performance

Before optimizing, understand where time is spent:

| Operation | Bare Metal | Cloud VM | Dominates when |
|---|---|---|---|
| Subshell spawn `$()` | ~1ms | ~50ms | Many string operations |
| Module import (cached) | ~2ms | ~15ms | Many imports |
| Module import (cold) | ~10ms | ~100ms | First boot |
| Lock acquire (uncontended) | ~1ms | ~10ms | Many concurrent writes |
| File read (small) | ~0.1ms | ~1ms | Log-heavy applications |
| Network request (curl) | 100ms–2000ms | Same | Dominates everything |

**On cloud runners (GitHub Actions, Replit), subshell spawn dominates.** Every `$()` costs ~50ms. On bare metal, it's ~1ms.

---

## Zero-Subshell Patterns

### The Problem

```bash
# 3 subshells = 3ms bare metal, 150ms cloud
result="$(ab::str::trim "$(ab::str::upper "$(ab::str::replace "${input}" "x" "y")")")"
```

### Solutions

#### 1. Variable intermediate results

```bash
# 3 subshells — worse
final="$(ab::str::trim "$(ab::str::upper "${input}")")"

# 2 subshells — better
upper="$(ab::str::upper "${input}")"
final="$(ab::str::trim "${upper}")"

# 0 subshells when using built-ins — best (bash-only)
upper="${input^^}"
final="${upper#"${upper%%[![:space:]]*}"}"
final="${final%"${final##*[![:space:]]}"}"
```

#### 2. `printf -v` for variable assignment

```bash
# Uses subshell
result="$(ab::format::bytes "${size}")"

# Zero subshell: if the function supports -v flag
ab::format::bytes_v "${size}" result   # stores in result, no subshell
```

For AstraBash functions that don't support `-v`, use output capture but minimize the chains.

#### 3. Batch operations

```bash
# SLOW: N subshells for N items
for item in "${items[@]}"; do
  result="$(process_one "${item}")"
done

# FAST: one subshell for all items
results="$(printf '%s\n' "${items[@]}" | process_all)"
```

---

## Profiling Hotspots

```bash
# Enable profiler
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1

# Add checkpoints around suspected bottlenecks
ab::profiler::checkpoint "before-loop"
for item in "${big_array[@]}"; do
  process "${item}"
done
ab::profiler::checkpoint "after-loop"

# Top N slowest
ab::profiler::top_n 10
```

### Timing Specific Operations

```bash
time_block() {
  local label="$1"; shift
  local start end elapsed
  start="$(ab::compat::hrtime_ms)"
  "$@"
  end="$(ab::compat::hrtime_ms)"
  elapsed=$(( end - start ))
  ab::log::info "${label}: ${elapsed}ms"
}

time_block "sort-files" sort /var/log/*.log -o /tmp/sorted.log
time_block "import-task" ab::import task
```

---

## Cache-First Patterns

### Caching Expensive Computations

```bash
ab::import store

get_git_log() {
  local cache_key="git_log_$(git rev-parse HEAD 2>/dev/null | cut -c1-8)"

  if ab::store::has "${cache_key}"; then
    ab::store::get "${cache_key}"
    return
  fi

  local result
  result="$(git log --oneline -100)"  # expensive
  ab::store::set "${cache_key}" "${result}" 300  # 5 min cache
  printf '%s' "${result}"
}
```

### L1 vs L2 Cache Selection

```bash
# L1 (memory) — fastest, process-local, lost on exit
ab::cache::l1::set "hot_key" "${value}"
ab::cache::l1::get "hot_key"

# L2 (disk) — slower, survives exits, shared between runs
ab::cache::l2::set "cold_key" "${value}" 3600
ab::cache::l2::get "cold_key"

# Rule: use L1 for frequently-accessed data within a run
# Use L2 for data that's expensive to compute and reused across runs
```

---

## Parallel Execution Patterns

### Optimal Concurrency for I/O-Bound Work

```bash
# Network-bound: concurrency can be high (limited by server, not CPU)
AB_TASK_MAX_JOBS=16  # 16 parallel HTTP requests
ab::task::run_parallel --jobs 16 "${http_commands[@]}"

# CPU-bound: concurrency = nproc
CPUS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
ab::task::run_parallel --jobs "${CPUS}" "${compute_commands[@]}"

# Disk-bound: concurrency = 2-4 (avoid thrashing)
ab::task::run_parallel --jobs 3 "${file_commands[@]}"
```

### Fire-and-Forget for Non-Critical Work

```bash
# These don't need to complete before the script exits
ab::task::run_async send_analytics_event "deploy_complete" "${env}"
ab::task::run_async ab::notify::success "Deployment done" "${service}"
# Don't wait — let them complete in background
```

### Work Stealing Pattern

```bash
ab::import task

# Producer puts work on a queue
declare -A work_queue=()
for item in "${items[@]}"; do
  work_queue["${item}"]=1
done

# N workers consume from queue (simulated via run_pool)
process_batch() {
  local item="$1"
  # process item...
  printf 'done:%s\n' "${item}"
}
export -f process_batch

printf '%s\n' "${items[@]}" | ab::task::run_pool "${CPUS}" process_batch
```

---

## Ultra Boot Mode Optimization

For maximum boot performance in production:

```bash
# 1. Generate manifests.cache (once, during build/CI)
bash bin/ab generate

# 2. Verify cache is current (compare timestamps)
verify_cache() {
  local cache="${AB_ROOT_DIR}/generated/manifests.cache"
  local newest_manifest
  newest_manifest="$(find "${AB_ROOT_DIR}/modules" -name manifest.sh \
    -newer "${cache}" 2>/dev/null | head -1)"
  [[ -z "${newest_manifest}" ]] || {
    ab::log::warn "manifests.cache is stale — run: bash bin/ab generate"
  }
}

# 3. Use ultra mode in production
AB_BOOT_MODE=ultra source astrabash.sh
```

### Ultra Boot Time Budget

On cloud runners:
- ultra boot: ~80ms (reading cache, no subshells)
- fast boot: ~2,400ms (reading autoload.map + 2–3 subshells for setup)

**Savings: ~30× faster boot on cloud platforms when using ultra mode.**

---

## Memory Optimization

AstraBash uses shell variables — no heap allocation. But associative arrays grow without bounds:

```bash
# Clean up task state periodically in long-running scripts
if (( task_count % 100 == 0 )); then
  ab::task::cleanup   # removes files for completed tasks
fi

# Flush L1 cache if holding many large values
ab::cache::flush   # clear in-memory cache
```

### Tracking Memory Usage

```bash
# Bash process memory (resident set size)
ps -o rss= -p "$$"   # in KB

# Variable memory (rough estimate)
declare -p | wc -c   # total bytes of all variables
```

---

## Benchmarking Your Application

### Before/After Measurement

```bash
#!/usr/bin/env bash
# bench_my_change.sh

RUNS=10
total_before=0
total_after=0

# Baseline
for i in $(seq 1 "${RUNS}"); do
  start="$(date +%s%3N)"
  bash my-script-before.sh >/dev/null 2>&1
  end="$(date +%s%3N)"
  total_before=$(( total_before + end - start ))
done

# After change
for i in $(seq 1 "${RUNS}"); do
  start="$(date +%s%3N)"
  bash my-script-after.sh >/dev/null 2>&1
  end="$(date +%s%3N)"
  total_after=$(( total_after + end - start ))
done

avg_before=$(( total_before / RUNS ))
avg_after=$(( total_after / RUNS ))
savings=$(( avg_before - avg_after ))
pct=$(( savings * 100 / avg_before ))

printf 'Before: %dms avg\n' "${avg_before}"
printf 'After:  %dms avg\n' "${avg_after}"
printf 'Savings: %dms (%d%%)\n' "${savings}" "${pct}"
```

### Using the Built-In Benchmark Suite

```bash
make benchmark          # core: boot + str + math + arr + store
make bench-advanced     # full: + task + parallel + events + locks
```

---

## Anti-Pattern Catalog

| Anti-Pattern | Impact | Fix |
|---|---|---|
| `"$(ab::str::trim "$(ab::str::upper ...)")"` | N subshells | Intermediate vars or built-ins |
| `ab::import` inside function body | Guard overhead per call | Import at module top |
| `for i in $(seq 1 N)` | 1 subshell | `for i in {1..N}` |
| `result=$(wc -l < file)` | 2 subshells | `mapfile -c` or `awk` in pipeline |
| Sequential HTTP calls | Sum of latencies | `run_parallel --jobs N` |
| `AB_BOOT_MODE=scan` always | Slow boot | `fast` with `generate` in CI |
| Holding locks during network I/O | Blocks all waiters | Compute outside lock |
| Large `AB_LOG_FILE` without rotation | Slow log appends | Use logrotate |
| Many small `ab::store::set` calls | Disk I/O per call | Batch and write once |
