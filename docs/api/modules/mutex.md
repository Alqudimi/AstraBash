# mutex — Named Mutexes

The `mutex` module provides named mutual exclusion primitives — a higher-level wrapper over the lock subsystem with timeout support, owner tracking, and RAII-style patterns.

```bash
ab::import mutex
```

---

## Core API

### `ab::mutex::acquire NAME [TIMEOUT]`

Acquire a named mutex. Blocks until available or timeout expires.

```bash
ab::mutex::acquire "database"
# → critical section
ab::mutex::release "database"
```

### `ab::mutex::release NAME`

Release a named mutex.

### `ab::mutex::with NAME FUNCTION [ARGS...]`

Acquire mutex, execute FUNCTION, release automatically (even on error).

```bash
# Safest pattern — always released
ab::mutex::with "config-file" update_config
ab::mutex::with "shared-counter" bash -c 'echo $(( $(cat /tmp/n) + 1 )) > /tmp/n'
```

### `ab::mutex::try_acquire NAME`

Non-blocking acquire. Returns 0 on success, 1 if held.

```bash
if ab::mutex::try_acquire "optional-resource"; then
  do_optional_work
  ab::mutex::release "optional-resource"
else
  ab::log::debug "Resource busy, skipping"
fi
```

---

## Checking State

### `ab::mutex::is_held NAME`

Exit 0 if currently held.

```bash
ab::mutex::is_held "migration" && \
  ab::log::warn "Migration already running"
```

### `ab::mutex::owner NAME`

Print PID of the holding process.

```bash
OWNER="$(ab::mutex::owner "deployment")"
ab::log::info "Deployment owned by PID ${OWNER}"
```

### `ab::mutex::list`

List all active mutexes.

```bash
ab::mutex::list
# → database (PID 1234, held 45s)
# → config (PID 1235, held 2s)
```

---

## Timeout Patterns

### `ab::mutex::wait NAME [TIMEOUT]`

Wait until the mutex is released without acquiring it.

```bash
# Wait for a deployment to finish (up to 5 minutes)
ab::mutex::wait "deployment" 300
ab::log::info "Deployment completed"
```

### `ab::mutex::acquire_or_fail NAME TIMEOUT`

Acquire or exit non-zero immediately after timeout.

```bash
ab::mutex::acquire_or_fail "fast-resource" 5 || {
  ab::log::error "Resource not available in 5s"
  exit 1
}
```

---

## Release All

### `ab::mutex::release_all`

Release all mutexes held by the current process. Safe to call in EXIT traps.

```bash
trap 'ab::mutex::release_all' EXIT INT TERM
```

---

## Configuration

| Variable | Default | Description |
|---|---|---|
| `AB_MUTEX_DIR` | `/tmp/astrabash.locks` | Directory for mutex lock files |
| `AB_MUTEX_POLL_MS` | `100` | Polling interval in milliseconds |
| `AB_MUTEX_STALE_TIMEOUT` | `3600` | Seconds before a lock is considered stale |

---

## Mutex vs Lock

| Feature | `mutex` (module) | `lock` (runtime) |
|---|---|---|
| Higher-level API | ✅ | No |
| `wait` without acquiring | ✅ | No |
| `acquire_or_fail` | ✅ | No |
| `release_all` | ✅ | No |
| Use in modules | ✅ Recommended | ✅ |
| Available in `minimal` mode | No | ✅ (runtime) |

---

## See Also

- [lock module](lock.md) — lower-level lock primitives
- [task module](task.md) — async jobs that often use mutexes
- [Tutorial 4: Concurrency](../../tutorials/04-locking.md) — full concurrency guide
