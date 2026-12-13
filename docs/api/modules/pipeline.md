# pipeline — Data Pipelines

The `pipeline` module provides function composition and data pipeline patterns for processing streams of data through multiple transformation stages.

```bash
ab::import pipeline
```

---

## Building Pipelines

### `ab::pipeline::create NAME`

Create a named pipeline.

```bash
ab::pipeline::create "etl"
```

### `ab::pipeline::add NAME STAGE_FUNCTION`

Add a processing stage. Stages receive data on stdin, produce output on stdout.

```bash
normalize_line() {
  while IFS= read -r line; do
    ab::str::lower "${line}"
  done
}

filter_empty() {
  while IFS= read -r line; do
    [[ -n "$(ab::str::trim "${line}")" ]] && printf '%s\n' "${line}"
  done
}

add_prefix() {
  local prefix="${PIPELINE_PREFIX:-[processed]}"
  while IFS= read -r line; do
    printf '%s %s\n' "${prefix}" "${line}"
  done
}

ab::pipeline::add "etl" normalize_line
ab::pipeline::add "etl" filter_empty
ab::pipeline::add "etl" add_prefix
```

### `ab::pipeline::run NAME INPUT`

Run input through all pipeline stages.

```bash
RESULT="$(echo "  Hello World  
  
  Second Line  " | ab::pipeline::run "etl")"
# → [processed] hello world
# → [processed] second line
```

### `ab::pipeline::run_file NAME FILE`

Process a file through the pipeline.

```bash
ab::pipeline::run_file "etl" /data/input.txt > /data/output.txt
```

---

## Composing Functions

### `ab::pipeline::compose FUNCTIONS...`

Create a composed function from multiple transforms.

```bash
# Create a composed transform
ab::pipeline::compose normalize_line filter_empty add_prefix

# The composed function works like a normal function
echo "  Raw Input  " | ab::pipeline::composed
```

### `ab::pipeline::pipe DATA FUNCTIONS...`

Pipe DATA through a series of functions inline.

```bash
RESULT="$(ab::pipeline::pipe "  HELLO WORLD  " \
  ab::str::trim \
  ab::str::lower \
  "ab::str::replace_all ' ' '-'")"
# → hello-world
```

---

## Parallel Pipeline

### `ab::pipeline::run_parallel NAME INPUT_FILE N_WORKERS OUTPUT_FILE`

Process lines from INPUT_FILE in parallel with N_WORKERS, write to OUTPUT_FILE.

```bash
ab::pipeline::run_parallel "etl" /data/large-file.txt 8 /data/processed.txt
```

---

## Stage Configuration

### `ab::pipeline::set_env NAME KEY VALUE`

Set an environment variable available to all stages.

```bash
ab::pipeline::set_env "etl" "PIPELINE_PREFIX" "[2026-05-31]"
```

### `ab::pipeline::on_error NAME HANDLER`

Set an error handler for the pipeline.

```bash
log_error() {
  local stage="$1" line="$2" error="$3"
  ab::log::error "Pipeline error in ${stage}: ${error} (input: ${line})"
}
ab::pipeline::on_error "etl" log_error
```

---

## Production Example: Log Processing Pipeline

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import pipeline log time format

ab::pipeline::create "log-processor"

# Stage 1: Parse log level and timestamp
parse_log_line() {
  while IFS= read -r line; do
    if [[ "${line}" =~ \[([A-Z]+)\]\ ([0-9T:Z-]+)\ (.*) ]]; then
      printf 'LEVEL=%s TS=%s MSG=%s\n' \
        "${BASH_REMATCH[1]}" \
        "${BASH_REMATCH[2]}" \
        "${BASH_REMATCH[3]}"
    fi
  done
}

# Stage 2: Filter to errors only
filter_errors() {
  while IFS= read -r line; do
    [[ "${line}" =~ LEVEL=ERROR ]] && printf '%s\n' "${line}"
  done
}

# Stage 3: Extract message
extract_message() {
  while IFS= read -r line; do
    if [[ "${line}" =~ MSG=(.+)$ ]]; then
      printf '%s\n' "${BASH_REMATCH[1]}"
    fi
  done
}

ab::pipeline::add "log-processor" parse_log_line
ab::pipeline::add "log-processor" filter_errors
ab::pipeline::add "log-processor" extract_message

# Process today's logs
ab::log::info "── Error Analysis — $(ab::time::date) ──"
ERROR_COUNT=0

while IFS= read -r error_msg; do
  ERROR_COUNT=$(( ERROR_COUNT + 1 ))
  ab::log::error "  [${ERROR_COUNT}] ${error_msg}"
done < <(ab::pipeline::run_file "log-processor" /var/log/app.log)

ab::log::info "Total errors found: $(ab::format::number "${ERROR_COUNT}")"
```

---

## See Also

- [task module](task.md) — parallel execution stages
- [arr module](arr.md) — array map/filter/reduce
- [str module](str.md) — string transformation functions used in stages
