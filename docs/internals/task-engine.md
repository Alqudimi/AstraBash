# Async Task Engine Internals

Deep technical documentation for `modules/task/task.sh` — the most complex subsystem in AstraBash.

---

## Architecture Overview

The task engine has three layers:

```
User API            Internal State          OS Layer
──────────          ──────────────          ────────
run_async()     →   assoc arrays  ←→     background jobs
wait()          →   /tmp files            SIGTERM/SIGKILL
is_running()    →   PID tracking          disown()
cancel()        →   callbacks             wait(1) fallback
```

The engine deliberately uses **two state storage mechanisms**:
1. **In-process associative arrays** — fast path for same-process access
2. **/tmp file-based state** — cross-subshell visibility and crash recovery

---

## The `$()` Anti-Pattern Explained

This is the most important thing to understand about the task engine:

```bash
# What happens when you use $():
TID="$(ab::task::run_async sleep 60)"
```

1. Bash creates a subshell for the `$()`
2. Inside the subshell, `run_async` calls `sleep 60 &`
3. The subshell now has `sleep 60` as a background child
4. Bash **waits for all background children** before the subshell can exit
5. 60 seconds later, the subshell exits and `$()` returns
6. `TID` gets the output (which is the task ID printed to stdout)

The task ran — but you blocked 60 seconds waiting for it. The whole point of async execution was lost.

```bash
# The correct pattern:
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"
```

1. `run_async` starts `sleep 60 &` in the current process
2. `run_async` calls `disown "${pid}"` — disconnects the job from this shell
3. `run_async` stores the task ID in `_AB_TASK_LAST_ID`
4. `run_async` returns immediately
5. The caller reads `_AB_TASK_LAST_ID`

The `disown` call is the key — it removes the job from the current shell's job table, so the shell doesn't wait for it.

---

## `run_async` Implementation Walkthrough

```bash
ab::task::run_async() {
  # 1. Parse options (--label, --done, --fail)
  local label="" on_done="" on_fail=""
  while [[ "$1" == --* ]]; do
    case "$1" in
      --label) label="$2"; shift 2 ;;
      --done)  on_done="$2"; shift 2 ;;
      --fail)  on_fail="$2"; shift 2 ;;
    esac
  done
  
  # 2. Generate a new task ID
  _AB_TASK_COUNTER=$(( _AB_TASK_COUNTER + 1 ))
  local task_id="task_${_AB_TASK_COUNTER}"
  
  # 3. Set up state directory
  local state_dir="${_AB_TASK_TMPDIR}"   # /tmp/astrabash.tasks.$$
  
  # 4. Write initial state files
  printf 'running' > "${state_dir}/${task_id}.status"
  printf '%s'   "${label:-${*}}"  > "${state_dir}/${task_id}.label"
  printf '%s'   "${on_done}"      > "${state_dir}/${task_id}.on_done"
  printf '%s'   "${on_fail}"      > "${state_dir}/${task_id}.on_fail"
  
  # 5. Launch background job
  {
    # Run the command, capture stdout
    if "$@" > "${state_dir}/${task_id}.out" 2>"${state_dir}/${task_id}.err"; then
      printf '0'    > "${state_dir}/${task_id}.rc"
      printf 'done' > "${state_dir}/${task_id}.status"
    else
      printf '%d'       "$?" > "${state_dir}/${task_id}.rc"
      printf 'failed'       > "${state_dir}/${task_id}.status"
    fi
  } &
  
  local pid=$!
  
  # 6. Track in-process (fast path)
  _AB_TASK_PIDS["${task_id}"]="${pid}"
  _AB_TASK_STATUS["${task_id}"]="running"
  
  # 7. Write PID to file (cross-subshell visibility)
  printf '%d' "${pid}" > "${state_dir}/${task_id}.pid"
  
  # 8. CRITICAL — disown disconnects job from shell's wait-list
  disown "${pid}" 2>/dev/null || true
  
  # 9. Publish task ID
  _AB_TASK_LAST_ID="${task_id}"
  printf '%s\n' "${task_id}"  # printed to stdout (ignored when called directly)
}
```

---

## File-Based State

Each task gets these files in `/tmp/astrabash.tasks.$$`:

| File | Content | Written by |
|---|---|---|
| `task_N.pid` | Process PID | `run_async` before background |
| `task_N.status` | `running`\|`done`\|`failed`\|`cancelled` | Task on completion; `cancel` |
| `task_N.rc` | Integer exit code | Task on completion |
| `task_N.out` | Captured stdout | Task during execution |
| `task_N.err` | Captured stderr | Task during execution |
| `task_N.label` | Human label | `run_async` |
| `task_N.on_done` | Callback function name | `run_async` |
| `task_N.on_fail` | Callback function name | `run_async` |

The `$$` in the directory path scopes state to the current process. This prevents interference between multiple AstraBash scripts running simultaneously.

---

## `wait` Implementation

After `disown`, the standard `wait "${pid}"` returns immediately with exit code 127 ("not a child process"). The `ab::task::wait` implementation handles this:

```bash
ab::task::wait() {
  local task_id="$1"
  local state_dir="${_AB_TASK_TMPDIR}"
  local pid_file="${state_dir}/${task_id}.pid"
  local status_file="${state_dir}/${task_id}.status"
  local rc_file="${state_dir}/${task_id}.rc"
  
  # Fast path: already done (in-process associative array)
  [[ "${_AB_TASK_STATUS[${task_id}]:-}" == "done" ]] && return 0
  [[ "${_AB_TASK_STATUS[${task_id}]:-}" == "failed" ]] && return 1
  
  # Try direct wait (only works if task wasn't disowned)
  local pid="${_AB_TASK_PIDS[${task_id}]:-}"
  if [[ -n "${pid}" ]]; then
    wait "${pid}" 2>/dev/null || true   # 127 = not a child; OK
  fi
  
  # Poll status file until done (handles disowned + cross-subshell cases)
  local max_polls=600   # 60 seconds
  local polls=0
  while [[ "${polls}" -lt "${max_polls}" ]]; do
    local status
    status="$(cat "${status_file}" 2>/dev/null || echo "running")"
    
    if [[ "${status}" != "running" ]]; then
      # Read exit code
      local rc=0
      rc="$(cat "${rc_file}" 2>/dev/null || echo "0")"
      
      # Fire callbacks
      local cb_file="${state_dir}/${task_id}.on_${status}"
      local cb
      cb="$(cat "${cb_file}" 2>/dev/null || echo "")"
      [[ -n "${cb}" ]] && "${cb}" "${task_id}" 2>/dev/null || true
      
      return "${rc}"
    fi
    
    sleep 0.1
    polls=$(( polls + 1 ))
  done
  
  # Timed out waiting
  return 1
}
```

---

## Concurrency and Thread Safety

AstraBash uses **associative arrays** for the fast path and **file atomicity** for cross-process safety.

### Write Operations
- Status file writes use `printf` (not `echo`) — avoids trailing newline ambiguity
- Status transitions are monotonic: `running` → `done` or `failed` — never goes backward
- PID file is written before `disown` — ensures it exists by the time `wait` checks

### Read Operations
- In-process reads check the associative array first (O(1))
- If not found, fall back to file reads (may be cross-subshell)
- File reads are idempotent — reading the same status file multiple times is safe

### Cleanup
```bash
ab::task::cleanup   # remove state files for completed tasks
ab::task::cancel_all # SIGTERM all running task PIDs
```

The state directory (`/tmp/astrabash.tasks.$$`) is cleaned up when the current process exits via a `trap EXIT` registered at module load time.

---

## The `disown` Pattern

```bash
{ cmd; write_status; } &
local pid=$!
disown "${pid}" 2>/dev/null || true
```

**Why `disown`?**
1. Without `disown`, the job stays in the shell's job table
2. When the shell exits, it sends SIGHUP to all job-table members
3. With `disown`, the job is removed from the table — it won't receive SIGHUP
4. This allows tasks to survive even if `run_async` was called inside a temporary subshell

**Why `|| true`?**
`disown` returns non-zero if the PID is not in the job table (e.g., task already finished). The `|| true` prevents `set -e` from exiting.

---

## Performance Characteristics

| Operation | Complexity | Notes |
|---|---|---|
| `run_async` | O(1) | File writes + `&` + `disown` |
| `wait` (same process) | O(1) or O(n polls) | Fast path hits assoc array; slow path polls file |
| `is_running` | O(1) | Assoc array lookup; file fallback if needed |
| `output` | O(file size) | Reads stdout capture file |
| `cancel` | O(1) | kill -TERM + kill -KILL with short sleep |
| `cleanup` | O(n tasks) | Removes n status/rc/out/err files |

Each task uses ~5 file system entries. On systems with many short tasks, `cleanup` should be called periodically.

---

## Known Limitations

1. **Single-process state:** The associative array state is not visible across separate shell processes. Cross-process communication uses the file layer.

2. **No task persistence:** Tasks don't survive parent process exit (the PID is gone; no way to get the exit code from a dead background process).

3. **Maximum concurrency:** Default is `AB_TASK_MAX_JOBS=4`. Exceeding this in `run_parallel` causes queueing. Direct `run_async` calls have no built-in limit.

4. **Stdout-only capture:** `task.out` captures stdout. Stderr goes to `task.err` but `output()` returns only stdout. Use `output` for structured output; stderr is for logging.

5. **Shell function limitations:** Cannot pass shell functions as CMD to `run_async` unless they're `export -f`'d first (due to subshell scoping).
