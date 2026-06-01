# Lock Subsystem Internals

Deep technical documentation for `runtime/lock.sh` — the file-based mutex system.

---

## Design Rationale

AstraBash uses `mkdir(2)` for mutual exclusion rather than `flock(1)`:

| Approach | Availability | NFS Safe | Atomic |
|---|---|---|---|
| `flock` (Linux) | Linux only | No | Yes |
| `lockf` | BSD | Partial | Yes |
| `mkdir(2)` | POSIX universal | NFSv4 yes | Yes |
| `open(O_CREAT\|O_EXCL)` | POSIX universal | Partial | Yes |

`mkdir(2)` is the most portable atomic operation available on all POSIX systems including macOS, Linux, *BSD, Solaris, and AIX.

---

## Lock Directory Structure

Each lock creates a directory at `${AB_LOCK_DIR}/<name>.lock/` containing:

```
${AB_LOCK_DIR}/database.lock/
  pid             ← holder's PID (integer)
  timestamp       ← acquisition Unix timestamp
  timeout         ← configured timeout for this lock
```

The directory itself is the lock. The files are metadata.

---

## Acquisition Algorithm

```bash
ab::lock::acquire "database" 30   # timeout: 30 seconds
```

```
1. mkdir "${AB_LOCK_DIR}/database.lock"
   ├── Success (ENOENT→created): WE HOLD THE LOCK
   │   ├── Write PID to database.lock/pid
   │   ├── Write timestamp to database.lock/timestamp
   │   └── Return 0
   │
   └── Failure (EEXIST): directory already exists
       ├── Read PID from database.lock/pid
       ├── Check: kill -0 "${pid}"
       │   ├── Success (process alive): contention
       │   │   ├── elapsed > timeout? → return 1
       │   │   ├── sleep "${AB_LOCK_POLL}"
       │   │   └── retry from step 1
       │   │
       │   └── Failure (process dead): stale lock
       │       ├── rm -rf "${AB_LOCK_DIR}/database.lock"
       │       └── retry from step 1 (immediate)
       │
       └── PID file doesn't exist: race condition window
           ├── sleep 0.01 (let winner finish writing metadata)
           └── retry from step 1
```

---

## Stale Lock Recovery

When the lock holder terminates without releasing, the lock directory remains:

```
Lock dir:  database.lock/
  pid:     12345   ← dead process
```

Next acquirer:
1. `mkdir` fails (EEXIST)
2. Reads `pid` = 12345
3. `kill -0 12345` fails (no such process)
4. `rm -rf "${AB_LOCK_DIR}/database.lock"` — removes stale lock
5. Retries `mkdir` — succeeds

Recovery is automatic and transparent. No manual intervention required.

---

## Release Implementation

```bash
ab::lock::release "database"
```

Validates ownership before releasing:

```bash
_ab_lock_release() {
  local name="$1"
  local lock_dir="${AB_LOCK_DIR}/${name}.lock"
  local pid_file="${lock_dir}/pid"

  # Verify we hold this lock
  if [[ ! -d "${lock_dir}" ]]; then
    # Already released or never acquired — silently OK
    return 0
  fi

  local holder_pid
  holder_pid="$(cat "${pid_file}" 2>/dev/null || echo "0")"

  if [[ "${holder_pid}" != "$$" ]]; then
    # We don't hold this lock — don't release it
    return 1
  fi

  # Release
  rm -rf "${lock_dir}"
}
```

---

## RAII Pattern Implementation

```bash
ab::lock::with() {
  local name="$1"; shift

  ab::lock::acquire "${name}" 30 || {
    ab::log::fatal "Could not acquire lock '${name}'"
  }

  # Register cleanup trap (stacked with existing traps)
  ab::signal::on EXIT "ab::lock::release '${name}'"

  # Run the command
  "$@"
  local rc=$?

  # Release
  ab::lock::release "${name}"
  ab::signal::off EXIT "ab::lock::release '${name}'"

  return "${rc}"
}
```

---

## Cross-Process Locking

For cross-process locking to work, all processes must use the same directory:

```bash
# Process A
export AB_LOCK_DIR="/var/run/myapp/locks"
ab::lock::acquire "database" 30

# Process B (must use same directory)
export AB_LOCK_DIR="/var/run/myapp/locks"  # MUST match
ab::lock::acquire "database" 30   # blocks until A releases
```

**`export` is mandatory.** Without it, child processes don't inherit the variable.

---

## Testing Considerations

Lock tests must isolate their lock directory to prevent interference:

```bash
# Each test gets its own lock directory
export AB_LOCK_DIR; AB_LOCK_DIR="$(mktemp -d)"
source "${AB_ROOT_DIR}/runtime/lock.sh"

# Subshells need the exported variable
(
  # AB_LOCK_DIR is inherited via export
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::acquire "test_lock" 1
) || true

# Cleanup
rm -rf "${AB_LOCK_DIR}"
```

---

## Performance

| Operation | Time (bare metal) | Time (cloud VM) |
|---|---|---|
| `acquire` (uncontended) | ~1ms | ~10ms |
| `release` | ~0.5ms | ~5ms |
| `is_locked` | ~0.2ms | ~2ms |
| `with` (overhead only) | ~2ms | ~15ms |
| Recovery (stale lock) | ~3ms | ~25ms |

The `mkdir` system call is the dominant cost — O(1) regardless of contention.

---

## Lock List Implementation

```bash
ab::lock::list() {
  # Print: name holder_pid timestamp
  local lock_dir
  for lock_dir in "${AB_LOCK_DIR}/"*.lock; do
    [[ -d "${lock_dir}" ]] || continue
    local name; name="$(basename "${lock_dir}" .lock)"
    local pid; pid="$(cat "${lock_dir}/pid" 2>/dev/null || echo "?")"
    local ts; ts="$(cat "${lock_dir}/timestamp" 2>/dev/null || echo "?")"
    printf '%s\t%s\t%s\n' "${name}" "${pid}" "${ts}"
  done
}
```

This is safe to call concurrently — it only reads.
