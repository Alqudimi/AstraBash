# Debugging Guide

> Systematic tools and techniques for diagnosing, reproducing, and fixing issues in
> AstraBash scripts, modules, and plugins.

---

## Table of Contents

- [Quick Diagnostics](#quick-diagnostics)
- [Enabling Debug Logging](#enabling-debug-logging)
- [Module Loading Issues](#module-loading-issues)
- [Task Engine Debugging](#task-engine-debugging)
- [Lock and Concurrency Debugging](#lock-and-concurrency-debugging)
- [Boot Performance Debugging](#boot-performance-debugging)
- [Compat Layer Debugging](#compat-layer-debugging)
- [Plugin Debugging](#plugin-debugging)
- [Shell Trace Mode](#shell-trace-mode)
- [ShellCheck Integration](#shellcheck-integration)
- [Error Message Reference](#error-message-reference)
- [Getting Help](#getting-help)

---

## Quick Diagnostics

Always start here before digging into specific issues:

```bash
# ── Level 1: Basic runtime state ──────────────────────────────────────────────
source astrabash.sh
ab::info
# Output:
# AstraBash v2.3.0
# Shell:      bash 5.2.15(1)-release
# Boot mode:  fast
# Boot time:  48ms
# Loaded:     3 module(s)
# Active:     0 plugin(s)

# ── Level 2: Health check (recommended first step for any issue) ───────────────
bash bin/ab health --verbose
# Runs 162 checks covering all subsystems. Reports any failures.

# ── Level 3: Full doctor (all environment checks) ─────────────────────────────
bash bin/ab doctor
# 160+ checks: Bash version, ShellCheck, generated files, module syntax, etc.

# ── Level 4: Minimal boot test (bypass most state) ────────────────────────────
AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 bash -c '
  source astrabash.sh
  printf "version: %s\nshell: %s\n" "${AB_VERSION}" "${AB_SHELL}"
'
```

---

## Enabling Debug Logging

### Log Level

```bash
# Show all DEBUG messages during boot
AB_LOG_LEVEL=DEBUG source astrabash.sh

# In scripts: set before sourcing
export AB_LOG_LEVEL=DEBUG
source astrabash.sh
ab::import task

# Or on a per-script basis:
AB_LOG_LEVEL=DEBUG bash my-script.sh 2>&1 | head -200
```

### Available Log Levels

| Level | What is shown |
|---|---|
| `ERROR` | Only errors |
| `WARN` | Errors + warnings |
| `INFO` | Errors + warnings + info (default) |
| `DEBUG` | Everything including internal debug lines |
| `TRACE` | Every function call (use with `AB_TRACE=1`) |

### Function Call Tracing

```bash
# Trace every function call (very verbose)
AB_TRACE=1 source astrabash.sh

# Trace boot only
AB_TRACE=1 bash -c 'source astrabash.sh' 2>&1 | head -500

# Trace a specific module load
AB_TRACE=1 bash -c '
  source astrabash.sh
  ab::import task
' 2>&1 | grep 'task'
```

### Bash's Built-in Trace

```bash
# Trace all bash execution (very verbose)
bash -x my-script.sh 2>&1 | head -200

# Trace just one section
set -x
ab::import task
ab::task::run_async sleep 1
TID="${_AB_TASK_LAST_ID}"
set +x

# Trace with timestamps (Bash 5+ only)
PS4='+ ${BASH_SOURCE}:${LINENO}: '
bash -x my-script.sh 2>&1
```

---

## Module Loading Issues

### ❌ `ab::import mymodule: module not found`

```bash
# Step 1: Check if module directory and manifest exist
ls modules/mymodule/
source modules/mymodule/manifest.sh
echo "AB_MODULE_ID=${AB_MODULE_ID}"   # must print "mymodule"

# Step 2: Check current registry
bash -c '
  source astrabash.sh
  ab::registry::list_modules | tr " " "\n" | sort | grep mymodule
'

# Step 3: Scan-mode import (reads directly from filesystem)
AB_BOOT_MODE=scan bash -c '
  source astrabash.sh
  ab::import mymodule && echo "OK" || echo "FAILED"
'

# Step 4: Regenerate if scan works but fast doesn't
bash bin/ab generate

# Step 5: Validate manifest
bash bin/ab validate mymodule
```

### ❌ Circular dependency

```bash
# Diagnose: see the full dependency tree
bash bin/ab deps task
bash bin/ab deps log

# Example output showing a cycle:
# [ERROR] Circular dependency: config → ini → config

# Fix: extract shared logic into a third module that neither imports
```

### ❌ `requires: command not found`

```bash
# Check which commands are available
command -v curl  && echo "curl OK" || echo "curl MISSING"
command -v jq    && echo "jq OK"   || echo "jq MISSING"

# See what capabilities AstraBash detected
bash -c '
  source astrabash.sh
  ab::capability::list_all
'
```

### ❌ Function `ab::mymodule::func` not found after import

```bash
# Check 1: Is it in AB_MODULE_EXPORTS?
source modules/mymodule/manifest.sh
printf '%s\n' "${AB_MODULE_EXPORTS[@]}"
# → must include "ab::mymodule::func"

# Check 2: Does the function exist in the module file?
grep 'ab::mymodule::func' modules/mymodule/mymodule.sh

# Check 3: Is the stub installed?
bash -c '
  source astrabash.sh
  ab::import mymodule
  declare -f ab::mymodule::func   # prints "unset -f..." if still a stub
  type ab::mymodule::func          # prints "function" or "not found"
'
```

---

## Task Engine Debugging

### ❌ `run_async` blocks instead of returning immediately

**Diagnosis:**

```bash
# Time these two — one should be ~0s, one ~N seconds
time bash -c '
  source astrabash.sh
  ab::import task

  # WRONG: blocks for 5 seconds
  TID="$(ab::task::run_async sleep 5)"
'

time bash -c '
  source astrabash.sh
  ab::import task

  # CORRECT: returns in ~0.002s
  ab::task::run_async sleep 5
  TID="${_AB_TASK_LAST_ID}"
'
```

**Fix:** Never use `$()` with `run_async`. Always use `_AB_TASK_LAST_ID`.

### ❌ Task output is empty

```bash
ab::import task
ab::task::run_async bash -c 'echo "hello"'
TID="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID}" 5

# Debug checklist:
echo "Status:    $(ab::task::status "${TID}")"
echo "Exit code: $(ab::task::exit_code "${TID}")"
echo "Output:    $(ab::task::output "${TID}")"
echo "Stderr:    $(ab::task::stderr "${TID}")"
echo "PID:       $(ab::task::pid "${TID}")"
```

**Common causes:**
- Function writes to stderr, not stdout
- Task exited non-zero (check `ab::task::stderr`)
- Task state files cleaned up too early

### ❌ Task state files

```bash
# Inspect task state files directly
ls -la "/tmp/astrabash.tasks.$$/task_${TID}."*
cat "/tmp/astrabash.tasks.$$/task_${TID}.status"
cat "/tmp/astrabash.tasks.$$/task_${TID}.out"
cat "/tmp/astrabash.tasks.$$/task_${TID}.err"
cat "/tmp/astrabash.tasks.$$/task_${TID}.rc"
```

---

## Lock and Concurrency Debugging

### ❌ Stuck lock

```bash
# List all active locks
ab::lock::list
# Output: lock_name  PID  timestamp

# Check if the holder process is alive
holder_pid="$(cat "${AB_LOCK_DIR}/my_resource.lock/pid")"
kill -0 "${holder_pid}" 2>/dev/null && echo "ALIVE" || echo "DEAD (stale lock)"

# Auto-recovery: if holder is dead, next acquire will clean it up
# Or let the next acquire recover it (holder dead + >= 2 s grace):
# ab::lock::acquire "my_resource" 5   # recovers the stale dir, then holds
# (no ab::lock::force_release exists — a live holder's lock is untouchable)

# Manual removal:
rm -rf "${AB_LOCK_DIR}/my_resource.lock/"
```

### ❌ Cross-process lock not working

```bash
# Verify AB_LOCK_DIR is exported
declare -p AB_LOCK_DIR | grep -q 'export' && echo "exported" || echo "NOT EXPORTED"

# Test: can two processes see the same lock?
export AB_LOCK_DIR="/tmp/test_locks"
mkdir -p "${AB_LOCK_DIR}"

# Terminal 1:
source astrabash.sh && ab::lock::acquire "test" 60 && echo "T1 holds lock"

# Terminal 2 (same AB_LOCK_DIR):
source astrabash.sh && ab::lock::is_locked "test" && echo "T2 sees lock: YES"
```

### ❌ Race condition investigation

```bash
# Watch locks in real-time
watch -n 0.2 "ls -la ${AB_LOCK_DIR}/"

# Add debug logging around critical sections
ab::log::debug "Process $$ acquiring lock..."
ab::lock::acquire "critical" 10
ab::log::debug "Process $$ acquired lock at $(date +%s%N)"
# ... work ...
ab::log::debug "Process $$ releasing lock"
ab::lock::release "critical"
```

---

## Boot Performance Debugging

### Measure boot time by mode

```bash
# Test all boot modes
for mode in ultra minimal fast scan preload; do
  printf '%-10s ' "${mode}"
  time AB_BOOT_MODE="${mode}" AB_PLUGINS_ENABLED=0 bash -c '
    source astrabash.sh
  ' 2>&1 | grep real
done
```

### Built-in profiler

```bash
# Enable profiler
AB_PROFILER_ENABLED=1 source astrabash.sh
# Prints timing for each boot step on stderr

# Add checkpoints in your script
ab::profiler::checkpoint "boot_done"
ab::import str log task
ab::profiler::checkpoint "imports_done"
# ... your code ...
ab::profiler::checkpoint "main_done"

# Print summary
ab::profiler::summary

# Show top 10 slowest
ab::profiler::top_n 10
```

### Subshell counting

```bash
# Count subshells spawned during boot (Linux only)
strace -e trace=fork,clone -f -o /tmp/trace.txt bash -c '
  AB_BOOT_MODE=fast source astrabash.sh
' 2>&1
grep -c 'fork\|clone' /tmp/trace.txt
```

---

## Compat Layer Debugging

### ❌ `${#assoc[@]}: unbound variable` on Bash 4.x

```bash
# WRONG: Bash 4.x fires nounset on empty associative arrays
set -u
declare -A my_map
echo "${#my_map[@]}"   # → bash: my_map: unbound variable

# CORRECT: use compat layer
ab::compat::assoc_count my_map          # prints 0 safely
ab::compat::assoc_count my_map count    # stores in $count, no subshell
```

### ❌ `${var^^}` fails on Zsh

```bash
# Detect which shell you're running
echo "${AB_SHELL}"   # → bash or zsh

# Test the compat upper
bash -c 'source astrabash.sh; ab::compat::upper "hello"'
zsh -c 'source astrabash.sh; ab::compat::upper "hello"'

# Both should print: HELLO
```

### ❌ Associative array not working on Zsh

```bash
# WRONG: Bash syntax
declare -A map
map["key"]="value"
echo "${map["key"]}"

# CORRECT: compat layer
ab::compat::declare_assoc map
ab::compat::assoc_set map "key" "value"
ab::compat::assoc_get map "key"   # prints "value" on both bash and zsh
```

---

## Plugin Debugging

### Check plugin activation

```bash
AB_PLUGINS_ENABLED=1 AB_LOG_LEVEL=DEBUG bash -c '
  source astrabash.sh
' 2>&1 | grep '\[plugin\]\|myplugin'
```

### Manual plugin lifecycle

```bash
AB_PLUGINS_ENABLED=0 source astrabash.sh   # boot without plugins
source plugins/myplugin/plugin.sh           # source manually

# Manually activate
ab::plugin::myplugin::on_activate
ab::plugin::myplugin::is_active && echo "active" || echo "not active"

# Test handler
ab::events::emit "BOOT_COMPLETE"

# Manually deactivate
ab::plugin::myplugin::on_deactivate
```

### Check event handler registration

```bash
# List all handlers for an event
ab::events::list "ERROR_THROWN"    # shows all handlers
ab::events::list "BOOT_COMPLETE"
ab::events::list "MODULE_LOADED"
```

---

## Shell Trace Mode

### Targeted tracing

```bash
# Trace just the problematic section
set -x                # enable trace
problem_function arg1 arg2
set +x                # disable trace

# Trace with file:line prefix
PS4='+ ${BASH_SOURCE##*/}:${LINENO}: ${FUNCNAME[0]:+${FUNCNAME[0]}(): }'
set -x
source astrabash.sh
ab::import task
set +x
```

### BASH_XTRACEFD — trace to a separate file

```bash
exec 19>/tmp/trace.log
BASH_XTRACEFD=19
PS4='+ ${BASH_SOURCE}:${LINENO}: '
set -x
source astrabash.sh
set +x
exec 19>&-

# Now trace.log has all bash execution, without cluttering stderr
grep 'task' /tmp/trace.log
```

---

## ShellCheck Integration

```bash
# Check a script
shellcheck my-script.sh

# Check a module
shellcheck modules/str/str.sh

# Check with AstraBash source directive
shellcheck --source-path="${AB_ROOT_DIR}" \
           --external-sources \
           my-script.sh

# Check everything (AstraBash's own check)
make lint

# Fix common issues automatically (requires shellcheck + sed)
shellcheck -f diff my-script.sh | patch my-script.sh
```

### Common ShellCheck Warnings in AstraBash Context

| Code | Warning | AstraBash pattern |
|---|---|---|
| SC2154 | `var referenced but not assigned` | Intentional: output params like `_AB_TASK_LAST_ID` |
| SC2034 | `var appears unused` | Intentional: exported vars, state vars |
| SC2296 | `(not a valid... in zsh)` | When testing Bash syntax in Zsh context |
| SC2064 | `use single quotes in trap` | When trap contains variable that must expand at definition |

```bash
# Suppress where needed (inline, not file-level)
# shellcheck disable=SC2154
printf '%s' "${_AB_TASK_LAST_ID}"

# shellcheck disable=SC2064
trap "cleanup '${LOCK_NAME}'" EXIT
```

---

## Error Message Reference

| Message | Cause | Fix |
|---|---|---|
| `module not found: X` | Module X not in registry | `bash bin/ab generate` |
| `Circular dependency: A → B → A` | Module A and B depend on each other | Extract shared code to module C |
| `Lock acquire timeout` | Lock held for too long | Increase timeout or fix stale lock |
| `_AB_TASK_LAST_ID` empty | `run_async` called in `$()` | Use direct call: `ab::task::run_async ...` |
| `command not found: ab::*` | Module not imported | `ab::import <module>` |
| `unbound variable: _AB_*` | Missing `:-` in load guard | Use `${var:-}` pattern |
| `permission denied: lock dir` | AB_LOCK_DIR not writable | `chmod 755 "${AB_LOCK_DIR}"` or change path |
| `manifests.cache not found` | ultra mode without generated files | `bash bin/ab generate` |
| `autoload.map not found` | fast/preload without generated files | `bash bin/ab generate` |
| `EEXIST: directory exists` | Lock directory conflict | Check `AB_LOCK_DIR` path uniqueness |

---

## Getting Help

1. **Check FAQ:** [`wiki/FAQ.md`](FAQ)
2. **Enable debug:** `AB_LOG_LEVEL=DEBUG bash my-script.sh 2>&1`
3. **Run health check:** `bash bin/ab health --verbose`
4. **Reproduce minimally:** `AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 bash -c '...'`
5. **Search Issues:** [github.com/Alqudimi/AstraBash/issues](https://github.com/Alqudimi/AstraBash/issues)
6. **Ask in Discussions:** [github.com/Alqudimi/AstraBash/discussions](https://github.com/Alqudimi/AstraBash/discussions)

When reporting a bug, always include:

```bash
# Paste this output with your report:
bash bin/ab doctor 2>&1 | head -30
bash -c '
  source astrabash.sh
  printf "AB_VERSION=%s\nAB_SHELL=%s\nAB_BOOT_MODE=%s\n" \
    "${AB_VERSION}" "${AB_SHELL} ${AB_SHELL_VERSION}" "${AB_BOOT_MODE}"
'
bash --version | head -1
uname -a
```
