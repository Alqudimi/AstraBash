# Profiling Guide

Identify performance bottlenecks in AstraBash scripts using the built-in profiler.

---

## Enabling the Profiler

```bash
# For a single run
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep -E '\[profiler\]|PROFILE'

# For interactive sessions
export AB_PROFILER_ENABLED=1
source astrabash.sh

# Profile just the boot sequence
time AB_BOOT_MODE=fast AB_PROFILER_ENABLED=1 bash -c 'source astrabash.sh' 2>&1
```

---

## Profiler API

```bash
# Record a named checkpoint (time since boot)
ab::profiler::checkpoint "name"

# Print N slowest operations (default: 10)
ab::profiler::top_n [N]

# One-line boot summary
ab::profiler::summary

# Print all checkpoint data as key=value
ab::profiler::export

# Clear all data
ab::profiler::reset
```

---

## Inserting Checkpoints

```bash
#!/usr/bin/env bash
set -euo pipefail

AB_PROFILER_ENABLED=1 source astrabash.sh
ab::import log task

ab::profiler::checkpoint "after-import"

# Expensive operation 1
ab::profiler::checkpoint "before-fetch"
data="$(curl -sf "https://api.example.com/large-dataset")"
ab::profiler::checkpoint "after-fetch"

# Expensive operation 2
ab::profiler::checkpoint "before-processing"
for item in $(echo "${data}" | jq -r '.[]'); do
  process "${item}"
done
ab::profiler::checkpoint "after-processing"

# Show results
ab::profiler::top_n 5
```

Sample output:
```
[profiler] Top 5 slowest:
  1. after-fetch        → 1234ms (from before-fetch: 1200ms)
  2. after-processing   → 2456ms (from before-processing: 1222ms)
  3. after-import       → 52ms  (from boot: 52ms)
```

---

## Boot Profiling

The profiler automatically instruments boot subsystem loading:

```bash
AB_PROFILER_ENABLED=1 bash -c '
  source astrabash.sh
  ab::profiler::top_n 5
  ab::profiler::summary
' 2>&1
```

Sample output:
```
[profiler] Boot completed in 48ms
[profiler] Top 5 slowest:
  1. autoload            32ms
  2. compat               6ms
  3. registry             4ms
  4. capability           3ms
  5. events               2ms
```

---

## Comparing Boot Modes

```bash
for mode in ultra minimal fast scan preload; do
  printf '%s: ' "${mode}"
  time AB_BOOT_MODE="${mode}" AB_PLUGINS_ENABLED=0 bash -c 'source astrabash.sh' 2>/dev/null
done
```

---

## Using `ab bench`

The CLI provides benchmarks for all modules:

```bash
ab bench            # core benchmarks (str, math, arr, store)
ab bench str        # benchmark str module only
ab bench task       # benchmark task/async
make benchmark      # via Makefile
make bench-advanced # full advanced benchmark suite
```

---

## Profiling Subshell Costs

On cloud VMs, subshell spawns are the dominant cost:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

# Count subshell spawns
count_subshells() {
  local n="${1:-100}"
  local start_ms; start_ms="$(ab::compat::hrtime_ms)"

  for (( i=0; i<n; i++ )); do
    _ignored="$(echo x)"   # one subshell each
  done

  local elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
  printf '%d subshells in %dms = %dms each\n' \
    "${n}" "${elapsed}" "$(( elapsed / n ))"
}

count_subshells 10   # baseline
count_subshells 50   # scale test
```

---

## Reducing Hot-Path Subshells

```bash
# BEFORE: 1 subshell per item = 1000 × 50ms = 50 seconds on cloud
for item in "${items[@]}"; do
  result="$(ab::str::upper "${item}")"
done

# AFTER: built-in = 0 subshells
for item in "${items[@]}"; do
  result="${item^^}"   # Bash only — use compat if Zsh needed
done

# AFTER (cross-shell): batch in one subshell
results="$(printf '%s\n' "${items[@]}" | tr '[:lower:]' '[:upper:]')"
```
