# Tutorial 3: Async Tasks and Parallel Execution

This tutorial covers AstraBash's most powerful feature: the async task engine. Learn to run background jobs, collect results, and process work in parallel.

**Prerequisites:** Completed [Tutorial 2](02-data-structures.md)

**Time required:** ~30 minutes

---

## 3.1 — The Most Important Rule

Before anything else, memorize this:

```bash
# ❌ WRONG — $() waits for ALL background jobs before returning
TID="$(ab::task::run_async sleep 60)"   # blocks for 60 seconds!

# ✅ CORRECT — direct call, task ID in global variable
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"              # always read from here
```

**Why?** Bash's `$()` creates a subshell that inherits all background jobs and waits for them before returning. This completely defeats the async purpose. The `_AB_TASK_LAST_ID` global variable is set synchronously by `run_async` before the background job even starts.

---

## 3.2 — Basic Async Task

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

ab::log::info "Starting a background task..."

# Start the task
ab::task::run_async sleep 3
TID="${_AB_TASK_LAST_ID}"

ab::log::info "Task ${TID} started"
ab::log::info "Doing other work while task runs..."

# Check if still running
if ab::task::is_running "${TID}"; then
  ab::log::info "Task ${TID} is still running"
fi

# Wait for it
ab::task::wait "${TID}"

# Check result
if ab::task::is_done "${TID}"; then
  ab::log::success "Task ${TID} completed successfully"
fi
```

---

## 3.3 — Getting Task Output

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# Fetch some data in the background
ab::task::run_async bash -c 'echo "data from task"; sleep 1; echo "more data"'
TID="${_AB_TASK_LAST_ID}"

ab::log::info "Waiting for data..."
ab::task::wait "${TID}"

# Get the output
output="$(ab::task::output "${TID}")"
exit_code="$(ab::task::exit_code "${TID}")"

ab::log::info "Exit code: ${exit_code}"
ab::log::info "Output: ${output}"
```

---

## 3.4 — Task Status

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# A task that will fail
ab::task::run_async bash -c 'sleep 1; exit 42'
TID="${_AB_TASK_LAST_ID}"

ab::log::info "Status: $(ab::task::status "${TID}")"  # running

ab::task::wait "${TID}"

ab::log::info "Status: $(ab::task::status "${TID}")"   # failed
ab::log::info "Exit code: $(ab::task::exit_code "${TID}")"  # 42

if ab::task::is_failed "${TID}"; then
  ab::log::warn "Task failed with exit code $(ab::task::exit_code "${TID}")"
fi
```

---

## 3.5 — Task Callbacks

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log notify

on_success() {
  local tid="$1"
  local output
  output="$(ab::task::output "${tid}")"
  ab::log::success "Task ${tid} succeeded: ${output}"
  ab::notify::success "Task Complete" "Task ${tid} finished successfully"
}

on_failure() {
  local tid="$1"
  local rc
  rc="$(ab::task::exit_code "${tid}")"
  ab::log::error "Task ${tid} FAILED (exit code ${rc})"
  ab::notify::error "Task Failed" "Task ${tid} exited with code ${rc}"
}

ab::task::run_async \
  --label  "data-fetch" \
  --done   on_success \
  --fail   on_failure \
  curl -sf "https://api.example.com/data"

TID="${_AB_TASK_LAST_ID}"
ab::log::info "Task ${TID} started (label: data-fetch)"
ab::task::wait "${TID}"
```

---

## 3.6 — Multiple Parallel Tasks

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

start_ms="$(ab::compat::hrtime_ms)"

# Start 5 tasks in parallel
ab::task::run_async bash -c 'sleep 2; echo "result-1"'; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async bash -c 'sleep 3; echo "result-2"'; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async bash -c 'sleep 1; echo "result-3"'; T3="${_AB_TASK_LAST_ID}"
ab::task::run_async bash -c 'sleep 4; echo "result-4"'; T4="${_AB_TASK_LAST_ID}"
ab::task::run_async bash -c 'sleep 2; echo "result-5"'; T5="${_AB_TASK_LAST_ID}"

ab::log::info "5 tasks running in parallel..."

# Wait for all
for tid in "${T1}" "${T2}" "${T3}" "${T4}" "${T5}"; do
  ab::task::wait "${tid}"
  output="$(ab::task::output "${tid}")"
  ab::log::success "Task ${tid}: ${output}"
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::info "Total time: $(ab::format::duration_ms "${elapsed}")"
# Should be ~4s (the longest task), not 12s (sequential sum)
```

---

## 3.7 — `run_parallel` Convenience Function

When you have a list of commands to run concurrently:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

files=("data1.csv" "data2.csv" "data3.csv" "data4.csv" "data5.csv")

# Build command strings
cmds=()
for f in "${files[@]}"; do
  cmds+=("sort '${f}' -o '${f}.sorted'")
done

ab::log::info "Processing ${#files[@]} files with 3 workers..."

# Process with max 3 concurrent
ab::task::run_parallel --jobs 3 "${cmds[@]}"

ab::log::success "All files processed"
```

---

## 3.8 — The Worker Pool

For processing a stream of items:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

process_item() {
  local item="$1"
  # Simulate variable processing time
  sleep "$(( RANDOM % 3 + 1 ))"
  printf 'Processed: %s\n' "${item}"
}
export -f process_item

# Process 20 items with 4 concurrent workers
ab::log::info "Processing 20 items with 4 workers..."

printf '%s\n' {1..20} | ab::task::run_pool 4 process_item

ab::log::success "All items processed"
```

---

## 3.9 — Map, Filter, Reduce

Functional combinators for task-based data processing:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# Map — apply a function to each value in parallel
double() { printf '%d' $(( $1 * 2 )); }
ab::task::map double 1 2 3 4 5
# Each result is a task ID — wait and collect

# Filter — keep values where function exits 0
is_even() { (( $1 % 2 == 0 )); }
evens="$(ab::task::filter is_even 1 2 3 4 5 6 7 8)"
ab::log::info "Even numbers: ${evens}"

# Reduce — fold with accumulator
add() { printf '%d' $(( $1 + $2 )); }
total="$(ab::task::reduce add 0 1 2 3 4 5)"
ab::log::info "Sum: ${total}"   # → 15
```

---

## 3.10 — Cancellation

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# Start a long-running task
ab::task::run_async bash -c 'sleep 30; echo "done"'
TID="${_AB_TASK_LAST_ID}"

ab::log::info "Task ${TID} running..."
sleep 2

# Cancel it
ab::log::warn "Cancelling task ${TID}..."
ab::task::cancel "${TID}"

ab::log::info "Status: $(ab::task::status "${TID}")"   # cancelled
```

---

## 3.11 — Real-World: Parallel Service Health Checks

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

SERVICES=(
  "api:https://api.example.com/health"
  "auth:https://auth.example.com/health"
  "cdn:https://cdn.example.com/health"
  "db:https://db-monitor.example.com/health"
)

declare -A task_map=()

# Start all checks in parallel
for entry in "${SERVICES[@]}"; do
  name="${entry%%:*}"
  url="${entry#*:}"

  ab::task::run_async bash -c "
    code=\$(curl -s -o /dev/null -w '%{http_code}' '${url}' 2>/dev/null)
    printf '%s' \"\${code}\"
  "
  task_map["${name}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
all_ok=true
for entry in "${SERVICES[@]}"; do
  name="${entry%%:*}"
  tid="${task_map[${name}]}"

  ab::task::wait "${tid}"
  code="$(ab::task::output "${tid}")"

  if [[ "${code}" == "200" ]]; then
    ab::log::success "${name}: OK (${code})"
  else
    ab::log::error "${name}: UNHEALTHY (${code})"
    all_ok=false
  fi
done

if [[ "${all_ok}" == "true" ]]; then
  ab::log::success "All services healthy"
else
  ab::log::fatal "One or more services are unhealthy"
fi
```

---

## Summary

| Function | Purpose |
|---|---|
| `ab::task::run_async CMD` | Start background task; ID in `_AB_TASK_LAST_ID` |
| `ab::task::wait TID` | Block until task finishes |
| `ab::task::is_running TID` | Check if task is still running |
| `ab::task::is_done TID` | Check if task completed successfully |
| `ab::task::is_failed TID` | Check if task failed |
| `ab::task::output TID` | Get captured stdout |
| `ab::task::exit_code TID` | Get exit code |
| `ab::task::cancel TID` | SIGTERM + SIGKILL |
| `ab::task::run_parallel --jobs N CMD...` | Bounded parallel execution |
| `ab::task::run_pool N FUNCTION` | Worker pool for stdin |

## Next Tutorial

[Tutorial 4: Locking and Concurrency Safety →](04-locking.md)
