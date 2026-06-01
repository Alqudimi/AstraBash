# Debugging Guide

Tools and techniques for debugging AstraBash scripts and the runtime itself.

---

## First Steps: The Diagnostic Toolkit

```bash
# 1. Runtime health check
ab doctor --verbose

# 2. Version and environment info
ab version
ab info

# 3. Module registry check
ab::registry::list_modules
ab::registry::stats

# 4. Boot trace
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep '\[profiler\]'

# 5. Verbose boot
AB_LOG_LEVEL=debug AB_BOOT_MODE=fast bash my-script.sh 2>&1 | head -50
```

---

## Debugging Boot Issues

### Module Not Found

```bash
# Check if module is registered
ab::registry::list_modules | grep mymodule

# If not found, rebuild the autoload map
bash bin/ab generate

# Verify manually
bash -c '
  AB_BOOT_MODE=scan source astrabash.sh
  ab::import mymodule && echo "OK" || echo "FAILED"
'
```

### Boot Hangs

```bash
# Time each boot mode
time AB_BOOT_MODE=minimal bash -c 'source astrabash.sh; echo done'
time AB_BOOT_MODE=fast    bash -c 'source astrabash.sh; echo done'
time AB_BOOT_MODE=scan    bash -c 'source astrabash.sh; echo done'

# Profile which subsystem is slow
AB_PROFILER_ENABLED=1 bash -c 'source astrabash.sh' 2>&1
```

### Plugin Interference at Boot

```bash
# Try disabling plugins — if boot succeeds, a plugin is the issue
AB_PLUGINS_ENABLED=0 bash my-script.sh

# Disable plugins one by one to find the culprit
AB_PLUGINS_ENABLED=1 AB_PLUGIN_MYPLUGIN_ENABLED=0 bash my-script.sh
```

---

## Debugging Async Tasks

### Tasks Appear to Block

**Symptom:** `run_async` doesn't return immediately.

**Root cause:** You're using `$()`:
```bash
TID="$(ab::task::run_async sleep 60)"   # blocks 60 seconds!
```

**Fix:**
```bash
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"
```

### `is_running` Returns False Immediately

```bash
# WRONG — very short sleep, task may finish before the check
ab::task::run_async sleep 0.05
TID="${_AB_TASK_LAST_ID}"
ab::task::is_running "${TID}"   # might already be done

# CORRECT — use a longer task for testing
ab::task::run_async sleep 2
TID="${_AB_TASK_LAST_ID}"
ab::task::is_running "${TID}"   # reliably true
```

### Inspect Task State Files

```bash
# Find the task state directory
ls /tmp/astrabash.tasks.*/

# Inspect a specific task's state
TASK_DIR="/tmp/astrabash.tasks.${$}"
ls "${TASK_DIR}/"
cat "${TASK_DIR}/task_1.status"
cat "${TASK_DIR}/task_1.rc"
cat "${TASK_DIR}/task_1.out"
cat "${TASK_DIR}/task_1.err"
```

### Task Output Is Empty

The task captures only stdout. Check stderr separately:
```bash
# In the task command, redirect stderr to stdout if you want both
ab::task::run_async bash -c 'command 2>&1'
```

---

## Debugging Locks

### Lock Is Stuck

```bash
# List all active locks
ab::lock::list

# Find the holder PID
ab::lock::owner "my-lock"

# Check if the holder is still alive
kill -0 "$(ab::lock::owner "my-lock")" && echo "alive" || echo "stale"

# Force-release a stale lock (use carefully)
rm -rf "${AB_LOCK_DIR}/my-lock.lock"

# Or use the cleanup function (only releases locks for current process)
ab::lock::cleanup
```

### Lock Contention Not Detected

```bash
# Verify AB_LOCK_DIR is the same in both processes
echo "Lock dir: ${AB_LOCK_DIR}"
export AB_LOCK_DIR   # must be exported for subshells

# Verify the lock actually exists
ls "${AB_LOCK_DIR}/"
```

---

## Debugging the Event System

### Handler Never Called

```bash
# Check that the handler is registered
ab::events::on "MY_EVENT" my_handler

# Fire the event and verify
ab::events::emit "MY_EVENT" "test_payload"

# Check with debug logging
AB_LOG_LEVEL=debug ab::events::emit "MY_EVENT" "test_payload"
```

### Handler Called Multiple Times

The same handler can be registered multiple times if called in a loop:
```bash
# WRONG — registers a new handler every time
for i in {1..3}; do
  ab::events::on "MY_EVENT" my_handler
done
# my_handler will be called 3 times per emit

# CORRECT — register once at script top level
ab::events::on "MY_EVENT" my_handler
```

---

## Shell Debugging Mode

Standard Bash debug mode works with AstraBash:

```bash
# Trace execution
set -x
ab::import str
ab::str::trim "  hello  "
set +x

# Or for a whole script
bash -x my-script.sh 2>&1 | head -100

# With function call tracing
PS4='+(${BASH_SOURCE[0]}:${LINENO}): ${FUNCNAME[0]:+${FUNCNAME[0]}(): }'
set -x
```

---

## Shellcheck Integration

```bash
# Run shellcheck on your script
shellcheck my-script.sh

# Run on all AstraBash project files
make shellcheck

# Common suppressions (justified):
# SC1090: Can't follow non-constant source — expected for ab::import
# SC2034: Variable unused — expected for exported vars and manifests
# SC2155: Declare and assign separately — OK if you know the caveats
```

---

## Using the Profiler

```bash
# Enable profiling
AB_PROFILER_ENABLED=1 bash my-script.sh

# Add custom checkpoints
source astrabash.sh
ab::profiler::checkpoint "before-expensive-op"
# ... expensive operation ...
ab::profiler::checkpoint "after-expensive-op"

# Show top 5 slowest
ab::profiler::top_n 5

# Full summary
ab::profiler::summary
```

Sample output:
```
[profiler] Boot Profile
  kernel:         4ms
  compat:         2ms
  task (import): 45ms   ← slow — task loads worker infrastructure
  
[profiler] Top 3:
  1. task:        45ms
  2. autoload:    18ms
  3. log:         12ms
```

---

## Common Error Messages

| Error | Cause | Fix |
|---|---|---|
| `ab::import: module 'X' not found` | Module not in registry | `bash bin/ab generate` |
| `unbound variable: _AB_MOD_X_LOADED` | Missing `:-` in load guard | Add `:-` to guard |
| `_AB_TASK_LAST_ID: unbound variable` | `run_async` not called before accessing | Check `AB_PLUGINS_ENABLED` / call `run_async` first |
| `EEXIST: lock directory already exists` | Normal (another process holds lock) | This is not an error — it's the lock working |
| `kill: (PID) - No such process` | Stale lock — holder died | Automatic recovery handles this |
| `make: *** [test] Error 1` | Test suite failure | Read the failure output; run failing test directly |
| `printf: invalid option -- X` | Value starts with `-`, used as format | Add format string: `printf '%s\n' "${val}"` |

---

## Getting Detailed Help

```bash
# Runtime diagnostics
ab doctor --verbose

# Module inspection
ab inspect task

# Dependency graph
ab graph task   # show what task depends on

# Validate all manifests
ab validate
```
