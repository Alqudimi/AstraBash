# format — Human-Readable Formatting

The `format` module converts raw data (bytes, durations, numbers) into human-readable strings for terminal output.

```bash
ab::import format
```

---

## Bytes

### `ab::format::bytes N`

Format bytes as human-readable size.

```bash
ab::format::bytes 0           # → "0 B"
ab::format::bytes 1023        # → "1023 B"
ab::format::bytes 1024        # → "1.0 KB"
ab::format::bytes 1048576     # → "1.0 MB"
ab::format::bytes 1073741824  # → "1.0 GB"
ab::format::bytes 3500000000  # → "3.3 GB"
```

### `ab::format::bytes_si N`

Use SI (decimal) prefixes: KB=1000, MB=1000000.

```bash
ab::format::bytes_si 1000     # → "1.0 KB"
ab::format::bytes_si 1000000  # → "1.0 MB"
```

---

## Durations

### `ab::format::duration_s SECONDS`

Format seconds as human-readable duration.

```bash
ab::format::duration_s 0      # → "0s"
ab::format::duration_s 45     # → "45s"
ab::format::duration_s 90     # → "1m 30s"
ab::format::duration_s 3661   # → "1h 1m 1s"
ab::format::duration_s 86400  # → "1d 0h 0m 0s"
```

### `ab::format::duration_ms MS`

Format milliseconds as human-readable duration.

```bash
ab::format::duration_ms 45      # → "45ms"
ab::format::duration_ms 1200    # → "1.2s"
ab::format::duration_ms 90000   # → "1m 30s"
```

### `ab::format::duration_since EPOCH_SECONDS`

Format duration from a past epoch timestamp to now.

```bash
START="$(date +%s)"
sleep 3
ab::format::duration_since "${START}"  # → "3s"
```

---

## Numbers

### `ab::format::number N`

Format a number with thousands separators.

```bash
ab::format::number 1000      # → "1,000"
ab::format::number 1234567   # → "1,234,567"
ab::format::number 0         # → "0"
```

### `ab::format::number_sep N [SEP]`

Use a custom separator.

```bash
ab::format::number_sep 1234567 "."   # → "1.234.567"
ab::format::number_sep 1234567 " "   # → "1 234 567"
```

### `ab::format::percent PART TOTAL [DECIMALS]`

Calculate and format a percentage.

```bash
ab::format::percent 25 100    # → "25"
ab::format::percent 1 3 1     # → "33.3"
ab::format::percent 0 0       # → "0"  (safe divide-by-zero)
```

---

## Text Layout

### `ab::format::truncate STRING LENGTH [SUFFIX]`

Truncate STRING to LENGTH chars, adding SUFFIX (default: `…`).

```bash
ab::format::truncate "Hello World, this is long" 12        # → "Hello World…"
ab::format::truncate "Hello World, this is long" 12 "..."  # → "Hello Wor..."
```

### `ab::format::pad_right STRING LENGTH [CHAR]`

Right-pad to LENGTH with CHAR (default: space).

```bash
ab::format::pad_right "Name" 20       # → "Name                "
ab::format::pad_right "=="    20 "="  # → "===================="
```

### `ab::format::pad_left STRING LENGTH [CHAR]`

Left-pad (right-align) to LENGTH.

```bash
ab::format::pad_left "42" 6       # → "    42"
ab::format::pad_left "42" 6 "0"  # → "000042"
```

### `ab::format::pad_center STRING LENGTH [CHAR]`

Center STRING in LENGTH.

```bash
ab::format::pad_center "Title" 20  # → "       Title        "
```

---

## Tables

### `ab::format::table HEADERS... -- ROWS...`

Render a simple aligned table.

```bash
ab::format::table "Name" "Size" "Date" -- \
  "file.txt"  "12.3 KB" "2026-05-01" \
  "image.png" "4.5 MB"  "2026-05-15" \
  "data.csv"  "987 KB"  "2026-05-30"
```

**Output:**
```
Name       Size      Date
─────────  ────────  ──────────
file.txt   12.3 KB   2026-05-01
image.png  4.5 MB    2026-05-15
data.csv   987 KB    2026-05-30
```

---

## Structured Text

### `ab::format::banner TEXT`

Print a bold banner line.

```bash
ab::format::banner "Deployment Complete"
# → ╔══════════════════════════╗
# → ║  Deployment Complete    ║
# → ╚══════════════════════════╝
```

### `ab::format::hr [CHAR] [WIDTH]`

Print a horizontal rule.

```bash
ab::format::hr          # → ────────────────────────────────────────
ab::format::hr "="      # → ========================================
ab::format::hr "─" 20   # → ────────────────────
```

### `ab::format::list ITEMS...`

Print a bulleted list.

```bash
ab::format::list "First item" "Second item" "Third item"
# → • First item
# → • Second item
# → • Third item
```

---

## CSV/TSV Output

### `ab::format::csv_row FIELDS...`

Output a properly-escaped CSV row.

```bash
ab::format::csv_row "Alice" "30" "New York" "Senior, Dev"
# → Alice,30,New York,"Senior, Dev"
```

### `ab::format::tsv_row FIELDS...`

Output a tab-separated row.

---

## JSON Helpers

### `ab::format::json_str VALUE`

Escape a value for use in JSON string context.

```bash
ab::format::json_str 'say "hello"'  # → say \"hello\"
```

---

## Production Example: Progress Report

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import format log time

START_TIME="$(date +%s)"

# ... do work ...
FILES_PROCESSED=12847
BYTES_PROCESSED=49283748
ERRORS=3
WARNINGS=27

ELAPSED="$(( $(date +%s) - START_TIME ))"

ab::format::banner "Processing Report"
ab::format::table "Metric" "Value" -- \
  "Files processed"   "$(ab::format::number "${FILES_PROCESSED}")" \
  "Data processed"    "$(ab::format::bytes "${BYTES_PROCESSED}")" \
  "Errors"            "${ERRORS}" \
  "Warnings"          "${WARNINGS}" \
  "Total time"        "$(ab::format::duration_s "${ELAPSED}")" \
  "Throughput"        "$(ab::format::number "$(( FILES_PROCESSED / ELAPSED ))")/s"

ab::format::hr
[[ "${ERRORS}" -eq 0 ]] && \
  ab::log::success "All clean!" || \
  ab::log::warn "${ERRORS} errors encountered"
```

---

## See Also

- [color module](color.md) — colored formatted output
- [table module](table.md) — feature-rich table rendering
- [math module](math.md) — arithmetic for formatting inputs
