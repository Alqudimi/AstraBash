# Tutorial 4: Concurrency — Locks, Mutexes, and Parallel Work

Master safe concurrent shell scripting using AstraBash's lock subsystem, mutex module, and parallel task patterns.

---

## The Problem: Race Conditions

Without synchronization, concurrent processes corrupt shared state:

```bash
# ❌ This is a race condition
increment() {
  local count
  count="$(cat /tmp/counter.txt)"
  echo "$(( count + 1 ))" > /tmp/counter.txt
}

# 10 concurrent increments
for i in {1..10}; do
  increment &
done
wait
cat /tmp/counter.txt   # → might be 1, 2, 3... not 10!
```

The problem:
```
Process A: reads 5
Process B: reads 5     ← both read same value
Process A: writes 6
Process B: writes 6    ← B's increment is lost
```

AstraBash provides two solutions: the `lock` subsystem and the `mutex` module.

---

## Step 1: File-Based Locks

The `lock` subsystem uses atomic `mkdir(2)` to guarantee mutual exclusion:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

echo "0" > /tmp/counter.txt

increment_safe() {
  ab::lock::with "counter" bash -c '
    COUNT=$(cat /tmp/counter.txt)
    echo $(( COUNT + 1 )) > /tmp/counter.txt
  '
}

# 10 concurrent safe increments
for i in {1..10}; do
  increment_safe &
done
wait
cat /tmp/counter.txt   # → always 10
```

`ab::lock::with` guarantees:
- Only one process is in the critical section at any time
- The lock is released even if the function fails
- Stale locks (from crashed processes) are auto-cleaned

---

## Step 2: Acquire and Release

When you need more control than `with`:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

run_deploy() {
  local lock_name="deployment"

  # Acquire with 60-second timeout
  ab::lock::acquire "${lock_name}" 60 || {
    ab::log::fatal "Could not acquire deployment lock (another deploy running?)"
  }

  # Always release on exit
  trap 'ab::lock::release "${lock_name}"' EXIT

  ab::log::info "Lock acquired — starting deployment"
  do_deploy_step_1
  do_deploy_step_2
  do_deploy_step_3

  ab::log::success "Deployment complete"
  # Lock released by trap
}

run_deploy
```

---

## Step 3: Try Lock (Non-Blocking)

Sometimes you want to skip instead of wait:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

run_maintenance() {
  # If maintenance is already running, skip this run (non-blocking single
  # attempt — try runs the command only when the lock is free)
  ab::lock::try "maintenance" true || {
    ab::log::info "Maintenance already running — skipping"
    return 0
  }

  ab::log::info "Starting maintenance..."
  vacuum_database
  rotate_logs
  ab::log::success "Maintenance complete"
}

run_maintenance
```

---

## Step 4: The Mutex Module (Higher Level)

The `mutex` module adds timeout loops, `wait` without acquiring, and `release_all`:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import mutex log

# Safe release of all mutexes on exit
trap 'ab::mutex::release_all' EXIT INT TERM

# Protect a critical section
ab::mutex::with "config-reload" reload_application_config

# Wait for a running operation to complete (without acquiring)
if ab::mutex::is_held "migration"; then
  ab::log::info "Migration in progress — waiting..."
  ab::mutex::wait "migration" 300   # wait up to 5 minutes
  ab::log::info "Migration complete — proceeding"
fi
```

---

## Step 5: Parallel Tasks with Shared State

Combine tasks and locks for safe concurrent access:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task lock log format

RESULT_FILE="/tmp/results-$$.txt"
: > "${RESULT_FILE}"   # create/truncate

process_item() {
  local item="$1"
  local result

  # Do work (no lock needed — read-only)
  result="$(compute_heavy "${item}")"

  # Lock only when writing shared state
  ab::lock::with "results" bash -c "
    echo '${item}=${result}' >> '${RESULT_FILE}'
  "
}

ITEMS=("alpha" "beta" "gamma" "delta" "epsilon")

ab::task::set_max_jobs 4

for item in "${ITEMS[@]}"; do
  ab::task::run_async process_item "${item}"
done
ab::task::wait_all

ab::log::success "Results:"
while IFS='=' read -r key val; do
  ab::log::info "  ${key} → ${val}"
done < "${RESULT_FILE}"
```

---

## Step 6: Preventing Duplicate Script Runs

A classic use case — one instance at a time:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

# Lock named after this script — prevents two instances
# (acquire with TIMEOUT_S=0: single non-blocking attempt)
SCRIPT_LOCK="$(basename "$0" .sh)"

if ! ab::lock::acquire "${SCRIPT_LOCK}" 0 2>/dev/null; then
  OWNER="$(ab::lock::owner "${SCRIPT_LOCK}")"
  ab::log::warn "Another instance of ${SCRIPT_LOCK} is running (PID: ${OWNER})"
  exit 0
fi

trap 'ab::lock::release "${SCRIPT_LOCK}"' EXIT
ab::log::info "Lock acquired — single instance confirmed"

# ... rest of script
```

---

## Step 7: Cross-Process Counter

Safe counter that works across multiple shell processes:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

COUNTER_FILE="/var/run/myapp/request-count"
: > "${COUNTER_FILE}"

# Thread-safe atomic increment
increment_counter() {
  local count=0
  ab::lock::with "request-counter" bash -c "
    count=\$(cat '${COUNTER_FILE}' 2>/dev/null || echo 0)
    echo \$(( count + 1 )) > '${COUNTER_FILE}'
  "
}

# Read current value (no lock needed — reads are atomic for small files)
get_counter() {
  cat "${COUNTER_FILE}" 2>/dev/null || echo 0
}

# Test with 100 concurrent increments
for i in {1..100}; do
  increment_counter &
done
wait

ab::log::info "Final count: $(get_counter)"  # → 100
```

---

## Lock State and Debugging

```bash
# List all active locks
ab::lock::list
# ── Active Locks ──
#   deployment                     pid=12345   host=builder-01 [ours]
#   config-reload                  pid=12389   host=builder-01

# Check if a specific lock is held
ab::lock::is_locked "deployment" && ab::log::warn "Deploy in progress"

# Get the PID holding a lock
PID="$(ab::lock::owner "deployment")"

# A stale lock (holder provably dead) is recovered automatically by the
# next acquire under the claim protocol — there is no force-release API:
# a lock held by a LIVE process must never be removed behind its owner's back.
```

---

## Concurrency Patterns Summary

| Pattern | Code | Use when |
|---|---|---|
| Protected section | `ab::lock::with NAME fn` | Simple critical sections |
| Acquire + release | `acquire` + `trap release` | Complex critical sections |
| Try once | `ab::lock::try NAME cmd` | Skip if busy |
| Wait for other | `ab::mutex::wait NAME` | Coordination |
| Prevent duplicates | `acquire "$(basename "$0")" 0` | Cron jobs |
| Parallel + shared | task + lock per write | High-throughput concurrent work |

---

## Common Mistakes

### ❌ Long critical sections

```bash
# BAD: Lock held during slow network call
ab::lock::acquire "data"
result="$(curl slow-api.example.com)"  # could take 30s!
write_result "${result}"
ab::lock::release "data"

# GOOD: Minimize lock duration
result="$(curl slow-api.example.com)"  # no lock during slow work
ab::lock::with "data" write_result "${result}"
```

### ❌ Nested locks in wrong order (deadlock)

```bash
# BAD: Deadlock if two functions call each other concurrently
func_a() {
  ab::lock::acquire "lock-a"
  ab::lock::acquire "lock-b"   # ← hangs if func_b already holds lock-b
  ...
}
func_b() {
  ab::lock::acquire "lock-b"
  ab::lock::acquire "lock-a"   # ← hangs if func_a already holds lock-a
  ...
}

# GOOD: Always acquire locks in the same order
LOCK_ORDER=("lock-a" "lock-b")
```

---

## Next Steps

- [Tutorial 5: Plugin Development](05-plugin-development.md) — extend the runtime
- [Lock Subsystem Wiki](../../wiki/Lock-Subsystem) — internals deep-dive
- [Task Module API](../api/modules/task.md) — full task engine reference
- [Lock Module API](../api/modules/lock.md) — full lock API
