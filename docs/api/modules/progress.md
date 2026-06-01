# progress — Progress Bars

The `progress` module provides terminal progress bars, multi-bar displays, and step-based progress tracking.

```bash
ab::import progress
```

---

## Simple Progress Bar

### `ab::progress::bar CURRENT TOTAL [LABEL] [WIDTH]`

Print a progress bar. Default width: 40 columns.

```bash
ab::progress::bar 0  100 "Downloading"
ab::progress::bar 25 100 "Downloading"   # 25%
ab::progress::bar 50 100 "Downloading"   # 50%
ab::progress::bar 100 100 "Downloading"  # 100%
```

**Output:**
```
Downloading  [████████████░░░░░░░░░░░░░░░░░░░░░░░░░░░]  25%
```

### `ab::progress::bar_inline CURRENT TOTAL [LABEL] [WIDTH]`

Same as `bar` but uses `\r` to overwrite the same line (for loops).

```bash
for i in $(seq 0 100); do
  ab::progress::bar_inline "${i}" 100 "Processing" 40
  sleep 0.05
done
printf '\n'
```

---

## Progress Tracker

### `ab::progress::init LABEL TOTAL`

Initialize a named progress tracker.

```bash
ab::progress::init "upload" 50   # 50 files to upload
```

### `ab::progress::increment [NAME] [AMOUNT] [LABEL]`

Increment progress counter.

```bash
for file in "${FILES[@]}"; do
  upload_file "${file}"
  ab::progress::increment "upload" 1 "Uploading: $(basename "${file}")"
done
```

### `ab::progress::set [NAME] VALUE`

Set progress to an absolute value.

```bash
ab::progress::set "upload" 25
```

### `ab::progress::finish [NAME]`

Mark as complete.

```bash
ab::progress::finish "upload"
```

---

## Step Progress

### `ab::progress::steps_init STEPS...`

Initialize a step-based progress tracker.

```bash
ab::progress::steps_init \
  "validate" \
  "build" \
  "test" \
  "package" \
  "deploy"
```

### `ab::progress::step_start NAME`

Mark step as in progress.

```bash
ab::progress::step_start "build"
make build
ab::progress::step_done "build"
```

### `ab::progress::step_done NAME`

Mark step as complete.

### `ab::progress::step_fail NAME [MESSAGE]`

Mark step as failed.

```bash
if ! run_tests; then
  ab::progress::step_fail "test" "2 tests failed"
  exit 1
fi
```

---

## Multi-Bar Display

```bash
# Track multiple operations simultaneously
ab::progress::multi_init "downloads" "uploads" "processing"

ab::progress::multi_set "downloads" 0  100 "Downloading files"
ab::progress::multi_set "uploads"   0  50  "Uploading results"
ab::progress::multi_set "processing" 0 200 "Processing records"

# Update all in a loop
while [[ "${ALL_DONE}" != "1" ]]; do
  ab::progress::multi_refresh
  # ... update counters ...
  sleep 0.1
done
```

---

## Styles

| Style | Look |
|---|---|
| `block` (default) | `[████████░░░░░░░░░░]` |
| `hash` | `[########--------]` |
| `dot` | `[........        ]` |
| `line` | `[━━━━━━━━────────]` |
| `ascii` | `[XXXXXXXX        ]` |
| `slim` | `▓▓▓▓▓▓░░░░░░░░░░` |

```bash
ab::progress::set_style hash
ab::progress::bar 50 100
```

---

## Color Configuration

```bash
ab::progress::set_color fill bright_green
ab::progress::set_color empty dim
ab::progress::set_color border blue
```

---

## Production Example: Batch File Processor

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import progress log time

FILES=(/data/*.csv)
TOTAL="${#FILES[@]}"

ab::progress::init "proc" "${TOTAL}"
ab::log::info "Processing ${TOTAL} files..."

START="$(ab::time::now_ms)"
ERRORS=0

for i in "${!FILES[@]}"; do
  file="${FILES[${i}]}"
  NAME="$(basename "${file}")"

  ab::progress::increment "proc" 1 "${NAME}"

  if ! process_file "${file}" 2>/dev/null; then
    ERRORS=$(( ERRORS + 1 ))
  fi
done

ab::progress::finish "proc"
ELAPSED="$(ab::time::format_duration_ms "$(( $(ab::time::now_ms) - START ))")"

echo ""
ab::log::info "Processed: $(( TOTAL - ERRORS ))/${TOTAL} files in ${ELAPSED}"
[[ "${ERRORS}" -gt 0 ]] && ab::log::warn "Errors: ${ERRORS}"
```

---

## See Also

- [spinner module](spinner.md) — animated spinners for indeterminate progress
- [format module](../index.md#format) — `format::percent`, `format::duration_ms`
- [task module](../index.md#task) — parallel task execution with progress
