# task — Async Task Engine

The `task` module provides background job execution, callbacks, parallel workers, and task lifecycle management.

```bash
ab::import task
```

> **Critical rule:** Never use `$()` with `ab::task::run_async`. Read `_AB_TASK_LAST_ID` instead.

---

## Running Tasks

### `ab::task::run_async CMD [ARGS...]`

Start CMD in the background. Sets `_AB_TASK_LAST_ID`.

```bash
# ✅ CORRECT
ab::task::run_async do_work arg1 arg2
TID="${_AB_TASK_LAST_ID}"

# ❌ WRONG — kills the background job
TID="$(ab::task::run_async do_work arg1 arg2)"
```

**Why `_AB_TASK_LAST_ID`?** Command substitution `$()` runs in a subshell. Background jobs started in a subshell are killed when the subshell exits. See [Tutorial 3](../../tutorials/03-async-tasks.md#why-kills-background-jobs) for the full explanation.

### `ab::task::run_sync CMD [ARGS...]`

Run CMD synchronously, but tracked by the task system (allows uniform status/output checking).

```bash
ab::task::run_sync compile_project
TID="${_AB_TASK_LAST_ID}"
RC="$(ab::task::exit_code "${TID}")"
```

---

## Waiting

### `ab::task::wait TID`

Block until task TID completes. Returns its exit code.

```bash
ab::task::wait "${TID}"
echo "Exit code: $?"
```

### `ab::task::wait_all`

Wait for all running tasks to complete.

```bash
for item in "${ITEMS[@]}"; do
  ab::task::run_async process "${item}"
done
ab::task::wait_all
ab::log::success "All tasks complete"
```

### `ab::task::wait_timeout TID SECONDS`

Wait up to SECONDS. Returns 0 on success, 1 on timeout.

```bash
if ! ab::task::wait_timeout "${TID}" 60; then
  ab::log::error "Task timed out after 60s"
  ab::task::kill "${TID}"
fi
```

---

## Task State

### `ab::task::state TID`

Print current state: `pending`, `running`, `success`, `failure`.

```bash
STATE="$(ab::task::state "${TID}")"
```

### `ab::task::is_running TID`

Exit 0 if task is currently running.

```bash
while ab::task::is_running "${TID}"; do
  printf '.'
  sleep 1
done
```

### `ab::task::is_complete TID`

Exit 0 if task has finished (success or failure).

### `ab::task::exit_code TID`

Print the task's exit code.

```bash
RC="$(ab::task::exit_code "${TID}")"
[[ "${RC}" == "0" ]] && ab::log::success "Task succeeded"
```

### `ab::task::elapsed TID`

Print seconds since task started.

### `ab::task::list`

List all tracked task IDs.

---

## Output

### `ab::task::output TID`

Print the task's stdout.

```bash
RESULT="$(ab::task::output "${TID}")"
```

### `ab::task::stderr TID`

Print the task's stderr.

```bash
ab::task::stderr "${TID}" | ab::log::error
```

### `ab::task::tail TID [LINES]`

Print the last N lines of stdout (default: 10).

---

## Callbacks

### `ab::task::on_success TID FUNCTION [ARGS...]`

Call FUNCTION(TID, RC, ARGS...) when task succeeds.

```bash
notify_success() {
  local tid="$1"
  ab::notify::success "Build Complete" "$(ab::task::output "${tid}")"
}

ab::task::run_async make build
TID="${_AB_TASK_LAST_ID}"
ab::task::on_success "${TID}" notify_success
```

### `ab::task::on_failure TID FUNCTION [ARGS...]`

Call FUNCTION(TID, RC, ARGS...) when task fails.

```bash
ab::task::on_failure "${TID}" on_build_fail
```

### `ab::task::on_complete TID FUNCTION [ARGS...]`

Call FUNCTION regardless of success or failure.

```bash
cleanup_temp() { rm -rf "/tmp/build-${1}"; }
ab::task::on_complete "${TID}" cleanup_temp "${TID}"
```

---

## Parallel Patterns

### `ab::task::run_parallel FUNCTION ITEMS...`

Run FUNCTION once per ITEM in parallel. Wait for all to complete.

```bash
check_host() {
  local host="$1"
  nc -z -w3 "${host}" 22 2>/dev/null && echo "UP" || echo "DOWN"
}

ab::task::run_parallel check_host \
  "web01.example.com" \
  "web02.example.com" \
  "db01.example.com"
```

### `ab::task::run_pool N FUNCTION`

Read items from stdin, run FUNCTION for each item, at most N in parallel.

```bash
find /data -name "*.csv" | ab::task::run_pool 4 process_csv
```

### `ab::task::set_max_jobs N`

Set the maximum number of simultaneous background tasks (default: unlimited).

```bash
ab::task::set_max_jobs 8   # never more than 8 concurrent tasks
```

---

## Control

### `ab::task::kill TID [SIGNAL]`

Send signal to task (default: SIGTERM).

```bash
ab::task::kill "${TID}"         # graceful
ab::task::kill "${TID}" SIGKILL # force
```

### `ab::task::kill_all`

Kill all running tasks.

```bash
trap 'ab::task::kill_all' EXIT INT TERM
```

---

## Complete Example: Parallel Health Checks

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log time

SERVICES=(
  "api:api.internal:8080"
  "auth:auth.internal:8081"
  "db:postgres.internal:5432"
  "cache:redis.internal:6379"
)

check_service() {
  local entry="$1"
  IFS=':' read -r name host port <<< "${entry}"
  if nc -z -w2 "${host}" "${port}" 2>/dev/null; then
    printf '%s=UP' "${name}"
  else
    printf '%s=DOWN' "${name}"
    return 1
  fi
}

START="$(ab::time::now_ms)"
declare -A TASK_IDS

# Start all checks in parallel
for entry in "${SERVICES[@]}"; do
  name="${entry%%:*}"
  ab::task::run_async check_service "${entry}"
  TASK_IDS["${name}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
HEALTHY=0
UNHEALTHY=0

for entry in "${SERVICES[@]}"; do
  name="${entry%%:*}"
  tid="${TASK_IDS[${name}]}"

  ab::task::wait "${tid}"
  RC="$(ab::task::exit_code "${tid}")"
  OUTPUT="$(ab::task::output "${tid}")"

  if [[ "${RC}" == "0" ]]; then
    ab::log::success "  ${OUTPUT}"
    HEALTHY=$(( HEALTHY + 1 ))
  else
    ab::log::error "  ${OUTPUT}"
    UNHEALTHY=$(( UNHEALTHY + 1 ))
  fi
done

ELAPSED="$(( $(ab::time::now_ms) - START ))"
ab::log::info "Health check complete in ${ELAPSED}ms: ${HEALTHY} up, ${UNHEALTHY} down"
[[ "${UNHEALTHY}" -eq 0 ]] || exit 1
```

---

## See Also

- [lock module](lock.md) — mutex for concurrent task access to shared resources
- [Tutorial 3: Async Tasks](../../tutorials/03-async-tasks.md) — step-by-step guide
- [Task Engine Internals](../../wiki/Task-Engine-Internals) — how the engine works
- [Async task skill](../../.agents/skills/astrabash-task-async) — critical patterns and anti-patterns
