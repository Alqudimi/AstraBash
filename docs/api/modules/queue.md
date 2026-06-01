# queue — Job Queues

The `queue` module provides file-backed FIFO queues and priority queues for inter-process job passing.

```bash
ab::import queue
```

---

## Basic Queue

### `ab::queue::create NAME`

Create a named queue.

```bash
ab::queue::create "jobs"
ab::queue::create "/var/run/myapp/mail-queue"  # absolute path
```

### `ab::queue::push NAME ITEM`

Add an item to the back of the queue.

```bash
ab::queue::push "jobs" "process-file:/data/report.csv"
ab::queue::push "jobs" "send-email:user@example.com:subject:body"
ab::queue::push "jobs" "$(printf '%s' "${JSON_PAYLOAD}")"
```

### `ab::queue::pop NAME`

Remove and print the front item. Returns 1 if queue is empty.

```bash
JOB="$(ab::queue::pop "jobs")"
if [[ -n "${JOB}" ]]; then
  process_job "${JOB}"
fi
```

### `ab::queue::peek NAME`

Print the front item without removing it.

```bash
NEXT="$(ab::queue::peek "jobs")"
ab::log::info "Next job: ${NEXT}"
```

---

## Queue State

### `ab::queue::size NAME`

Print number of items in queue.

```bash
COUNT="$(ab::queue::size "jobs")"
ab::log::info "Queue depth: ${COUNT}"
```

### `ab::queue::is_empty NAME`

Exit 0 if queue has no items.

```bash
ab::queue::is_empty "jobs" && ab::log::info "Nothing to do"
```

### `ab::queue::list NAME`

Print all items (one per line) without removing them.

### `ab::queue::clear NAME`

Remove all items.

```bash
ab::queue::clear "jobs"
```

---

## Blocking Pop

### `ab::queue::wait_and_pop NAME [TIMEOUT]`

Block until an item is available, then pop it. Returns 1 on timeout.

```bash
# Worker loop
while true; do
  if JOB="$(ab::queue::wait_and_pop "jobs" 30)"; then
    process_job "${JOB}"
  else
    ab::log::debug "Queue idle — waiting..."
  fi
done
```

---

## Priority Queue

```bash
# Push with priority (lower number = higher priority)
ab::queue::push_priority "pq" "critical-job" 1
ab::queue::push_priority "pq" "normal-job"   5
ab::queue::push_priority "pq" "low-prio-job" 10

# Pop always returns highest priority (lowest number) first
ab::queue::pop "pq"   # → critical-job
ab::queue::pop "pq"   # → normal-job
ab::queue::pop "pq"   # → low-prio-job
```

---

## Producer-Consumer Pattern

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import queue task log

QUEUE="work-queue-$$"
ab::queue::create "${QUEUE}"

# Producer: push work items
producer() {
  for i in {1..20}; do
    ab::queue::push "${QUEUE}" "task-${i}"
    sleep 0.1
  done
  ab::queue::push "${QUEUE}" "STOP"  # sentinel
}

# Consumer: process until STOP
consumer() {
  local id="$1"
  while true; do
    JOB="$(ab::queue::wait_and_pop "${QUEUE}" 5)" || {
      ab::log::warn "Consumer ${id}: timeout"
      continue
    }
    [[ "${JOB}" == "STOP" ]] && {
      # Put the sentinel back for other consumers
      ab::queue::push "${QUEUE}" "STOP"
      break
    }
    ab::log::info "Worker ${id}: processing ${JOB}"
    sleep 0.2  # simulate work
  done
}

# Start consumers
ab::task::run_async consumer 1; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async consumer 2; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async consumer 3; T3="${_AB_TASK_LAST_ID}"

# Run producer
producer

# Wait for consumers
ab::task::wait "${T1}"
ab::task::wait "${T2}"
ab::task::wait "${T3}"

ab::queue::clear "${QUEUE}"
ab::log::success "All tasks processed"
```

---

## See Also

- [task module](task.md) — parallel task execution
- [lock module](lock.md) — queue operations with mutual exclusion
