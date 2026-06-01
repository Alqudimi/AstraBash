# lock — File-Based Mutex

The `lock` module provides POSIX-atomic mutual exclusion using `mkdir(2)`. It prevents race conditions between multiple shell processes accessing shared resources.

```bash
ab::import lock
```

---

## Core API

### `ab::lock::acquire NAME [TIMEOUT] [MAX_TRIES]`

Acquire a named lock. Blocks until the lock is available or timeout is reached.

| Parameter | Default | Description |
|---|---|---|
| `NAME` | required | Lock identifier |
| `TIMEOUT` | `30` | Seconds to wait |
| `MAX_TRIES` | derived | Max poll attempts |

```bash
# Acquire with default 30s timeout
ab::lock::acquire "my-resource"

# Acquire with 60s timeout
ab::lock::acquire "deployment" 60

# Do critical work
update_config
restart_service

# Always release after work
ab::lock::release "my-resource"
```

### `ab::lock::release NAME`

Release a named lock.

```bash
ab::lock::release "my-resource"
```

### `ab::lock::with NAME FUNCTION [ARGS...]`

Acquire lock, run FUNCTION, then release — automatically, even on failure.

```bash
# This is the safest pattern — lock is always released
ab::lock::with "db-migration" run_migration

# With arguments
ab::lock::with "file-write" write_to_file "/tmp/output.txt" "data"

# With inline code using eval
ab::lock::with "counter" bash -c '
  COUNT=$(cat /tmp/count.txt 2>/dev/null || echo 0)
  echo $(( COUNT + 1 )) > /tmp/count.txt
'
```

### `ab::lock::try_acquire NAME`

Try to acquire without blocking. Returns 0 on success, 1 if already held.

```bash
if ab::lock::try_acquire "fast-resource"; then
  do_work
  ab::lock::release "fast-resource"
else
  ab::log::info "Resource busy — skipping"
fi
```

---

## Checking Lock State

### `ab::lock::is_held NAME`

Exit 0 if lock is currently held by any process.

```bash
if ab::lock::is_held "deployment"; then
  ab::log::warn "A deployment is already in progress"
fi
```

### `ab::lock::owner NAME`

Print the PID of the process holding the lock.

```bash
PID="$(ab::lock::owner "deployment")"
ab::log::info "Lock held by PID: ${PID}"
```

### `ab::lock::list`

List all currently held locks.

```bash
ab::lock::list
# → deployment (PID: 12345)
# → db-migration (PID: 12389)
```

---

## Stale Lock Recovery

AstraBash lock files store the owner's PID. If the owner process dies, the lock becomes stale. The acquire function automatically detects and removes stale locks:

```bash
# Automatic: stale lock from dead process is auto-cleared before blocking
ab::lock::acquire "my-lock"

# Manual: force-remove a stale lock
ab::lock::force_release "my-lock"

# Check if a lock is stale (held by a dead process)
ab::lock::is_stale "my-lock"
```

**How stale detection works:**
```bash
# When acquiring a held lock, AstraBash does:
# 1. Read PID from lock file
# 2. kill -0 ${PID}  → check if process still exists
# 3. If kill -0 fails → process is dead → lock is stale
# 4. rm -rf the lock dir → lock is now free
```

---

## Lock Configuration

### `AB_LOCK_DIR`

Directory where lock files are created (default: `/tmp/astrabash.locks`).

```bash
export AB_LOCK_DIR="/var/run/myapp/locks"
source astrabash.sh
```

### `AB_LOCK_POLL_INTERVAL`

Polling interval in milliseconds (default: `100`).

```bash
export AB_LOCK_POLL_INTERVAL=50   # poll more frequently
```

---

## Patterns

### Prevent Duplicate Script Runs

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

# Prevent two instances of this script running simultaneously
if ! ab::lock::try_acquire "$(basename "$0")"; then
  echo "Another instance is already running. Exiting."
  exit 0
fi
trap 'ab::lock::release "$(basename "$0")"' EXIT

# ... rest of script
```

### Protecting a Shared Counter File

```bash
increment_counter() {
  local file="/tmp/counter.txt"
  local count
  count="$(cat "${file}" 2>/dev/null || echo 0)"
  echo "$(( count + 1 ))" > "${file}"
}

# Safe: only one process modifies the file at a time
ab::lock::with "counter" increment_counter

# From multiple background jobs:
for i in {1..10}; do
  ab::lock::with "counter" increment_counter &
done
wait
cat /tmp/counter.txt  # → 10 (guaranteed, no lost updates)
```

### Protected Log Writing

```bash
log_to_shared_file() {
  local msg="$1"
  local logfile="/var/log/shared.log"
  ab::lock::with "shared-log" bash -c "echo '[$(date)] ${msg}' >> ${logfile}"
}

# Multiple processes can call this concurrently — no interleaved lines
```

### Timeout Handling

```bash
# Fail fast if lock is not available within 5 seconds
if ! ab::lock::acquire "critical-resource" 5 2>/dev/null; then
  ab::log::error "Could not acquire lock in 5s — another process may be hung"
  exit 1
fi

# ... do work ...
ab::lock::release "critical-resource"
```

---

## Lock vs Mutex

Both provide mutual exclusion, but for different use cases:

| Feature | `lock` | `mutex` |
|---|---|---|
| Scope | Cross-process (any PIDs) | Cross-process |
| API level | Low-level (acquire/release) | Higher-level (with/try/wait) |
| Stale detection | Yes | Yes |
| Use when | Simple critical sections | Named mutex patterns, timeout loops |
| Module | `lock` (runtime subsystem) | `mutex` (module) |

---

## How It Works

`mkdir(2)` is POSIX-guaranteed to be atomic — only one process can create a directory at a time. This makes it a reliable mutex primitive without `flock` (which has portability issues):

```
Process A         Process B
  │                 │
  ├─ mkdir lock_dir ┤ ← only ONE succeeds
  │  SUCCEED        │  FAIL
  │                 ├─ poll & wait
  │  do work        │
  ├─ rmdir lock_dir │
  │                 ├─ mkdir lock_dir
  │                 │  SUCCEED
  │                 ├─ do work
  │                 ├─ rmdir lock_dir
```

---

## See Also

- [mutex module](../index.md#mutex) — higher-level mutex API
- [task module](../index.md#task) — async tasks that often need locking
- [Lock Subsystem wiki](../../wiki/Lock-Subsystem) — in-depth internals
- [AstraBash lock patterns skill](../../.agents/skills/astrabash-lock-patterns) — advanced patterns
