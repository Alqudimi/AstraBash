# Lock Subsystem

> Complete reference for AstraBash's file-based mutex implementation (`runtime/lock.sh`).
> Covers the atomic `mkdir(2)` mechanism, the API, stale lock recovery, security considerations,
> and cross-process usage.

---

## Table of Contents

- [Overview](#overview)
- [How Atomic mkdir(2) Works](#how-atomic-mkdir2-works)
- [Why Not flock?](#why-not-flock)
- [Lock Directory Layout](#lock-directory-layout)
- [Core API](#core-api)
- [Usage Patterns](#usage-patterns)
- [Stale Lock Recovery](#stale-lock-recovery)
- [Cross-Process Locking](#cross-process-locking)
- [Security Considerations](#security-considerations)
- [Lock vs Mutex Module](#lock-vs-mutex-module)
- [Performance](#performance)
- [Diagnostics](#diagnostics)
- [Common Pitfalls](#common-pitfalls)

---

## Overview

The lock subsystem provides **mutual exclusion** — a guarantee that at most one process at a
time executes a critical section identified by a name string.

It is a **runtime subsystem** (Layer 2), which means it is always available after
`source astrabash.sh` without any `ab::import` call.

**Key properties:**
- **POSIX portable** — works on macOS, Linux, BSD, NFS, Docker volumes
- **Stale lock recovery** — automatically detects and removes locks from dead processes
- **Named locks** — any string can be a lock name
- **Cross-process** — works between separate shell processes (when `AB_LOCK_DIR` is exported)
- **No external dependencies** — uses only `mkdir`, `rmdir`, and `/proc` (or `kill -0`)
- **Composable** — multiple components can each hold different locks without coordination

---

## How Atomic `mkdir(2)` Works

The POSIX standard guarantees that `mkdir` is atomic on compliant filesystems:

```
Process A: mkdir /locks/mylock.lock   → success → holds lock
Process B: mkdir /locks/mylock.lock   → fails (EEXIST) → must wait
```

The atomicity guarantee means that even if Process A and Process B call `mkdir` simultaneously,
exactly one will succeed and the other will fail. There is no race window.

### Why This Is Correct

The POSIX specification for `mkdir()` (the system call) states:

> The directory is created with the file permission bits set to the value of the `mode`
> argument modified by the process' file creation mask. The created directory is empty.
> **If the directory already exists, `mkdir` returns `EEXIST`.**

The kernel's VFS layer ensures this is atomic — `open(2)` with `O_EXCL` (which `mkdir` uses
internally) is guaranteed to fail atomically if the path already exists.

### Filesystem Compatibility

| Filesystem | Atomic mkdir | Notes |
|---|---|---|
| ext4 (Linux) | ✅ | Standard |
| XFS (Linux) | ✅ | Standard |
| APFS (macOS) | ✅ | Standard |
| HFS+ (macOS) | ✅ | Standard |
| tmpfs | ✅ | In-memory, very fast |
| NFS v3 | ⚠️ | Atomic on compliant servers; not guaranteed on broken servers |
| NFS v4 | ✅ | Improved atomicity guarantees |
| CIFS/SMB | ⚠️ | Implementation-dependent |
| Docker volumes | ✅ | Uses underlying host filesystem |
| procfs/sysfs | ❌ | Not applicable (pseudo-filesystems) |

---

## Why Not `flock`?

| Feature | `flock` | `mkdir(2)` |
|---|---|---|
| Availability | Linux only | All POSIX systems (macOS, Linux, BSD) |
| Dependency | Requires `util-linux` package | Built into every OS |
| NFS support | Depends on NFS server config | Works on most NFS v4 |
| Docker | Works (usually) | Works always |
| Stale lock recovery | Automatic (OS cleans up on process death) | Manual (check PID) |
| Cross-process | Yes (file descriptor based) | Yes (filesystem based) |
| Shell portability | `bash` only | `sh`, `bash`, `zsh`, `ksh` all work |

**The decisive factor:** AstraBash targets macOS (Zsh users) and Linux (server users). `flock`
is unavailable on macOS without installing `util-linux` via Homebrew. `mkdir(2)` works everywhere.

---

## Lock Directory Layout

```
${AB_LOCK_DIR}/              ← default: /tmp/astrabash.locks.$$
└── <lock_name>.lock/        ← lock token (a directory)
    ├── pid                  ← PID of the lock holder
    ├── timestamp            ← Unix seconds when acquired (for debugging)
    └── timeout              ← configured timeout in seconds
```

### Why a Directory, Not a File?

`mkdir` is atomic; `open(..., O_CREAT|O_EXCL)` for a file is also atomic, but:
- A directory allows multiple metadata files inside it (`pid`, `timestamp`, `timeout`)
- A file with `O_CREAT|O_EXCL` would need a second write step for metadata
- `rmdir` requires the directory to be empty — prevents accidental double-release

### `AB_LOCK_DIR` Default

The default is `/tmp/astrabash.locks.${$}` (where `$$` is the current process's PID). This
means different processes use different lock directories by default, which is **wrong for
cross-process locking**.

**For cross-process locking, you MUST set and export `AB_LOCK_DIR`:**

```bash
export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"
```

---

## Core API

### `ab::lock::acquire`

```bash
ab::lock::acquire NAME [TIMEOUT_SECS]
```

Acquires the lock named `NAME`. Blocks until acquired or until `TIMEOUT_SECS` expires.

- `NAME` — any string identifying the resource
- `TIMEOUT_SECS` — how long to wait (default: 10 seconds, `AB_LOCK_DEFAULT_TIMEOUT`). `0` = single non-blocking attempt.
- The polling interval is configured with the `AB_LOCK_POLL_INTERVAL` environment variable (default: `0.05` seconds), not as an argument.

Returns: 0 on success, 1 on timeout

```bash
# Acquire with 10-second timeout
if ab::lock::acquire "database" 10; then
  do_database_work
  ab::lock::release "database"
else
  ab::log::fatal "Could not acquire database lock within 10 seconds"
fi
```

### `ab::lock::release`

```bash
ab::lock::release NAME
```

Releases the lock. Only the process that acquired the lock may release it: the release verifies BOTH the ownership token minted at acquire time AND the owner's real PID (`BASHPID`). A release that fails either proof is refused with a `[lock] WARN` and returns 1 — a freshly re-created foreign directory is never deleted.

Returns: 0 if released, 1 if refused (lock not owned by this process)

### `ab::lock::try`

```bash
ab::lock::try NAME CMD [ARGS...]
```

Attempts to acquire without waiting (a single attempt, like `acquire NAME 0`). On success, runs `CMD` under the lock and releases it afterwards; `CMD`'s exit code is propagated. On a held lock, returns 1 immediately without running anything.

Returns: CMD's exit code if the lock was acquired, 1 if the lock was held

```bash
if ab::lock::try "resource" do_work; then
  ab::log::info "work done under lock"
else
  ab::log::info "Resource busy — skipping"
fi
```

### `ab::lock::is_locked`

```bash
ab::lock::is_locked NAME
```

Checks if the lock is currently held by any process.

Returns: 0 if held, 1 if free

```bash
if ab::lock::is_locked "deploy_prod"; then
  ab::log::warn "Deployment already in progress"
  exit 1
fi
```

### `ab::lock::with`

```bash
ab::lock::with NAME CMD [ARGS...]
ab::lock::with_timeout TIMEOUT_SECS NAME CMD [ARGS...]
```

Acquires the lock, runs the command, then releases. The lock is always released even if
`COMMAND` fails — RAII-style — and `COMMAND`'s exit code is propagated. `with` uses the
default timeout; `with_timeout` takes the acquire timeout as its first argument.

```bash
# Lock is automatically released whether write_data succeeds or fails
ab::lock::with "report_file" bash -c '
  echo "New data" >> /var/log/report.txt
'

# With a function and a 10-second acquire timeout:
ab::lock::with_timeout 10 "critical_section" do_critical_work arg1 arg2
```

### `ab::lock::list`

```bash
ab::lock::list
```

Prints all active locks: name, owner PID, host, plus an `[ours]` marker for
locks owned by this process and a `[STALE]` marker for locks whose recorded
PID no longer exists.

```
── Active Locks ──
  report_file                     pid=12345   host=builder-01 [ours]
  database                        pid=12346   host=builder-01 [STALE]
```

### `ab::lock::cleanup`

```bash
ab::lock::cleanup
```

Releases all locks held by the current process (identified by token + PID).

Registered automatically in the EXIT trap (`AB_LOCK_AUTO_CLEANUP=1`), so locks are always cleaned up on process exit.

> **Note:** there is intentionally NO force-release that removes a lock
> unconditionally — that API class is exactly what caused lost critical
> sections before the token protocol (see the stale-recovery section). A
> stuck lock whose holder is provably dead is recovered automatically by
> the claim protocol; a lock held by a live process must never be removed
> behind its owner's back.

---

## Usage Patterns

### Basic Acquire/Release

```bash
ab::lock::acquire "resource_name" 30
do_critical_work
ab::lock::release "resource_name"
```

**Problem:** If `do_critical_work` exits unexpectedly (via `set -e`, SIGTERM, etc.), the lock
is never released.

### With EXIT Trap (Recommended)

```bash
ab::lock::acquire "resource_name" 30
trap 'ab::lock::release "resource_name"' EXIT

do_critical_work   # lock released on any exit path
```

**Or use `ab::signal::on`** (composable, doesn't overwrite):

```bash
ab::lock::acquire "resource_name" 30
ab::signal::on EXIT 'ab::lock::release "resource_name"'
```

### RAII Pattern (Best)

```bash
# lock is released automatically when the command completes or fails
ab::lock::with_timeout 30 "resource_name" bash -c '
  do_critical_work
  update_state
'
```

### Non-Blocking Lock

```bash
# Don't wait — skip if locked (try runs the command only when the lock is free)
ab::lock::try "optional_work" do_work || \
  ab::log::info "Another instance is already running this work — skipping"
```

### Deployment Pattern

```bash
# Prevent concurrent deployments to the same environment
LOCK_NAME="deploy_${ENVIRONMENT}"

if ! ab::lock::acquire "${LOCK_NAME}" 0 2>/dev/null; then
  ab::log::fatal "Another deployment to ${ENVIRONMENT} is already running"
fi

trap 'ab::lock::release "${LOCK_NAME}"' EXIT

ab::log::info "Starting deployment to ${ENVIRONMENT}..."
deploy
ab::log::success "Deployment to ${ENVIRONMENT} complete"
```

### Safe Concurrent File Writes

```bash
# Multiple processes can safely write to the same file
append_to_log() {
  local line="$1"
  local logfile="/var/log/myapp.log"

  ab::lock::acquire "myapp_log" 10
  printf '%s\n' "${line}" >> "${logfile}"
  ab::lock::release "myapp_log"
}
```

---

## Stale Lock Recovery

If a lock holder crashes without releasing the lock:

```
1. Lock directory remains: /var/run/locks/myresource.lock/
   with pid file containing "12345"

2. Another process tries to acquire:
   mkdir /var/run/locks/myresource.lock → fails (EEXIST)

3. Read pid file: holder_pid=12345

4. Check if process is alive:
   kill -0 12345 → exits non-zero (process doesn't exist)

5. Stale lock detected → remove lock directory:
   rm -rf /var/run/locks/myresource.lock/

6. Retry acquisition:
   mkdir /var/run/locks/myresource.lock → success
```

This recovery is **automatic and transparent**. No manual intervention needed.

### Stale Lock Edge Case: PID Reuse

On systems with short PID lifetimes (< 65,536 PIDs), a new process might reuse the same PID.
This is extremely unlikely but theoretically possible. AstraBash also checks the lock's
`timestamp` file: if the lock is older than `TIMEOUT_SECS × 3`, it is considered stale
regardless of whether the PID is alive.

---

## Cross-Process Locking

For locks to work between separate processes, they must share the same `AB_LOCK_DIR`:

```bash
# ── Script A ──────────────────────────────────────────────────────────────────
export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"
source astrabash.sh

ab::lock::acquire "shared_resource" 30
echo "A holds the lock"
sleep 5
ab::lock::release "shared_resource"

# ── Script B (runs concurrently) ──────────────────────────────────────────────
export AB_LOCK_DIR="/var/run/myapp/locks"   # SAME directory
source astrabash.sh

ab::lock::acquire "shared_resource" 30    # waits for A to release
echo "B holds the lock"
ab::lock::release "shared_resource"
```

**The `export` is mandatory.** Without it, child processes use the default
`/tmp/astrabash.locks.${PID}` (per-process), and the lock is invisible to other processes.

### Verifying Cross-Process Lock Visibility

```bash
export AB_LOCK_DIR="/tmp/test_locks"
mkdir -p "${AB_LOCK_DIR}"

# In terminal 1:
source astrabash.sh && ab::lock::acquire "test" 60
echo "PID $$ holds lock"

# In terminal 2 (same AB_LOCK_DIR):
source astrabash.sh && ab::lock::is_locked "test" && echo "lock is held"
# → should print "lock is held"
```

---

## Security Considerations

### Default `/tmp` is Insecure

The default `AB_LOCK_DIR=/tmp/astrabash.locks.$$` is in `/tmp`, which is world-writable.
Any local user can:
- Create a lock directory, preventing your script from acquiring it (denial of service)
- Read the `pid` file to see which process holds the lock

**For security-sensitive applications:**

```bash
# Use a restricted directory
export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"
chmod 700 "${AB_LOCK_DIR}"         # only owner can read/write
chown "${USER}:${USER}" "${AB_LOCK_DIR}"
```

### Lock Name Injection

```bash
# DANGEROUS: user-controlled lock name
name="$(get_user_input)"
ab::lock::acquire "${name}"   # if name = "../../etc/foo", can be path traversal

# SAFE: sanitize the lock name
safe_name="${name//[^a-zA-Z0-9_-]/_}"
ab::lock::acquire "${safe_name}"
```

---

## Lock vs Mutex Module

| Feature | `lock` (runtime) | `mutex` module |
|---|---|---|
| `ab::import` required | No | Yes (`ab::import mutex`) |
| API prefix | `ab::lock::*` | `ab::mutex::*` |
| Implementation | Atomic `mkdir(2)` | Wraps `lock` subsystem |
| When to use | Always available, core usage | When you prefer the module namespace |

`ab::mutex::*` is a thin wrapper around `ab::lock::*` with the same semantics:

```bash
ab::import mutex

ab::mutex::acquire "resource" 30    # = ab::lock::acquire "resource" 30
ab::mutex::release "resource"       # = ab::lock::release "resource"
ab::mutex::with "resource" 30 CMD    # = ab::lock::with_timeout 30 "resource" CMD
```

Use whichever API you prefer. They are interchangeable.

---

## Performance

| Operation | Time |
|---|---|
| `acquire` (uncontended) | ~1ms |
| `release` | ~0.5ms |
| `try_acquire` (fail, contended) | ~0.5ms |
| `is_held` | ~0.5ms |
| `with` overhead | ~2ms (acquire + release) |
| 100 acquire+release cycles | ~150ms |
| Stale lock detection + recovery | ~5ms |

Lock overhead is dominated by filesystem operations (`mkdir`, `rmdir`, file reads).
On tmpfs (`/tmp`), this is the fastest. On networked filesystems (NFS), it can be much slower.

---

## Diagnostics

```bash
# List all active locks
ab::lock::list

# Check a specific lock
ab::lock::is_locked "my_resource" && echo "locked" || echo "free"

# Who holds the lock?
ab::lock::owner "my_resource"

# How long has it been held?
cat "${AB_LOCK_DIR}/my_resource/ts"   # acquisition epoch in milliseconds
```

---

## Common Pitfalls

| Pitfall | Symptom | Fix |
|---|---|---|
| Not exporting `AB_LOCK_DIR` | Cross-process lock doesn't work | `export AB_LOCK_DIR` |
| Not releasing on failure | Lock stuck after error | Use `ab::lock::with` or EXIT trap |
| Lock name with `/` | Path traversal risk | Sanitize: `${name//\//_}` |
| `/tmp` in multi-user env | DoS attack possible | Use restricted directory + `chmod 700` |
| `acquire` without timeout | Hangs forever on contention | Always specify a timeout |
| Forgetting `mkdir -p ${AB_LOCK_DIR}` | `acquire` fails immediately | Create dir before acquiring |
