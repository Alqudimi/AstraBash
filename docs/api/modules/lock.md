# lock — File-Based Mutex

The `lock` runtime subsystem provides POSIX-atomic mutual exclusion using `mkdir(2)`. It prevents race conditions between multiple shell processes accessing shared resources. Ownership is enforced with a per-lock **token** plus the owner's **real PID** (`BASHPID`), so a lock can only ever be released by the process that acquired it.

```bash
ab::import lock   # or: source runtime/lock.sh directly in fast boot mode
```

---

## Core API

### `ab::lock::acquire NAME [TIMEOUT_S]`

Acquire a named lock. Blocks until the lock is available or the timeout expires.

| Parameter | Default | Description |
|---|---|---|
| `NAME` | required | Lock identifier |
| `TIMEOUT_S` | `10` (`AB_LOCK_DEFAULT_TIMEOUT`) | Seconds to wait. `0` = single non-blocking attempt |

Returns 0 on success, 1 on timeout.

```bash
# Acquire with the default timeout (10s)
ab::lock::acquire "my-resource"

# Acquire with a 60s timeout
ab::lock::acquire "deployment" 60

# Do critical work
update_config
restart_service

# Always release after work
ab::lock::release "my-resource"
```

```bash
# TIMEOUT_S=0: single attempt, never blocks (flock -n semantics).
# On a held lock this returns 1 immediately instead of spinning.
ab::lock::acquire "my-resource" 0 || echo "busy — skipping"
```

#### Not re-entrant

`ab::lock::acquire` is **not re-entrant**. Acquiring a lock that this same
process already holds fails with rc=1 — the mkdir-based claim fails, the
holder is alive (it is us), so stale recovery never fires and the call simply
times out. Verified contract (2.3.23):

| Call on a lock we already hold | Result |
|---|---|
| `ab::lock::acquire X 0` | rc=1 **immediately** (~15ms) |
| `ab::lock::acquire X 1` | rc=1 **after the full 1s timeout** |
| `ab::lock::release X` then `ab::lock::acquire X 0` | rc=0 — re-acquire after release is fine |

There is no owner counter and no recursion depth. Structure code so the lock
is taken exactly once at the outermost boundary — or hand the body to
[`ab::lock::with`](#ablockwith-name-cmd-args), which acquires, runs, and
always releases:

```bash
# WRONG — inner blocks for the whole timeout, then returns 1:
outer() {
  ab::lock::acquire "resource"
  inner                # inner tries to acquire "resource" again → rc=1
  ab::lock::release "resource"
}

# RIGHT — acquire once at the boundary:
inner() { echo "critical section"; }
outer() {
  ab::lock::with "resource" inner
}

# RIGHT — re-entrancy by explicit flag when the call graph truly overlaps:
_AB_IN_RESOURCE=0
guarded() {
  if (( _AB_IN_RESOURCE )); then body; return; fi
  _AB_IN_RESOURCE=1
  ab::lock::with "resource" body
  _AB_IN_RESOURCE=0
}
```

### `ab::lock::release NAME`

Release a named lock. Two ownership proofs are required; anything else is refused with a `[lock] WARN` on stderr and rc=1:

1. **Token match** — the random token this process minted at acquire time. A freshly re-created foreign directory carries a different token and can never be deleted by our release.
2. **PID match** — the recorded owner PID must equal this process's `BASHPID` (`${BASHPID:-${$}}`). This closes cross-process release through subshell token inheritance.

```bash
ab::lock::release "my-resource"
```

### `ab::lock::with NAME CMD [ARGS...]`

Acquire lock, run CMD, then release — automatically, even when CMD fails. CMD's exit code is propagated.

```bash
# This is the safest pattern — lock is always released
ab::lock::with "db-migration" run_migration

# With arguments
ab::lock::with "file-write" write_to_file "/tmp/output.txt" "data"

# With a shell snippet
ab::lock::with "counter" bash -c '
  COUNT=$(cat /tmp/count.txt 2>/dev/null || echo 0)
  echo $(( COUNT + 1 )) > /tmp/count.txt
'
```

### `ab::lock::with_timeout TIMEOUT_S NAME CMD [ARGS...]`

Like `ab::lock::with`, with an explicit timeout for the acquire phase.

```bash
ab::lock::with_timeout 5 "deploy" deploy_app || echo "could not lock within 5s"
```

### `ab::lock::try NAME CMD [ARGS...]`

Non-blocking: attempt the lock **immediately** (single attempt, no wait). Returns 1 if the lock is held — CMD is not run. On success, CMD runs under the lock and the lock is released afterwards; CMD's exit code is propagated.

```bash
if ab::lock::try "fast-resource" do_work; then
  echo "work done under lock"
else
  echo "Resource busy — skipping"
fi
```

---

## Checking Lock State

### `ab::lock::is_locked NAME`

Exit 0 if the lock is currently held by any process.

```bash
if ab::lock::is_locked "deployment"; then
  echo "A deployment is already in progress"
fi
```

### `ab::lock::owner NAME`

Print the PID of the process holding the lock (empty string if free).

```bash
PID="$(ab::lock::owner "deployment")"
echo "Lock held by PID: ${PID}"
```

### `ab::lock::list`

List all currently active locks with owner PID, host and a stale marker.

```bash
ab::lock::list
# ── Active Locks ──
#   deployment                     pid=12345   host=builder-01 [ours]
#   db-migration                   pid=12389   host=builder-01 [STALE]
```

### `ab::lock::cleanup`

Release every lock owned by this process. Installed as an EXIT trap by default (`AB_LOCK_AUTO_CLEANUP=1`); safe to call manually as well.

```bash
trap 'ab::lock::cleanup' EXIT
```

---

## Stale Lock Recovery

Lock directories record the owner's PID. If that process dies, the lock becomes stale and acquire recovers it automatically — under a protocol that can never destroy a live holder's lock:

```text
1. The pid file must name a DEAD process (a live holder is never touched).
2. The directory must be at least 2 seconds old (grace period).
3. The stale dir is claimed by an ATOMIC RENAME to a private .dead.*
   tombstone, then RE-VERIFIED inside the tomb before removal: two
   contenders that both saw the same dead lock cannot double-recover —
   one rename wins, the loser retries mkdir. If the claimed tomb turns
   out to hold a live holder's dir, it is restored untouched.
```

```bash
# Automatic: a stale lock from a dead process is cleared before blocking
ab::lock::acquire "my-lock"
ab::lock::release "my-lock"
```

### Orphaned tombstone sweep

A process that dies between the rename-claim and the final `rm -rf` leaves its `.dead.*` tombstone behind. Tombstones never sit on a lock path, but they accumulate in a shared `/tmp` — so acquire sweeps them periodically:

| Variable | Default | Description |
|---|---|---|
| `AB_LOCK_TOMBSTONE_TTL_S` | `3600` | Tombstones older than this are removed |
| `AB_LOCK_SWEEP_INTERVAL_S` | `60` | At most one sweep per process per interval |

The sweep is best-effort and silent: it never aborts an acquire and never touches fresh tombstones.

---

## Lock Configuration

### `AB_LOCK_DIR`

Directory where lock directories are created (default: `/tmp/astrabash.locks`).

```bash
export AB_LOCK_DIR="/var/run/myapp/locks"
source astrabash.sh
```

### `AB_LOCK_POLL_INTERVAL`

Polling interval in **seconds** used while waiting for a held lock (default: `0.05`).

```bash
export AB_LOCK_POLL_INTERVAL=0.02   # poll more frequently
```

### `AB_LOCK_DEFAULT_TIMEOUT`

Default acquire timeout in seconds (default: `10`).

### `AB_LOCK_AUTO_CLEANUP`

`1` (default) installs an EXIT trap that releases all locks owned by the process on exit.

---

## Patterns

### Prevent Duplicate Script Runs

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

LOCK_NAME="$(basename "$0")"

# Non-blocking single attempt: exit quietly if another instance runs.
if ! ab::lock::acquire "${LOCK_NAME}" 0 2>/dev/null; then
  echo "Another instance is already running. Exiting."
  exit 0
fi
trap 'ab::lock::release "${LOCK_NAME}"' EXIT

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

### Timeout Handling

```bash
# Fail fast if the lock is not available within 5 seconds
if ! ab::lock::acquire "critical-resource" 5 2>/dev/null; then
  echo "Could not acquire lock in 5s — another process may be hung" >&2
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
| API level | Low-level (acquire/release) | Higher-level (with/try_acquire/wait) |
| Ownership proof | token + PID | token + PID |
| Stale detection | Yes (claim protocol) | Yes (claim protocol) |
| Scoped execution | `with` / `with_timeout` / `try` | `with` (timeout arg) |
| `wait` without acquiring | No | Yes |
| Module | runtime subsystem | `modules/mutex` (independent implementation, same protocol) |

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
  ├─ release        │
  │                 ├─ mkdir lock_dir
  │                 │  SUCCEED
  │                 ├─ do work
  │                 ├─ release
```

The lock directory layout:

```
${AB_LOCK_DIR}/<name>/
  .token   ← random ownership token (the release proof)
  pid      ← owner's real PID (BASHPID) — stale-recovery input
  host     ← owner's hostname
  ts       ← acquisition timestamp (ms)
```

---

## See Also

- [mutex module](mutex.md) — higher-level mutex API (independent implementation, same ownership protocol)
- [task module](task.md) — async tasks that often need locking
- [Lock Subsystem wiki](../../wiki/Lock-Subsystem) — in-depth internals
- [AstraBash lock patterns skill](../../.agents/skills/astrabash-lock-patterns) — advanced patterns
