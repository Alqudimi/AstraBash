# Example: Parallel Processing

Real-world examples of parallel execution patterns.

---

## Parallel File Processing

Process many files concurrently with bounded parallelism:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

WORKERS="${1:-4}"
INPUT_DIR="${2:-.}"
OUTPUT_DIR="${3:-/tmp/processed}"

mkdir -p "${OUTPUT_DIR}"

# Collect files
mapfile -t files < <(find "${INPUT_DIR}" -name '*.log' -type f)
total="${#files[@]}"
ab::log::info "Processing ${total} files with ${WORKERS} workers"

start_ms="$(ab::compat::hrtime_ms)"

process_file() {
  local infile="$1"
  local outfile="${OUTPUT_DIR}/$(basename "${infile}" .log).processed"

  # Example: sort + deduplicate log entries
  sort -u "${infile}" > "${outfile}"
  printf '%d' "$(wc -l < "${outfile}")"  # print line count to stdout
}
export -f process_file
export OUTPUT_DIR

declare -A task_map=()
processed=0
failed=0

# Start all tasks
for file in "${files[@]}"; do
  ab::task::run_async process_file "${file}"
  task_map["${file}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
for file in "${files[@]}"; do
  tid="${task_map[${file}]}"
  ab::task::wait "${tid}"

  if ab::task::is_done "${tid}"; then
    line_count="$(ab::task::output "${tid}")"
    ab::log::success "$(basename "${file}"): ${line_count} unique lines"
    processed=$(( processed + 1 ))
  else
    ab::log::error "Failed: ${file}"
    failed=$(( failed + 1 ))
  fi
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::info "───────────────────────────────────"
ab::log::info "Processed: ${processed}/${total} files"
ab::log::info "Failed:    ${failed} files"
ab::log::info "Time:      $(ab::format::duration_ms "${elapsed}")"
[[ "${failed}" -eq 0 ]] || exit 1
```

---

## Parallel HTTP Health Checks

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

# Read service URLs from arguments or config
SERVICES=("$@")
if [[ "${#SERVICES[@]}" -eq 0 ]]; then
  ab::log::fatal "Usage: health-check.sh URL [URL...]"
fi

ab::log::info "Checking ${#SERVICES[@]} services..."

declare -A task_map=()
start_ms="$(ab::compat::hrtime_ms)"

# Start all checks simultaneously
for url in "${SERVICES[@]}"; do
  ab::task::run_async bash -c "
    START=\$(date +%s%3N)
    CODE=\$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 '${url}' 2>/dev/null || echo 'ERR')
    END=\$(date +%s%3N)
    printf '%s %s %s' \"\${CODE}\" \"\$(( END - START ))\" '${url}'
  "
  task_map["${url}"]="${_AB_TASK_LAST_ID}"
done

# Collect and display results
healthy=0
unhealthy=0

printf '\n%-8s %-8s %s\n' "STATUS" "TIME" "URL"
printf '%s\n' "$(printf '─%.0s' {1..60})"

for url in "${SERVICES[@]}"; do
  tid="${task_map[${url}]}"
  ab::task::wait "${tid}"

  if ab::task::is_done "${tid}"; then
    read -r code latency check_url <<< "$(ab::task::output "${tid}")"

    if [[ "${code}" == "200" ]]; then
      printf '\033[32m%-8s\033[0m %-8s %s\n' "${code}" "${latency}ms" "${url}"
      healthy=$(( healthy + 1 ))
    else
      printf '\033[31m%-8s\033[0m %-8s %s\n' "${code}" "${latency}ms" "${url}"
      unhealthy=$(( unhealthy + 1 ))
    fi
  else
    printf '\033[31m%-8s\033[0m %-8s %s\n' "FAIL" "---" "${url}"
    unhealthy=$(( unhealthy + 1 ))
  fi
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
printf '\n'
ab::log::info "Total time: $(ab::format::duration_ms "${elapsed}")"
ab::log::info "Healthy: ${healthy} | Unhealthy: ${unhealthy}"

[[ "${unhealthy}" -eq 0 ]] && ab::log::success "All services healthy" || {
  ab::log::error "${unhealthy} service(s) unhealthy"
  exit 1
}
```

---

## Worker Pool with Progress Tracking

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log math format

ITEMS=({1..50})  # 50 work items
WORKERS=8

process_item() {
  local item="$1"
  # Simulate variable work time
  sleep "$(echo "scale=2; ${item} % 3 / 10 + 0.1" | bc)"
  printf 'result-%s' "${item}"
}
export -f process_item

total="${#ITEMS[@]}"
completed=0
failed=0
declare -A task_map=()

ab::log::info "Starting ${total} items with ${WORKERS} workers..."

# Batch processing — send WORKERS items at a time
i=0
while [[ "${i}" -lt "${total}" ]]; do
  # Fill the worker pool
  batch_start="${i}"
  batch_end=$(( i + WORKERS ))
  [[ "${batch_end}" -gt "${total}" ]] && batch_end="${total}"

  # Start a batch
  for (( j=batch_start; j<batch_end; j++ )); do
    item="${ITEMS[${j}]}"
    ab::task::run_async process_item "${item}"
    task_map["${item}"]="${_AB_TASK_LAST_ID}"
  done

  # Wait for batch to complete
  for (( j=batch_start; j<batch_end; j++ )); do
    item="${ITEMS[${j}]}"
    tid="${task_map[${item}]}"
    ab::task::wait "${tid}"

    if ab::task::is_done "${tid}"; then
      completed=$(( completed + 1 ))
    else
      failed=$(( failed + 1 ))
      ab::log::error "Item ${item} failed"
    fi

    pct="$(ab::format::percent "${completed}" "${total}")"
    printf '\r  Progress: %s (%d/%d)' "${pct}" "${completed}" "${total}"
  done

  i="${batch_end}"
done

printf '\n'
ab::log::success "Completed ${completed}/${total} items (${failed} failed)"
```
