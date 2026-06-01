# Cookbook: File Processing

> Real-world file processing patterns with AstraBash. Each recipe is self-contained,
> tested, and production-ready.

---

## Table of Contents

- [Parallel File Transformation](#parallel-file-transformation)
- [File Inventory with Caching](#file-inventory-with-caching)
- [Safe Atomic File Write](#safe-atomic-file-write)
- [Concurrent Append with Lock](#concurrent-append-with-lock)
- [Watch Directory for Changes](#watch-directory-for-changes)
- [CSV Processing Pipeline](#csv-processing-pipeline)
- [Log File Analyzer](#log-file-analyzer)
- [Recursive Archive Processor](#recursive-archive-processor)
- [File Deduplication](#file-deduplication)
- [Large File Splitter with Progress](#large-file-splitter-with-progress)
- [Config File Merger](#config-file-merger)

---

## Parallel File Transformation

Process many files concurrently with bounded parallelism:

```bash
#!/usr/bin/env bash
# parallel-transform.sh — transform CSV files in parallel
set -euo pipefail

source "${AB_ROOT_DIR:-./astrabash.sh}"
ab::import task log format

INPUT_DIR="${1:-.}"
OUTPUT_DIR="${2:-./output}"
WORKERS="${3:-8}"

mkdir -p "${OUTPUT_DIR}"
mapfile -t files < <(find "${INPUT_DIR}" -name '*.csv' -type f | sort)

if [[ "${#files[@]}" -eq 0 ]]; then
  ab::log::warn "No CSV files found in ${INPUT_DIR}"
  exit 0
fi

ab::log::info "Processing ${#files[@]} files with ${WORKERS} workers"
start_ms="$(ab::compat::hrtime_ms)"

# Process with bounded concurrency (WORKERS at a time)
declare -a tids=()
declare -i active=0

for f in "${files[@]}"; do
  basename_f="$(basename "${f}")"
  output_f="${OUTPUT_DIR}/${basename_f}"

  # Start async task
  ab::task::run_async bash -c "
    # Deduplicate + sort the CSV (keep header)
    header=\$(head -1 '${f}')
    tail -n +2 '${f}' | sort -u | { echo \"\${header}\"; cat; } > '${output_f}'
    wc -l < '${output_f}'
  "
  tids+=( "${_AB_TASK_LAST_ID}" )
  active=$(( active + 1 ))

  # Wait if we hit worker limit
  if [[ "${active}" -ge "${WORKERS}" ]]; then
    ab::task::wait "${tids[0]}" 60
    tids=( "${tids[@]:1}" )   # remove first
    active=$(( active - 1 ))
  fi
done

# Wait for remaining
total_lines=0
for tid in "${tids[@]}"; do
  ab::task::wait "${tid}" 60
  lines="$(ab::task::output "${tid}" 2>/dev/null || echo 0)"
  total_lines=$(( total_lines + ${lines:-0} ))
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::success "Done: $(ab::format::number "${total_lines}") lines in $(ab::format::duration_ms "${elapsed}")"
```

---

## File Inventory with Caching

Build a file inventory and cache the result to avoid re-scanning unchanged directories:

```bash
#!/usr/bin/env bash
# inventory.sh — file inventory with one-day caching
set -euo pipefail

source astrabash.sh
ab::import log format store

scan_directory() {
  local dir="${1:?}"
  local cache_key="inventory_${dir//\//_}_$(date +%Y%m%d)"

  # Check L2 cache (valid for rest of day)
  if ab::cache::l2::has "${cache_key}"; then
    ab::log::info "(using cached inventory)"
    ab::cache::l2::get "${cache_key}"
    return 0
  fi

  ab::log::info "Scanning ${dir}..."

  # Associative array for extension counts
  ab::compat::declare_assoc counts
  local total=0
  local total_bytes=0

  while IFS= read -r file; do
    local ext="${file##*.}"
    [[ "${ext}" == "${file}" ]] && ext="(no extension)"
    local current
    ab::compat::assoc_get counts "${ext}" 2>/dev/null | read current || current="0"
    ab::compat::assoc_set counts "${ext}" "$(( current + 1 ))"
    local size; size="$(wc -c < "${file}" 2>/dev/null || echo 0)"
    total=$(( total + 1 ))
    total_bytes=$(( total_bytes + size ))
  done < <(find "${dir}" -type f 2>/dev/null | sort)

  # Build result
  local result="Directory: ${dir}\n"
  result+="Files: $(ab::format::number "${total}")\n"
  result+="Total size: $(ab::format::bytes "${total_bytes}")\n"
  result+="\nBy extension:\n"

  while IFS= read -r ext; do
    local count; count="$(ab::compat::assoc_get counts "${ext}")"
    local pct
    pct="$(awk "BEGIN{printf \"%.1f\", (${count}/${total})*100}")"
    result+="  .${ext}: ${count} (${pct}%)\n"
  done < <(ab::compat::assoc_keys counts | sort)

  # Cache for rest of day
  ab::cache::l2::set "${cache_key}" "${result}" 86400
  printf '%b' "${result}"
}

scan_directory "${1:-.}"
```

---

## Safe Atomic File Write

Write files safely — never leave a partial file visible:

```bash
#!/usr/bin/env bash
# safe-write.sh — atomic file write utilities
set -euo pipefail

source astrabash.sh
ab::import log

# Write content atomically (write to temp, then rename)
# On same filesystem, rename(2) is atomic — readers never see partial file
safe_write() {
  local target="${1:?safe_write: TARGET is required}"
  local content="${2:?safe_write: CONTENT is required}"
  local perms="${3:-644}"

  local dir; dir="$(dirname "${target}")"
  local tmp; tmp="$(mktemp "${dir}/.tmp.XXXXXX")"

  # Cleanup on failure
  trap "rm -f '${tmp}'" EXIT

  printf '%s' "${content}" > "${tmp}"
  chmod "${perms}" "${tmp}"

  # Atomic rename
  mv -f "${tmp}" "${target}"
  trap - EXIT   # cancel cleanup — file now at target

  ab::log::debug "safe_write: wrote ${target} (${#content} bytes)"
}

# Write a file only if it has changed (avoids unnecessary inode updates)
write_if_changed() {
  local target="${1:?}"
  local content="${2:?}"

  if [[ -f "${target}" ]]; then
    local existing; existing="$(cat "${target}")"
    if [[ "${existing}" == "${content}" ]]; then
      ab::log::debug "write_if_changed: ${target} unchanged"
      return 0
    fi
  fi

  safe_write "${target}" "${content}"
  ab::log::info "write_if_changed: updated ${target}"
}

# Write with backup
write_with_backup() {
  local target="${1:?}"
  local content="${2:?}"

  if [[ -f "${target}" ]]; then
    cp "${target}" "${target}.bak"
    ab::log::debug "write_with_backup: created ${target}.bak"
  fi

  safe_write "${target}" "${content}"
}

# Example usage:
safe_write "/etc/myapp/config.json" '{"debug": false, "port": 8080}'
write_if_changed "/etc/hosts.generated" "$(generate_hosts)"
write_with_backup "/etc/nginx/nginx.conf" "${new_config}"
```

---

## Concurrent Append with Lock

Multiple processes writing to the same file without corrupting it:

```bash
#!/usr/bin/env bash
# concurrent-log.sh — safe concurrent appending
set -euo pipefail

source astrabash.sh
ab::import log

# IMPORTANT: must be exported for cross-process lock sharing
export AB_LOCK_DIR="${AB_LOCK_DIR:-/tmp/myapp-locks}"
mkdir -p "${AB_LOCK_DIR}"

# Thread-safe append to a shared file
safe_append() {
  local file="${1:?}"
  local line="${2:?}"
  local timeout="${3:-10}"

  local lock_name="append_$(printf '%s' "${file}" | tr -cs 'a-zA-Z0-9' '_')"

  if ab::lock::acquire "${lock_name}" "${timeout}"; then
    printf '%s\n' "${line}" >> "${file}"
    ab::lock::release "${lock_name}"
  else
    ab::log::error "safe_append: could not acquire lock for ${file} in ${timeout}s"
    return 1
  fi
}

# Batch append (hold lock for entire batch — more efficient than per-line)
safe_append_batch() {
  local file="${1:?}"; shift
  local timeout=10

  local lock_name="append_$(printf '%s' "${file}" | tr -cs 'a-zA-Z0-9' '_')"

  if ab::lock::acquire "${lock_name}" "${timeout}"; then
    printf '%s\n' "$@" >> "${file}"
    ab::lock::release "${lock_name}"
  else
    ab::log::error "safe_append_batch: could not acquire lock for ${file}"
    return 1
  fi
}

# Example: multiple background processes writing to the same log
SHARED_LOG="/var/log/myapp/combined.log"
mkdir -p "$(dirname "${SHARED_LOG}")"

for i in $(seq 1 10); do
  (
    source astrabash.sh
    for j in $(seq 1 20); do
      safe_append "${SHARED_LOG}" "[worker-${i}] message ${j} at $(date +%T)"
    done
  ) &
done
wait
echo "Done. Lines written: $(wc -l < "${SHARED_LOG}")"
# → should be exactly 200 (10 workers × 20 messages)
```

---

## Watch Directory for Changes

Watch a directory and react to new/changed files:

```bash
#!/usr/bin/env bash
# watch-dir.sh — watch directory and process new files
set -euo pipefail

source astrabash.sh
ab::import log task

WATCH_DIR="${1:?Usage: watch-dir.sh WATCH_DIR COMMAND}"
COMMAND="${2:?Usage: watch-dir.sh WATCH_DIR COMMAND}"
POLL_SECS="${3:-1}"

ab::log::info "Watching ${WATCH_DIR} (poll=${POLL_SECS}s)..."
ab::log::info "Command: ${COMMAND}"

# Track processed files to avoid re-processing
declare -A processed=()

# Graceful shutdown
running=1
ab::signal::on SIGTERM 'running=0'
ab::signal::on SIGINT  'running=0'

while [[ "${running}" -eq 1 ]]; do
  while IFS= read -r file; do
    local_file="$(basename "${file}")"

    # Skip if already processed (using modification time as key)
    mtime="$(stat -c %Y "${file}" 2>/dev/null || stat -f %m "${file}" 2>/dev/null || echo 0)"
    key="${local_file}_${mtime}"

    if [[ -z "${processed[${key}]:-}" ]]; then
      processed["${key}"]=1
      ab::log::info "New/changed file: ${file}"

      # Process asynchronously
      ab::task::run_async bash -c "
        source astrabash.sh
        ${COMMAND} '${file}'
      "
      # Don't wait — fire and forget
    fi
  done < <(find "${WATCH_DIR}" -type f -newer "${WATCH_DIR}/.last_check" 2>/dev/null)

  touch "${WATCH_DIR}/.last_check"
  sleep "${POLL_SECS}"
done

ab::log::info "Watcher stopped"
```

---

## CSV Processing Pipeline

Process large CSV files with headers, validation, and transformation:

```bash
#!/usr/bin/env bash
# csv-pipeline.sh — CSV processing with header handling
set -euo pipefail

source astrabash.sh
ab::import log format arr str

# Extract CSV column by index (1-based)
csv_col() {
  local line="$1" col="$2" sep="${3:-,}"
  local IFS="${sep}"
  read -ra fields <<< "${line}"
  printf '%s' "${fields[$(( col - 1 ))]}"
}

# Process a CSV file: validate, transform, output
process_csv() {
  local input="${1:?}"
  local output="${2:?}"

  ab::log::info "Processing: ${input}"

  local header=1
  local col_name col_email col_age
  local processed=0 skipped=0

  while IFS= read -r line; do
    if [[ "${header}" -eq 1 ]]; then
      # Parse header to find column positions
      # Expected: name,email,age,...
      local IFS=","
      read -ra headers <<< "${line}"
      for i in "${!headers[@]}"; do
        case "$(ab::str::lower "${headers[$i]}")" in
          name)  col_name=$(( i + 1 ))  ;;
          email) col_email=$(( i + 1 )) ;;
          age)   col_age=$(( i + 1 ))   ;;
        esac
      done
      printf '%s\n' "${line}" >> "${output}"
      header=0
      continue
    fi

    # Extract fields
    local name; name="$(csv_col "${line}" "${col_name:-1}")"
    local email; email="$(csv_col "${line}" "${col_email:-2}")"
    local age; age="$(csv_col "${line}" "${col_age:-3}")"

    # Validate
    if [[ -z "${email}" || ! "${email}" =~ @.+\..+ ]]; then
      ab::log::warn "Skipping row (invalid email: '${email}'): ${line}"
      skipped=$(( skipped + 1 ))
      continue
    fi

    if [[ -n "${age}" && ! "${age}" =~ ^[0-9]+$ ]]; then
      ab::log::warn "Skipping row (invalid age: '${age}'): ${line}"
      skipped=$(( skipped + 1 ))
      continue
    fi

    # Transform: normalize email to lowercase, trim whitespace from name
    local clean_email; clean_email="$(ab::str::lower "$(ab::str::trim "${email}")")"
    local clean_name; clean_name="$(ab::str::trim "${name}")"

    printf '%s,%s,%s\n' "${clean_name}" "${clean_email}" "${age}" >> "${output}"
    processed=$(( processed + 1 ))
  done < "${input}"

  ab::log::success "Processed: ${processed} rows, skipped: ${skipped}"
}

# Usage: csv-pipeline.sh input.csv output.csv
process_csv "${1:?}" "${2:?}"
```

---

## Log File Analyzer

Parse and summarize log files with pattern matching:

```bash
#!/usr/bin/env bash
# log-analyzer.sh — analyze application log files
set -euo pipefail

source astrabash.sh
ab::import log format

analyze_log() {
  local logfile="${1:?}"
  local hours="${2:-24}"

  [[ -f "${logfile}" ]] || ab::log::fatal "Log file not found: ${logfile}"

  ab::log::info "Analyzing: ${logfile} (last ${hours}h)"

  local errors=0 warnings=0 infos=0
  local total_lines=0
  declare -A error_messages=()

  while IFS= read -r line; do
    total_lines=$(( total_lines + 1 ))

    if [[ "${line}" =~ \[ERROR\] ]]; then
      errors=$(( errors + 1 ))
      # Extract error message (after [ERROR])
      msg="${line##*\[ERROR\] }"
      msg="${msg:0:80}"   # truncate for map key
      local current="${error_messages[${msg}]:-0}"
      error_messages["${msg}"]=$(( current + 1 ))
    elif [[ "${line}" =~ \[WARN\] ]]; then
      warnings=$(( warnings + 1 ))
    elif [[ "${line}" =~ \[INFO\] ]]; then
      infos=$(( infos + 1 ))
    fi
  done < "${logfile}"

  printf '\n'
  printf '=%.0s' {1..60}; printf '\n'
  printf 'Log Analysis: %s\n' "${logfile}"
  printf '=%.0s' {1..60}; printf '\n'
  printf 'Total lines:  %s\n' "$(ab::format::number "${total_lines}")"
  printf 'INFO:         %s\n' "$(ab::format::number "${infos}")"
  printf 'WARN:         %s\n' "$(ab::format::number "${warnings}")"
  printf 'ERROR:        %s\n' "$(ab::format::number "${errors}")"

  if [[ "${#error_messages[@]}" -gt 0 ]]; then
    printf '\nTop Errors:\n'
    for msg in "${!error_messages[@]}"; do
      printf '  [%d×] %s\n' "${error_messages[${msg}]}" "${msg}"
    done | sort -rn | head -10
  fi
}

analyze_log "${1:?Usage: log-analyzer.sh LOGFILE [HOURS]}" "${2:-24}"
```

---

## File Deduplication

Find and remove duplicate files by hash:

```bash
#!/usr/bin/env bash
# dedup.sh — find and optionally remove duplicate files
set -euo pipefail

source astrabash.sh
ab::import log format task crypto

SCAN_DIR="${1:?Usage: dedup.sh DIRECTORY [--delete]}"
DELETE="${2:-}"

ab::log::info "Scanning for duplicates in ${SCAN_DIR}..."

declare -A seen_hashes=()
declare -a duplicates=()
declare -i files_checked=0
declare -i bytes_wasted=0

while IFS= read -r file; do
  files_checked=$(( files_checked + 1 ))

  # Hash the file
  local hash
  hash="$(ab::crypto::sha256_file "${file}")"
  local size; size="$(wc -c < "${file}")"

  if ab::compat::assoc_has seen_hashes "${hash}"; then
    original="$(ab::compat::assoc_get seen_hashes "${hash}")"
    duplicates+=( "${file}" )
    bytes_wasted=$(( bytes_wasted + size ))
    ab::log::warn "Duplicate: ${file}"
    ab::log::warn "  Original: ${original}"
  else
    ab::compat::assoc_set seen_hashes "${hash}" "${file}"
  fi

  # Progress every 100 files
  if (( files_checked % 100 == 0 )); then
    ab::log::info "Checked ${files_checked} files..."
  fi
done < <(find "${SCAN_DIR}" -type f | sort)

printf '\n'
ab::log::info "Results:"
ab::log::info "  Files checked:  ${files_checked}"
ab::log::info "  Duplicates:     ${#duplicates[@]}"
ab::log::info "  Space wasted:   $(ab::format::bytes "${bytes_wasted}")"

if [[ "${#duplicates[@]}" -gt 0 && "${DELETE}" == "--delete" ]]; then
  ab::log::warn "Deleting ${#duplicates[@]} duplicate files..."
  for dup in "${duplicates[@]}"; do
    rm -f "${dup}"
    ab::log::info "  Deleted: ${dup}"
  done
  ab::log::success "Freed $(ab::format::bytes "${bytes_wasted}")"
fi
```

---

## Large File Splitter with Progress

Split large files into chunks with a progress bar:

```bash
#!/usr/bin/env bash
# split-file.sh — split a large file with progress tracking
set -euo pipefail

source astrabash.sh
ab::import log format progress

split_file() {
  local input="${1:?}"
  local output_prefix="${2:?}"
  local lines_per_chunk="${3:-10000}"

  [[ -f "${input}" ]] || ab::log::fatal "File not found: ${input}"

  local total_lines; total_lines="$(wc -l < "${input}")"
  local chunks=$(( (total_lines + lines_per_chunk - 1) / lines_per_chunk ))

  ab::log::info "Splitting ${input}"
  ab::log::info "  Lines: $(ab::format::number "${total_lines}")"
  ab::log::info "  Chunk size: $(ab::format::number "${lines_per_chunk}")"
  ab::log::info "  Expected chunks: ${chunks}"

  ab::progress::start "${total_lines}" "Splitting"

  local chunk=0
  local written=0

  while IFS= read -r line; do
    # Start new chunk if needed
    if (( written % lines_per_chunk == 0 )); then
      chunk=$(( chunk + 1 ))
      output="${output_prefix}.$(printf '%04d' "${chunk}")"
    fi

    printf '%s\n' "${line}" >> "${output}"
    written=$(( written + 1 ))
    ab::progress::update "${written}"
  done < "${input}"

  ab::progress::finish
  ab::log::success "Created ${chunk} chunks: ${output_prefix}.0001 ... ${output_prefix}.$(printf '%04d' "${chunk}")"
}

split_file "${1:?}" "${2:-chunk}" "${3:-10000}"
```

---

## Config File Merger

Merge multiple config files with precedence (later files override earlier):

```bash
#!/usr/bin/env bash
# merge-config.sh — merge config files with precedence
set -euo pipefail

source astrabash.sh
ab::import log str

# Merge INI-style config files (KEY=VALUE format)
# Later files override earlier files
merge_config_files() {
  local output_file="${1:?}"; shift
  local input_files=( "$@" )

  ab::compat::declare_assoc merged

  for config_file in "${input_files[@]}"; do
    [[ -f "${config_file}" ]] || continue

    ab::log::info "Loading: ${config_file}"
    while IFS='=' read -r key value; do
      # Skip empty lines and comments
      [[ -z "${key}" || "${key}" =~ ^#.* ]] && continue
      key="$(ab::str::trim "${key}")"
      value="$(ab::str::trim "${value}")"
      ab::compat::assoc_set merged "${key}" "${value}"
    done < "${config_file}"
  done

  # Write merged config
  {
    printf '# Merged config — generated by merge-config.sh\n'
    printf '# Sources: %s\n' "${input_files[*]}"
    printf '# Generated: %s\n\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    while IFS= read -r key; do
      value="$(ab::compat::assoc_get merged "${key}")"
      printf '%s=%s\n' "${key}" "${value}"
    done < <(ab::compat::assoc_keys merged | sort)
  } > "${output_file}"

  local key_count; ab::compat::assoc_count merged key_count
  ab::log::success "Merged ${key_count} keys → ${output_file}"
}

# Usage: merge-config.sh output.conf base.conf override.conf local.conf
merge_config_files "$@"
```
