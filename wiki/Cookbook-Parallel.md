# Cookbook: Parallel Execution

Patterns for concurrent and parallel processing with AstraBash.

---

## The Golden Rule

```bash
# ❌ WRONG — subshell blocks until task completes
TID="$(ab::task::run_async my_command)"

# ✅ CORRECT — direct call, ID in global
ab::task::run_async my_command
TID="${_AB_TASK_LAST_ID}"
```

---

## Fan-Out / Fan-In

```bash
source astrabash.sh
ab::import task log

ITEMS=("item1" "item2" "item3" "item4" "item5")

# Fan-out: start all tasks
declare -A tids=()
for item in "${ITEMS[@]}"; do
  ab::task::run_async process_one "${item}"
  tids["${item}"]="${_AB_TASK_LAST_ID}"
done

# Fan-in: collect results
results=()
for item in "${ITEMS[@]}"; do
  ab::task::wait "${tids[${item}]}"
  results+=("$(ab::task::output "${tids[${item}]}")")
done

ab::log::info "All results: ${results[*]}"
```

---

## Bounded Parallel Queue

```bash
source astrabash.sh
ab::import task log

JOBS=("job1" "job2" "job3" "job4" "job5" "job6" "job7" "job8")
MAX_CONCURRENT=3

process_job() { echo "Result: $1"; sleep 1; }
export -f process_job

# run_parallel handles the queue automatically
ab::task::run_parallel --jobs "${MAX_CONCURRENT}" \
  "${JOBS[@]/#/process_job }"
```

---

## Pipeline Stages

```bash
source astrabash.sh
ab::import task log

# Stage 1: fetch
fetch() { curl -sf "https://api.example.com/$1"; }

# Stage 2: transform
transform() { jq '.data | sort_by(.timestamp)'; }

# Stage 3: store
store() { cat > "/data/$1.json"; }

# Parallel fetch, then serial transform
declare -A fetch_tids=()
for id in {1..10}; do
  ab::task::run_async fetch "${id}"
  fetch_tids["${id}"]="${_AB_TASK_LAST_ID}"
done

for id in {1..10}; do
  ab::task::wait "${fetch_tids[${id}]}"
  raw="$(ab::task::output "${fetch_tids[${id}]}")"
  transformed="$(printf '%s' "${raw}" | transform)"
  store "${id}" <<< "${transformed}"
  ab::log::success "Processed ${id}"
done
```

---

## Map-Reduce

```bash
source astrabash.sh
ab::import task log math

FILES=(/var/log/*.log)

# Map: count lines per file (parallel)
declare -A map_tids=()
for f in "${FILES[@]}"; do
  ab::task::run_async wc -l "${f}"
  map_tids["${f}"]="${_AB_TASK_LAST_ID}"
done

# Reduce: sum all counts (serial)
total=0
for f in "${FILES[@]}"; do
  ab::task::wait "${map_tids[${f}]}"
  count="$(ab::task::output "${map_tids[${f}]}" | awk '{print $1}')"
  total=$(( total + count ))
done

ab::log::info "Total log lines: ${total}"
```

---

## Worker Pool Pattern

```bash
source astrabash.sh
ab::import task log

process_item() {
  local item="$1"
  sleep "$(( RANDOM % 2 + 1 ))"
  printf 'processed:%s\n' "${item}"
}
export -f process_item

# Generate 50 work items, process with 8 workers
ab::log::info "Processing 50 items with 8 workers..."
printf '%s\n' {1..50} | ab::task::run_pool 8 process_item | while read -r result; do
  ab::log::success "${result}"
done
```

---

## Timeout-Bounded Execution

```bash
source astrabash.sh
ab::import task log

run_with_timeout() {
  local timeout_secs="$1"; shift
  local cmd=("$@")

  ab::task::run_async "${cmd[@]}"
  local tid="${_AB_TASK_LAST_ID}"

  # Poll with timeout
  local elapsed=0
  while [[ "${elapsed}" -lt "${timeout_secs}" ]]; do
    ab::task::is_done "${tid}" && { ab::task::output "${tid}"; return 0; }
    ab::task::is_failed "${tid}" && return 1
    sleep 1
    elapsed=$(( elapsed + 1 ))
  done

  # Timeout
  ab::task::cancel "${tid}"
  ab::log::error "Command timed out after ${timeout_secs}s: ${cmd[*]}"
  return 124
}

# Run with 10 second timeout
if result="$(run_with_timeout 10 curl -sf "https://api.example.com/slow")"; then
  ab::log::success "Got result: ${result}"
else
  ab::log::warn "Command timed out or failed"
fi
```
