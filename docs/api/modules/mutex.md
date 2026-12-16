# mutex — Named Mutexes

The `mutex` module provides named mutual exclusion primitives with timeout support, owner tracking, and RAII-style patterns. It is an **independent implementation** (mkdir + ownership files) that follows the same ownership protocol as the runtime `lock` subsystem: every lock dir carries a random **token** plus the owner's **real PID** (`BASHPID`), and only the process that minted the token may release it.

```bash
ab::import mutex
```

---

## Core API

### `ab::mutex::acquire NAME [TIMEOUT_S]`

Acquire a named mutex. Blocks until available or the timeout expires (default `30`s). Returns 0 on success, 1 on timeout.

| Parameter | Default | Description |
|---|---|---|
| `NAME` | required | Mutex identifier |
| `TIMEOUT_S` | `30` | Seconds to wait. `0` = single non-blocking attempt |

```bash
ab::mutex::acquire "database" || { echo "busy" >&2; exit 1; }
# → critical section
ab::mutex::release "database"
```

```bash
# TIMEOUT_S=0: single attempt, never blocks — returns 1 immediately
# when the mutex is held by a live process.
ab::mutex::acquire "database" 0 || echo "busy — skipping"
```

### `ab::mutex::release NAME`

Release a named mutex. **Two ownership proofs** are required; anything that fails either is refused with a `[m[mutex] WARN: release refused, ...` on stderr and rc=1. Nobody can delete someone else's mutex.

1. **Token match** — the random token this process minted at acquire time (closes the verify-then-delete race: a directory re-created by another process carries a different token and is never deleted by our release).
2. **PID match** — the recorded owner PID must equal this process's `BASHPID` (`${BASHPID:-${$}}`); a child subshell inherits the parent's token store, so the PID check is what stops a child from releasing a parent's lock.

Because ownership is recorded with `BASHPID` (not `$$`), acquire + release work correctly *inside* the same `$( … )` subshell:

```bash
# Works: acquire + release in the SAME subshell
result="$(ab::mutex::with "shared" 5 do_work)" || echo "with failed" >&2

# Rejected: a child subshell trying to release the PARENT's mutex
ab::mutex::acquire "parent-lock" 5
( ab::mutex::release "parent-lock" ) || echo "refused — not the owner"  # rc=1
ab::mutex::release "parent-lock"  # the real owner releases
```

### `ab::mutex::with NAME [TIMEOUT_S] FUNC [ARGS...]`

Acquire mutex (optional numeric second argument = timeout), execute FUNC, release automatically (even on error). FUNC's exit code is propagated.

```bash
# Safest pattern — always released
ab::mutex::with "config-file" update_config

# With an explicit 5s acquire timeout
ab::mutex::with "shared-counter" 5 bash -c 'echo $(( $(cat /tmp/n) + 1 )) > /tmp/n'
```

### `ab::mutex::try_acquire NAME`

Non-blocking acquire: one attempt, plus one stale-recovery attempt (claim protocol — a dir whose pid names a dead process is claimed by atomic rename and re-verified, never blindly deleted). Returns 0 on success, 1 if held.

```bash
if ab::mutex::try_acquire "optional-resource"; then
  do_optional_work
  ab::mutex::release "optional-resource"
else
  echo "Resource busy, skipping"
fi
```

---

## Checking State

### `ab::mutex::is_held NAME`

Exit 0 if currently held.

```bash
ab::mutex::is_held "migration" && echo "Migration already running" >&2
```

### `ab::mutex::owner NAME`

Print PID of the holding process, `0` if free.

```bash
OWNER="$(ab::mutex::owner "deployment")"
echo "Deployment owned by PID ${OWNER}"
```

### `ab::mutex::list`

List all active mutexes with liveness of the recorded owner.

```bash
ab::mutex::list
# database                        pid=1234     alive=yes
# config                          pid=1235     alive=no
```

---

## Timeout Patterns

### `ab::mutex::wait NAME [TIMEOUT_S]`

Wait until the mutex is released **without acquiring it**. `TIMEOUT_S=0` performs a single check (returns 1 immediately if still held).

```bash
# Wait for a deployment to finish (up to 5 minutes)
ab::mutex::wait "deployment" 300 && echo "Deployment completed"
```

---

## Release All

### `ab::mutex::release_all`

Release all mutexes held by the current process. Safe to call in EXIT traps.

```bash
trap 'ab::mutex::release_all' EXIT INT TERM
```

---

## Stale Lock Recovery

A lock dir whose pid file names a **dead** process is recovered under the same claim protocol as the runtime lock subsystem — a live holder is never touched:

```text
1. The pid file must name a DEAD process (a live holder is never touched).
2. The dir is claimed by an ATOMIC RENAME to a private .dead.* tombstone
   (two contenders cannot double-recover; one rename wins).
3. The claim is RE-VERIFIED inside the tomb before removal; a dir that
   turns out to hold a live holder's lock is restored untouched.
```

### Orphaned tombstone sweep

Tombstones left by processes that died mid-claim are swept at acquire time, throttled and best-effort:

| Variable | Default | Description |
|---|---|---|
| `AB_MUTEX_TOMBSTONE_TTL_S` | `3600` | Tombstones older than this are removed |
| `AB_MUTEX_SWEEP_INTERVAL_S` | `60` | At most one sweep per process per interval |

---

## Configuration

| Variable | Default | Description |
|---|---|---|
| `AB_MUTEX_DIR` | `${AB_CACHE_DIR:-/tmp/astrabash}/mutex` | Directory for mutex lock dirs |
| `AB_MUTEX_TOMBSTONE_TTL_S` | `3600` | Tombstone time-to-live for the sweep |
| `AB_MUTEX_SWEEP_INTERVAL_S` | `60` | Minimum seconds between sweeps per process |

---

## Mutex vs Lock

| Feature | `mutex` (module) | `lock` (runtime) |
|---|---|---|
| Ownership proof | token + PID | token + PID |
| `wait` without acquiring | Yes | No |
| `release_all` | Yes | `ab::lock::cleanup` |
| Stale recovery | claim protocol | claim protocol |
| Use in modules | Recommended | Yes |
| Available in `minimal` mode | No | Yes (runtime) |

---

## See Also

- [lock module](lock.md) — lower-level lock primitives
- [task module](task.md) — async jobs that often use mutexes
- [Tutorial 4: Concurrency](../../tutorials/04-locking.md) — full concurrency guide
