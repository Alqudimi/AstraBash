# Cookbook: Data Processing

Real-world data processing patterns using AstraBash.

---

## CSV Processing with Parallel Workers

```bash
#!/usr/bin/env bash
# process-csv.sh — Process a large CSV file with parallel workers
set -euo pipefail

source astrabash.sh
ab::import log task time format math

CSV_FILE="${1:?Usage: $0 <input.csv>}"
OUTPUT_DIR="${2:-./output}"
WORKERS="$(ab::math::clamp "$(nproc)" 2 8)"

ab::log::section "CSV Processing: $(basename "${CSV_FILE}")"
ab::log::info "Workers: ${WORKERS}"
ab::log::info "Output: ${OUTPUT_DIR}"

mkdir -p "${OUTPUT_DIR}"

TOTAL_LINES="$(wc -l < "${CSV_FILE}")"
ab::log::info "Records: $(ab::format::number "${TOTAL_LINES}")"

process_line() {
  local line="$1"
  local line_num="$2"

  # Skip header
  [[ "${line_num}" -eq 1 ]] && return 0

  # Parse CSV fields (naive: assumes no quoted commas)
  IFS=',' read -r id name email amount date <<< "${line}"

  # Validate
  [[ -z "${id}" || -z "${email}" ]] && return 0

  # Transform
  name="$(ab::str::trim "${name}")"
  amount="$(ab::str::trim "${amount}")"
  amount="${amount//[^0-9.]/}"  # strip currency symbols

  # Output
  printf '%s,%s,%s\n' "${id}" "${name}" "${amount}" \
    >> "${OUTPUT_DIR}/processed.csv"
}

START="$(ab::time::now_ms)"
LINE_NUM=0

while IFS= read -r line; do
  LINE_NUM=$(( LINE_NUM + 1 ))
  process_line "${line}" "${LINE_NUM}" &

  # Control concurrency
  if (( LINE_NUM % WORKERS == 0 )); then
    wait
  fi
done < "${CSV_FILE}"
wait  # wait for last batch

ELAPSED="$(ab::time::format_duration_ms "$(( $(ab::time::now_ms) - START ))")"
OUTPUT_LINES="$(wc -l < "${OUTPUT_DIR}/processed.csv" 2>/dev/null || echo 0)"

ab::log::success "Processed $(ab::format::number "${OUTPUT_LINES}") records in ${ELAPSED}"
```

---

## JSON API Data Collection

```bash
#!/usr/bin/env bash
# collect-metrics.sh — Collect metrics from multiple APIs in parallel
set -euo pipefail

source astrabash.sh
ab::import log task json http store time format

COLLECT_START="$(ab::time::now_ms)"

# API endpoints to collect from
declare -A ENDPOINTS=(
  ["users"]="https://api.example.com/v1/metrics/users"
  ["orders"]="https://api.example.com/v1/metrics/orders"
  ["revenue"]="https://api.example.com/v1/metrics/revenue"
  ["inventory"]="https://api.example.com/v1/metrics/inventory"
  ["support"]="https://api.example.com/v1/metrics/support"
)

HEADERS=("Authorization: Bearer ${API_TOKEN}" "Accept: application/json")

fetch_metric() {
  local name="$1" url="$2"

  RESPONSE="$(ab::http::get "${url}" "${HEADERS[@]}")" || {
    ab::log::error "[${name}] Request failed"
    return 1
  }

  ab::json::validate "${RESPONSE}" || {
    ab::log::error "[${name}] Invalid JSON response"
    return 1
  }

  # Cache the result
  ab::store::set "metric:${name}" "${RESPONSE}" 3600  # cache 1 hour
  ab::log::debug "[${name}] Collected"
}

# Fire all requests in parallel
declare -A TIDS
for name in "${!ENDPOINTS[@]}"; do
  ab::task::run_async fetch_metric "${name}" "${ENDPOINTS[${name}]}"
  TIDS["${name}"]="${_AB_TASK_LAST_ID}"
done

# Wait for all
ERRORS=0
for name in "${!TIDS[@]}"; do
  ab::task::wait "${TIDS[${name}]}" || {
    ab::log::error "Failed to collect: ${name}"
    ERRORS=$(( ERRORS + 1 ))
  }
done

[[ "${ERRORS}" -gt 0 ]] && ab::log::warn "${ERRORS} collection(s) failed"

# Process collected data
ab::log::section "Metrics Summary — $(ab::time::date)"

USERS_DATA="$(ab::store::get "metric:users")"
ORDERS_DATA="$(ab::store::get "metric:orders")"
REVENUE_DATA="$(ab::store::get "metric:revenue")"

TOTAL_USERS="$(ab::json::get "${USERS_DATA}" "total")"
ACTIVE_USERS="$(ab::json::get "${USERS_DATA}" "active_today")"
TOTAL_ORDERS="$(ab::json::get "${ORDERS_DATA}" "count_today")"
TOTAL_REVENUE="$(ab::json::get "${REVENUE_DATA}" "total_today")"

ab::format::table "Metric" "Value" -- \
  "Total users"    "$(ab::format::number "${TOTAL_USERS}")" \
  "Active today"   "$(ab::format::number "${ACTIVE_USERS}")" \
  "Orders today"   "$(ab::format::number "${TOTAL_ORDERS}")" \
  "Revenue today"  "$(ab::format::bytes "$((TOTAL_REVENUE * 100))")"

ELAPSED="$(ab::time::format_duration_ms "$(( $(ab::time::now_ms) - COLLECT_START ))")"
ab::log::success "Collection complete in ${ELAPSED}"
```

---

## Log Analysis Pipeline

```bash
#!/usr/bin/env bash
# analyze-logs.sh — Parse and analyze application logs
set -euo pipefail

source astrabash.sh
ab::import log str math format time

LOG_FILE="${1:?Usage: $0 <logfile>}"
[[ -f "${LOG_FILE}" ]] || ab::log::fatal "File not found: ${LOG_FILE}"

ab::log::section "Log Analysis: $(basename "${LOG_FILE}")"
ab::log::info "File size: $(ab::format::bytes "$(stat -c%s "${LOG_FILE}")")"

# Counters
declare -A LEVEL_COUNTS=(
  [DEBUG]=0 [INFO]=0 [WARN]=0 [ERROR]=0 [FATAL]=0
)
TOTAL_LINES=0
ERROR_LINES=()

while IFS= read -r line; do
  TOTAL_LINES=$(( TOTAL_LINES + 1 ))

  # Extract log level
  if [[ "${line}" =~ \[(DEBUG|INFO|WARN|ERROR|FATAL)\] ]]; then
    LEVEL="${BASH_REMATCH[1]}"
    LEVEL_COUNTS["${LEVEL}"]=$(( LEVEL_COUNTS["${LEVEL}"] + 1 ))

    # Collect error lines (limit to first 100)
    if [[ "${LEVEL}" == "ERROR" || "${LEVEL}" == "FATAL" ]]; then
      [[ "${#ERROR_LINES[@]}" -lt 100 ]] && ERROR_LINES+=("${line}")
    fi
  fi
done < "${LOG_FILE}"

# Report
ab::log::info "Total lines: $(ab::format::number "${TOTAL_LINES}")"
echo ""
ab::format::table "Level" "Count" "%" -- \
  "DEBUG" "$(ab::format::number "${LEVEL_COUNTS[DEBUG]}")" \
    "$(ab::math::percent "${LEVEL_COUNTS[DEBUG]}" "${TOTAL_LINES}")%" \
  "INFO"  "$(ab::format::number "${LEVEL_COUNTS[INFO]}")"  \
    "$(ab::math::percent "${LEVEL_COUNTS[INFO]}"  "${TOTAL_LINES}")%" \
  "WARN"  "$(ab::format::number "${LEVEL_COUNTS[WARN]}")"  \
    "$(ab::math::percent "${LEVEL_COUNTS[WARN]}"  "${TOTAL_LINES}")%" \
  "ERROR" "$(ab::format::number "${LEVEL_COUNTS[ERROR]}")" \
    "$(ab::math::percent "${LEVEL_COUNTS[ERROR]}" "${TOTAL_LINES}")%" \
  "FATAL" "$(ab::format::number "${LEVEL_COUNTS[FATAL]}")" \
    "$(ab::math::percent "${LEVEL_COUNTS[FATAL]}" "${TOTAL_LINES}")%"

# Show recent errors
if [[ "${#ERROR_LINES[@]}" -gt 0 ]]; then
  echo ""
  ab::log::warn "Recent errors (${#ERROR_LINES[@]}):"
  for line in "${ERROR_LINES[@]:0:10}"; do
    ab::log::error "  ${line}"
  done
fi

# Alert on high error rate
ERROR_PCT="$(ab::math::percent "${LEVEL_COUNTS[ERROR]}" "${TOTAL_LINES}")"
if [[ "${ERROR_PCT}" -gt 5 ]]; then
  ab::log::warn "HIGH ERROR RATE: ${ERROR_PCT}%"
fi
```

---

## Database Export and Transform

```bash
#!/usr/bin/env bash
# db-export.sh — Export, transform, and archive database data
set -euo pipefail

source astrabash.sh
ab::import log time file format retry

DB_HOST="${DB_HOST:?DB_HOST not set}"
DB_NAME="${DB_NAME:?DB_NAME not set}"
DB_USER="${DB_USER:?DB_USER not set}"

TIMESTAMP="$(ab::time::date "%Y%m%d_%H%M%S")"
OUTPUT_DIR="/var/backups/db/${TIMESTAMP}"
mkdir -p "${OUTPUT_DIR}"

ab::log::section "Database Export: ${DB_NAME}"
ab::log::info "Host: ${DB_HOST}"
ab::log::info "Output: ${OUTPUT_DIR}"

export_table() {
  local table="$1"
  local output="${OUTPUT_DIR}/${table}.csv"

  ab::log::info "  Exporting ${table}..."
  local start
  start="$(ab::time::now_ms)"

  # Export with header
  psql -h "${DB_HOST}" -U "${DB_USER}" -d "${DB_NAME}" \
    -c "\COPY ${table} TO STDOUT WITH CSV HEADER" \
    > "${output}" 2>/dev/null

  local rows
  rows="$(( $(wc -l < "${output}") - 1 ))"  # subtract header
  local elapsed
  elapsed="$(ab::time::format_duration_ms "$(( $(ab::time::now_ms) - start ))")"
  local size
  size="$(ab::format::bytes "$(ab::file::size "${output}")")"

  ab::log::success "  ${table}: $(ab::format::number "${rows}") rows, ${size} (${elapsed})"
}

# Get all tables
TABLES=()
while IFS= read -r table; do
  TABLES+=("${table}")
done < <(psql -h "${DB_HOST}" -U "${DB_USER}" -d "${DB_NAME}" \
  -t -c "SELECT tablename FROM pg_tables WHERE schemaname='public'" 2>/dev/null)

ab::log::info "Tables: ${#TABLES[@]}"

# Export each table (with retry for transient failures)
for table in "${TABLES[@]}"; do
  ab::retry::run --max 3 --delay 5 export_table "${table}"
done

# Compress the export
ab::log::info "Compressing..."
ARCHIVE="${OUTPUT_DIR}.tar.gz"
tar -czf "${ARCHIVE}" "${OUTPUT_DIR}/"
rm -rf "${OUTPUT_DIR}"

ARCHIVE_SIZE="$(ab::format::bytes "$(ab::file::size "${ARCHIVE}")")"
ab::log::success "Archive: ${ARCHIVE} (${ARCHIVE_SIZE})"

# Cleanup old archives (keep 30 days)
find /var/backups/db -name "*.tar.gz" -mtime +30 -delete
ab::log::info "Old archives cleaned up"
```

---

## See Also

- [Parallel Processing Examples](../examples/parallel-processing.md)
- [File Processing Cookbook](index.md#file-processing)
- [Task Module](../api/modules/../index.md#task)
- [JSON Module](../api/modules/json.md)
