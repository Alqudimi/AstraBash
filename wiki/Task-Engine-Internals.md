# Task Engine Internals

> Deep technical documentation for AstraBash's async task engine — the `task` module backed
> by the `ab::task::*` API. Covers state machines, file layout, `disown` semantics, polling,
> and callback mechanics.

---

## Table of Contents

- [The Most Important Rule](#the-most-important-rule)
- [Architecture Overview](#architecture-overview)
- [State Machine](#state-machine)
- [File State Layout](#file-state-layout)
- [Execution Flow: run_async](#execution-flow-run_async)
- [Execution Flow: wait](#execution-flow-wait)
- [Why disown Matters](#why-disown-matters)
- [Polling vs Native wait](#polling-vs-native-wait)
- [Callbacks](#callbacks)
- [Parallel Execution](#parallel-execution)
- [Task Pool](#task-pool)
- [Performance Characteristics](#performance-characteristics)
- [Edge Cases and Pitfalls](#edge-cases-and-pitfalls)
- [Full API Reference](#full-api-reference)

---

## The Most Important Rule

```bash
# ❌ WRONG — $() subshell waits for the background job, blocking for its entire duration
TID="$(ab::task::run_async sleep 60)"   # hangs for 60 seconds

# ✅ CORRECT — direct call, no subshell, returns in ~2ms
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"              # output parameter, no subshell needed
```

**Why this matters:** `$()` creates a subshell. When a subshell exits, bash waits for all its
background jobs (even disowned ones in some environments). So `$(run_async sleep 60)` blocks for
60 seconds, completely defeating async execution.

This is the single most common bug in scripts that use the task engine.

---

## Architecture Overview

```
User calls: ab::task::run_async my_function arg1 arg2
                    │
                    ▼
          ┌──────────────────────┐
          │  generate task ID    │  _AB_TASK_LAST_ID = "task_N"
          │  (counter-based)     │  (no subshell)
          └──────────┬───────────┘
                     │
                     ▼
          ┌──────────────────────┐
          │  create state dir    │  /tmp/astrabash.tasks.$$
          │  write initial files │  task_N.status = "running"
          └──────────┬───────────┘
                     │
                     ▼
          ┌──────────────────────┐
          │  fork background job │  { my_function arg1 arg2
          │                      │    > task_N.out
          │                      │    2> task_N.err
          │                      │    echo $? > task_N.rc
          │                      │    echo done > task_N.status } &
          └──────────┬───────────┘
                     │
                     ▼
          ┌──────────────────────┐
          │  disown PID          │  detach from job table
          │  write PID file      │  task_N.pid = PID
          └──────────┬───────────┘
                     │
                     ▼
                  return 0   ← immediately (~2ms total)
```

---

## State Machine

Tasks transition through exactly these states, in exactly this order:

```
         ab::task::run_async
                 │
                 ▼
           ┌─────────┐
           │ running  │
           └────┬─────┘
                │
      ┌─────────┴──────────┐
      │                    │
      ▼ (exit 0)           ▼ (exit non-zero)
  ┌───────┐           ┌──────────┐
  │ done  │           │  failed  │
  └───────┘           └──────────┘
      │                    │
      └─────────┬──────────┘
                │ (on explicit cancel)
                ▼
         ┌───────────┐
         │ cancelled │
         └───────────┘
```

**State storage:** States are written to `task_N.status` on the filesystem. This file is read
by `ab::task::status`, `ab::task::is_running`, `ab::task::is_done`, etc.

**Why filesystem?** The status file is accessible from any process — parent, subshell, other
scripts. An in-memory associative array would not be accessible from a subshell.

---

## File State Layout

All task state lives in a per-process temporary directory:

```
/tmp/astrabash.tasks.${PARENT_PID}/
├── task_1.pid          ← PID of the background job
├── task_1.status       ← "running" | "done" | "failed" | "cancelled"
├── task_1.rc           ← exit code (written when status changes from "running")
├── task_1.out          ← captured stdout from the task function
├── task_1.err          ← captured stderr from the task function
├── task_1.label        ← human-readable label (function name + first arg)
├── task_1.on_done      ← callback function name (if set_on_done was called)
├── task_1.on_fail      ← callback function name (if set_on_fail was called)
├── task_2.pid
├── task_2.status
└── ...
```

**Cleanup:** The entire `/tmp/astrabash.tasks.${PID}/` directory is removed when the parent
process exits (via EXIT trap registered in `modules/task/task.sh`).

**Reading output:**

```bash
ab::task::output "${TID}"    # reads task_N.out
ab::task::stderr "${TID}"    # reads task_N.err
ab::task::exit_code "${TID}" # reads task_N.rc
ab::task::status "${TID}"    # reads task_N.status
ab::task::pid "${TID}"       # reads task_N.pid
```

---

## Execution Flow: `run_async`

```bash
ab::task::run_async() {
  # 1. Generate a new unique task ID
  _AB_TASK_COUNTER=$(( _AB_TASK_COUNTER + 1 ))   # safe arithmetic (never exits)
  local task_id="task_${_AB_TASK_COUNTER}"
  _AB_TASK_LAST_ID="${task_id}"                   # output parameter

  # 2. Create state directory
  local state_dir="${_AB_TASK_STATE_DIR}/${task_id}"
  mkdir -p "${state_dir}"   # not atomic, but single-writer per process

  # 3. Write initial state
  printf '%s' "running" > "${state_dir}/status"
  printf '%s' "$*"      > "${state_dir}/label"

  # 4. Start background job
  # Note: captured in braces so all output goes to the right files
  {
    "$@" \
      > "${state_dir}/out" \
      2> "${state_dir}/err"
    local rc=$?
    printf '%d' "${rc}" > "${state_dir}/rc"
    if [[ "${rc}" -eq 0 ]]; then
      printf '%s' "done" > "${state_dir}/status"
    else
      printf '%s' "failed" > "${state_dir}/status"
    fi

    # Invoke callback if registered
    local cb_file=""
    if [[ "${rc}" -eq 0 ]]; then
      cb_file="${state_dir}/on_done"
    else
      cb_file="${state_dir}/on_fail"
    fi
    if [[ -f "${cb_file}" ]]; then
      local callback
      callback="$(cat "${cb_file}")"
      "${callback}" "${task_id}" 2>/dev/null || true
    fi
  } &

  local pid=$!
  printf '%d' "${pid}" > "${state_dir}/pid"

  # 5. CRITICAL: disown the background job
  disown "${pid}" 2>/dev/null || true

  return 0
}
```

**Why `printf '%d'` not `echo`?** `echo` adds a newline; `printf '%d'` does not. The status
readers use exact string comparison, so newlines would cause false negatives.

---

## Execution Flow: `wait`

```bash
ab::task::wait() {
  local task_id="$1"
  local timeout="${2:-0}"   # 0 = no timeout
  local state_dir="${_AB_TASK_STATE_DIR}/${task_id}"
  local start_time
  start_time="$(ab::compat::hrtime_ms)"

  while true; do
    # Read current status
    local status=""
    if [[ -f "${state_dir}/status" ]]; then
      status="$(cat "${state_dir}/status")"
    fi

    # Done?
    if [[ "${status}" != "running" ]]; then
      # Read and return exit code
      local rc=0
      if [[ -f "${state_dir}/rc" ]]; then
        rc="$(cat "${state_dir}/rc")"
      fi
      return "${rc}"
    fi

    # Timeout?
    if [[ "${timeout}" -gt 0 ]]; then
      local elapsed=$(( ($(ab::compat::hrtime_ms) - start_time) / 1000 ))
      if [[ "${elapsed}" -ge "${timeout}" ]]; then
        # Kill the task
        local pid
        pid="$(cat "${state_dir}/pid" 2>/dev/null || echo 0)"
        if [[ "${pid}" -gt 0 ]] && kill -0 "${pid}" 2>/dev/null; then
          kill -TERM "${pid}" 2>/dev/null || true
          sleep 0.1
          kill -KILL "${pid}" 2>/dev/null || true
        fi
        printf '%s' "cancelled" > "${state_dir}/status"
        return 124   # timeout exit code (same as bash `timeout` command)
      fi
    fi

    # Poll interval: 100ms
    sleep 0.1
  done
}
```

**Polling interval:** 100ms is a balance between CPU overhead (too frequent) and responsiveness
(too infrequent). For tasks shorter than 100ms, the overhead of polling may exceed the task time —
in this case, consider running tasks synchronously or using a lower-level approach.

---

## Why `disown` Matters

The key to async execution in bash is `disown`.

### What happens without `disown`

```bash
# Without disown:
{ sleep 5; } &
pid=$!
# The job is in the shell's job table

# Now, inside a $() subshell:
result="$(
  echo "starting"
  { sleep 5; } &   # job added to subshell's job table
  echo "done"
)"
# The subshell exits, but bash WAITS for all jobs in the job table
# Result: $() blocks for 5 seconds
```

### What happens with `disown`

```bash
# With disown:
{ sleep 5; } &
pid=$!
disown "${pid}"    # removes from job table

# Now, inside a $() subshell:
result="$(
  echo "starting"
  { sleep 5; } &
  disown $!         # detach immediately
  echo "done"
)"
# The subshell exits without waiting for the background job
# Result: $() returns immediately
```

### Why `wait "${pid}"` Returns 127 After `disown`

After `disown`, the process is no longer a tracked child of the shell. `wait ${pid}` immediately
returns 127 (no child process). This is why `ab::task::wait` polls the status file instead of
using the shell's built-in `wait`.

```bash
disown "${pid}"
wait "${pid}"    # returns 127 immediately — not useful
```

---

## Polling vs Native `wait`

### Why Not Use `wait "${pid}"` After `disown`?

`wait` only works on current shell's child processes. After `disown`, the process is no longer
in the job table, and `wait` returns 127.

### Why Not Use a Fifo/Pipe?

FIFOs require both ends to be opened. If the reader opens the FIFO before the writer, it blocks.
If the writer opens first, the reader must be ready. This requires careful synchronization.
File polling is simpler and works across subshell boundaries without coordination.

### Why 100ms Polling Interval?

- Shorter (10ms): 100× more syscalls per second, higher CPU overhead
- Longer (500ms): 500ms latency on task completion notification
- 100ms: ~10 syscalls/second, <100ms notification latency

For high-frequency short tasks, consider `ab::task::run_pool` with synchronous execution instead.

---

## Callbacks

Register callbacks to be called when a task completes or fails:

```bash
# Set callbacks before the task runs (before run_async)
ab::task::set_on_done "TID" "my_done_handler"
ab::task::set_on_fail "TID" "my_fail_handler"
```

Or set them immediately after:

```bash
ab::task::run_async process_data file.csv
TID="${_AB_TASK_LAST_ID}"
ab::task::set_on_done "${TID}" on_data_done
ab::task::set_on_fail "${TID}" on_data_fail

on_data_done() {
  local tid="$1"
  ab::log::success "Processing complete: $(ab::task::output "${tid}")"
}

on_data_fail() {
  local tid="$1"
  ab::log::error "Processing failed: $(ab::task::stderr "${tid}")"
}
```

**Callback constraints:**
- Callbacks run in the background job's context (different process)
- They cannot modify the parent process's variables
- They should use `|| true` to prevent killing the task's cleanup

---

## Parallel Execution

### `run_parallel`

Run a function with multiple argument sets in parallel:

```bash
# Process 4 files concurrently
ab::task::run_parallel process_file \
  "file1.csv" \
  "file2.csv" \
  "file3.csv" \
  "file4.csv"

# Returns exit code 0 only if ALL tasks succeed
```

### `run_pool`

Process a large set of items with bounded concurrency:

```bash
declare -a files=( /data/*.csv )   # may be hundreds of files

ab::task::run_pool \
  --workers 8 \              # max 8 concurrent tasks
  --on-each process_file \   # function to call for each item
  -- "${files[@]}"           # items to process

# run_pool automatically:
# - Starts up to 8 tasks at a time
# - Starts new tasks as workers complete
# - Waits for all tasks before returning
# - Returns non-zero if any task failed
```

### Fan-Out / Fan-In

```bash
declare -a tids=()

# Fan-out: start all tasks
for server in "${servers[@]}"; do
  ab::task::run_async check_server "${server}"
  tids+=( "${_AB_TASK_LAST_ID}" )
done

# Fan-in: collect results in order
declare -a results=()
for tid in "${tids[@]}"; do
  if ab::task::wait "${tid}" 30; then
    results+=( "OK:$(ab::task::output "${tid}")" )
  else
    results+=( "FAIL:$(ab::task::stderr "${tid}")" )
  fi
done
```

---

## Performance Characteristics

| Operation | Time (bare metal) | Time (cloud/CI) |
|---|---|---|
| `run_async` (launch) | ~2ms | ~15ms |
| `wait` (already done) | ~0.5ms | ~2ms |
| `wait` polling 100ms | 100ms × N | 100ms × N |
| `output` read | ~0.5ms | ~2ms |
| `run_parallel` (N tasks) | ~2ms + max(task times) | ~15ms + max(task times) |
| `run_pool` overhead/task | ~2ms | ~15ms |

**Cost of each background job:** ~5 file writes + 1 fork + 1 disown.

**Memory:** Each task uses ~5 small files in `/tmp`. For 100 tasks: ~500 files, negligible disk.

**Cleanup:** Automatic on process exit via EXIT trap. No manual cleanup needed.

---

## Edge Cases and Pitfalls

### ❌ Capturing `run_async` in `$()`

```bash
TID="$(ab::task::run_async sleep 10)"   # WRONG: blocks 10 seconds
ab::task::run_async sleep 10; TID="${_AB_TASK_LAST_ID}"  # CORRECT
```

### ❌ Not Capturing `_AB_TASK_LAST_ID` Immediately

```bash
ab::task::run_async job1
ab::task::run_async job2
T1="${_AB_TASK_LAST_ID}"   # WRONG: gets job2's ID
```

```bash
ab::task::run_async job1; T1="${_AB_TASK_LAST_ID}"   # CORRECT
ab::task::run_async job2; T2="${_AB_TASK_LAST_ID}"   # CORRECT
```

### ❌ Tasks Writing to Shared Variables

```bash
# WRONG: background jobs cannot modify parent's variables
ab::task::run_async bash -c 'SHARED_VAR="from task"'
echo "${SHARED_VAR}"   # always empty
```

Use `ab::task::output` and collect results after `wait`.

### ❌ Long-Running Tests Without Timeout

```bash
# WRONG: may hang forever if task never completes
ab::task::wait "${TID}"

# CORRECT: always use a timeout in tests
ab::task::wait "${TID}" 10   # 10 second timeout
```

---

## Full API Reference

```bash
# ── Task Creation ─────────────────────────────────────────────────────────────
ab::task::run_async COMMAND [ARGS...]
# Run COMMAND in background. Sets _AB_TASK_LAST_ID.
# Returns: 0 always (non-blocking)

ab::task::run_parallel FUNCTION ARG1 [ARG2...]
# Run FUNCTION with each ARG as a separate async task.
# Waits for all. Returns: 0 if all pass, 1 if any fail.

ab::task::run_pool --workers N --on-each FUNCTION -- ITEMS...
# Process ITEMS with FUNCTION, max N concurrent.
# Returns: 0 if all pass, 1 if any fail.

# ── Task Control ──────────────────────────────────────────────────────────────
ab::task::wait       TASK_ID [TIMEOUT_SECS]
# Block until TASK_ID completes or timeout.
# Returns: task's exit code (or 124 on timeout)

ab::task::cancel     TASK_ID
# Send SIGTERM to task. Sets status=cancelled.

ab::task::kill       TASK_ID
# Send SIGKILL to task. Sets status=cancelled.

# ── Status Inspection ─────────────────────────────────────────────────────────
ab::task::status     TASK_ID   # print: running|done|failed|cancelled
ab::task::is_running TASK_ID   # exit 0 if running
ab::task::is_done    TASK_ID   # exit 0 if done (success)
ab::task::is_failed  TASK_ID   # exit 0 if failed
ab::task::exit_code  TASK_ID   # print exit code (after wait)
ab::task::pid        TASK_ID   # print PID

# ── Output Access ─────────────────────────────────────────────────────────────
ab::task::output     TASK_ID   # print stdout (after wait)
ab::task::stderr     TASK_ID   # print stderr
ab::task::label      TASK_ID   # print human-readable label

# ── Callbacks ─────────────────────────────────────────────────────────────────
ab::task::set_on_done TASK_ID FUNCTION   # call FUNCTION when done
ab::task::set_on_fail TASK_ID FUNCTION   # call FUNCTION when failed

# ── Utility ───────────────────────────────────────────────────────────────────
ab::task::list       # print all task IDs for this process
ab::task::list_running  # print running task IDs
ab::task::wait_all   [TIMEOUT_SECS]   # wait for all pending tasks
ab::task::cleanup    TASK_ID          # remove task state files early
ab::task::cleanup_all                 # remove all task state files
```
