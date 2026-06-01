# Tutorial 4: Locking and Concurrency Safety

This tutorial covers AstraBash's concurrency primitives — the lock subsystem and mutex module — for safe shared resource access.

**Prerequisites:** Completed [Tutorial 3](03-async-tasks.md)

**Time required:** ~25 minutes

---

## 4.1 — The Problem: Concurrent Writes

Without coordination, concurrent writes to shared resources cause data corruption:

```bash
# Two processes running simultaneously WITHOUT a lock:
append_log "Process A: starting"
# --- Process B also calls append_log here ---
append_log "Process A: done"
```

Log entries get interleaved, truncated, or lost.

---

## 4.2 — Basic Lock Usage

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

REPORT_FILE="/tmp/report.txt"

# Without a lock — concurrent writes corrupt the file
write_to_report() {
  local line="$1"
  printf '%s\n' "${line}" >> "${REPORT_FILE}"
}

# WITH a lock — safe concurrent writes
write_to_report_safe() {
  local line="$1"

  if ab::lock::acquire "report_writer" 10; then
    printf '%s\n' "${line}" >> "${REPORT_FILE}"
    ab::lock::release "report_writer"
  else
    ab::log::error "Could not write to report (lock timeout)"
    return 1
  fi
}

write_to_report_safe "Line 1"
write_to_report_safe "Line 2"
write_to_report_safe "Line 3"
```

---

## 4.3 — RAII-Style Locking

The safest pattern — lock is automatically released even if the command fails:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

process_with_lock() {
  local resource="$1"

  # Lock is held for the duration of the command
  # Automatically released even if the command exits/fails
  ab::lock::with "resource_${resource}" bash -c "
    echo 'Processing ${resource}...'
    sleep 2
    echo '${resource} done'
  "
}

process_with_lock "database"
process_with_lock "cache"
```

---

## 4.4 — Non-Blocking Lock Attempt

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log

run_or_skip() {
  local job="$1"

  # Try to acquire immediately — don't wait if another instance is running
  if ! ab::lock::acquire "${job}" 0; then
    ab::log::warn "${job} is already running — skipping this run"
    return 0
  fi

  trap 'ab::lock::release "${job}"' EXIT

  ab::log::info "Starting ${job}..."
  # ... do the work ...
  sleep 5
  ab::log::success "${job} complete"

  ab::lock::release "${job}"
  trap - EXIT
}

run_or_skip "nightly_backup"
```

---

## 4.5 — Cross-Process Locking

For locks across multiple processes or scripts:

```bash
# CRITICAL: export AB_LOCK_DIR so all processes use the same directory
export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"
```

```bash
# Script A (process 1)
export AB_LOCK_DIR="/var/run/myapp/locks"
source astrabash.sh

ab::lock::acquire "shared_db" 60
# ... do database work ...
ab::lock::release "shared_db"
```

```bash
# Script B (process 2 — running simultaneously)
export AB_LOCK_DIR="/var/run/myapp/locks"  # same directory!
source astrabash.sh

ab::lock::acquire "shared_db" 60    # waits for Script A to release
# ... now safe to access the database ...
ab::lock::release "shared_db"
```

---

## 4.6 — The Mutex Module

A higher-level API over the lock subsystem:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import mutex log

# Exact same behavior as lock, but through the module layer
ab::mutex::acquire "database" 30
ab::log::info "Holding database mutex"
ab::mutex::release "database"

# RAII-style
ab::mutex::with "cache" bash -c 'update_cache; verify_cache'

# Check state
if ab::mutex::is_held "database"; then
  ab::log::info "database mutex is held by PID $(ab::mutex::owner "database")"
fi

# Release all mutexes held by current process (cleanup)
ab::mutex::release_all
```

---

## 4.7 — Lock + Async Task Pattern

Combine locking with async tasks for safe parallel work with exclusive sections:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# Worker function — parallel work with exclusive write section
process_item() {
  local item="$1"

  # Parallel part — no lock needed (each item independent)
  local result
  result="$(compute "${item}")"  # expensive computation

  # Serial part — lock for exclusive write
  ab::lock::acquire "output_writer" 30
  printf '%s: %s\n' "${item}" "${result}" >> /tmp/results.txt
  ab::lock::release "output_writer"

  printf '%s processed\n' "${item}"
}
export -f process_item AB_ROOT_DIR
export AB_LOCK_DIR AB_PLUGINS_ENABLED AB_BOOT_MODE

ITEMS=("a" "b" "c" "d" "e")
declare -A tids=()

for item in "${ITEMS[@]}"; do
  ab::task::run_async bash -c "
    source '${AB_ROOT_DIR}/astrabash.sh'
    ab::import task log
    process_item '${item}'
  "
  tids["${item}"]="${_AB_TASK_LAST_ID}"
done

for item in "${ITEMS[@]}"; do
  ab::task::wait "${tids[${item}]}"
  ab::log::success "$(ab::task::output "${tids[${item}]}")"
done

ab::log::success "All items processed"
cat /tmp/results.txt
```

---

## 4.8 — Stale Lock Recovery

AstraBash automatically recovers from stale locks (when a lock holder died):

```bash
# Simulate a stale lock (holder crashed)
mkdir -p "${AB_LOCK_DIR}/mylock.lock"
printf '99999' > "${AB_LOCK_DIR}/mylock.lock/pid"   # dead PID

# Next acquire attempt automatically recovers:
ab::lock::acquire "mylock" 5
# → kill -0 99999 fails (process doesn't exist)
# → removes stale lock directory
# → acquires successfully
ab::log::success "Acquired (recovered from stale lock)"
ab::lock::release "mylock"
```

---

## 4.9 — Inspecting Lock State

```bash
# List all active locks
ab::lock::list
# → mylock    12345    1735900000
# → (name)    (holder PID)  (timestamp)

# Check a specific lock
if ab::lock::is_locked "database"; then
  ab::log::info "Lock held by PID: $(ab::lock::owner "database")"
else
  ab::log::info "Lock is free"
fi

# Clean up all locks held by this process
ab::lock::cleanup
```

---

## Summary

| Function | Purpose |
|---|---|
| `ab::lock::acquire NAME [TIMEOUT]` | Blocking acquire (default: wait forever) |
| `ab::lock::release NAME` | Release the lock |
| `ab::lock::with NAME CMD` | RAII — auto-release after command |
| `ab::lock::is_locked NAME` | Check lock state |
| `ab::lock::owner NAME` | Get holder PID |
| `ab::lock::list` | List all active locks |
| `ab::lock::cleanup` | Release all locks (current process) |
| `export AB_LOCK_DIR` | Enable cross-process locking |

## Key Rules

1. **Always export `AB_LOCK_DIR`** for cross-process locks
2. **Use `with` for RAII** — no risk of forgotten release
3. **Use timeout 0** for non-blocking try-acquire
4. **Stale recovery is automatic** — no manual intervention needed

## Next Steps

- [Cookbook: DevOps Patterns](../cookbook/index.md#parallel-execution) — Real-world parallel patterns
- [Lock Subsystem Internals](../internals/lock-subsystem.md) — How `mkdir(2)` locking works
- [Advanced: Runtime Hooks](../advanced/runtime-hooks.md) — Signal handlers, context
