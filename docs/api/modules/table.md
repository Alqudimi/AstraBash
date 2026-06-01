# table — Terminal Tables

The `table` module renders formatted, aligned ASCII/Unicode tables to the terminal.

```bash
ab::import table
```

---

## Quick Usage

### `ab::table::print [OPTIONS] HEADERS... -- ROWS...`

Print a formatted table. Columns are separated by the `--` sentinel.

```bash
ab::table::print \
  "Name" "Age" "City" "Status" \
  -- \
  "Alice"  "30" "New York"  "Active" \
  "Bob"    "25" "London"    "Inactive" \
  "Carol"  "35" "Tokyo"     "Active"
```

**Output:**
```
┌───────┬─────┬──────────┬──────────┐
│ Name  │ Age │ City     │ Status   │
├───────┼─────┼──────────┼──────────┤
│ Alice │ 30  │ New York │ Active   │
│ Bob   │ 25  │ London   │ Inactive │
│ Carol │ 35  │ Tokyo    │ Active   │
└───────┴─────┴──────────┴──────────┘
```

---

## Table Builder API

### `ab::table::new`

Create a new table. Prints the table ID.

```bash
T="$(ab::table::new)"
```

### `ab::table::add_header TABLE_ID HEADERS...`

Add column headers.

```bash
ab::table::add_header "${T}" "Service" "Status" "Latency" "Uptime"
```

### `ab::table::add_row TABLE_ID VALUES...`

Add a data row.

```bash
ab::table::add_row "${T}" "api-gateway"  "UP"   "12ms"  "99.99%"
ab::table::add_row "${T}" "auth-service" "UP"   "8ms"   "99.95%"
ab::table::add_row "${T}" "data-pipeline" "DOWN" "—"     "94.20%"
```

### `ab::table::render TABLE_ID`

Print the formatted table to stdout.

```bash
ab::table::render "${T}"
```

### `ab::table::clear TABLE_ID`

Remove all rows from the table.

---

## Style Configuration

### `ab::table::set_style STYLE`

Set the table border style.

| Style | Borders | Description |
|---|---|---|
| `unicode` (default) | `┌┐└┘├┤┬┴┼─│` | Unicode box-drawing characters |
| `ascii` | `+-\|` | Pure ASCII for compatibility |
| `double` | `╔╗╚╝╠╣╦╩╬═║` | Double-line Unicode |
| `none` | (none) | No borders |
| `simple` | `─` header only | Minimalist |
| `markdown` | `\| - \|` | GitHub Markdown compatible |

```bash
ab::table::set_style ascii
ab::table::print "A" "B" -- "1" "2"
# Output:
# +---+---+
# | A | B |
# +---+---+
# | 1 | 2 |
# +---+---+
```

---

## Column Configuration

### `ab::table::set_align COL_INDEX ALIGNMENT`

Set column alignment: `left` (default), `right`, `center`.

```bash
ab::table::set_align 2 right    # right-align column 2 (0-indexed)
ab::table::set_align 3 center   # center column 3
```

### `ab::table::set_width COL_INDEX WIDTH`

Force a specific column width.

```bash
ab::table::set_width 0 20   # column 0 must be exactly 20 chars
```

### `ab::table::set_max_width COL_INDEX WIDTH`

Truncate column content at WIDTH characters.

```bash
ab::table::set_max_width 1 30   # truncate column 1 at 30 chars
```

---

## Sorting

### `ab::table::sort_by COL_INDEX [asc|desc]`

Sort rows by a column.

```bash
ab::table::sort_by 1      # sort by column 1, ascending
ab::table::sort_by 2 desc # sort by column 2, descending
```

---

## CSV/JSON Output

### `ab::table::to_csv TABLE_ID`

Output table data as CSV.

```bash
ab::table::to_csv "${T}" > report.csv
```

### `ab::table::to_json TABLE_ID`

Output table data as JSON array of objects.

```bash
ab::table::to_json "${T}" | ab::json::pretty
```

---

## Production Example: Service Dashboard

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import table net log time color

SERVICES=(
  "api-gateway:api.internal:8080"
  "auth-service:auth.internal:8081"
  "data-service:data.internal:8082"
  "cache:redis.internal:6379"
  "queue:rabbit.internal:5672"
)

T="$(ab::table::new)"
ab::table::add_header "${T}" "Service" "Host" "Status" "Latency" "Last Check"
ab::table::set_align "${T}" 2 center
ab::table::set_align "${T}" 3 right

for entry in "${SERVICES[@]}"; do
  IFS=':' read -r name host port <<< "${entry}"

  if ab::net::is_reachable "${host}" "${port}" 2; then
    STATUS="$(ab::color::bold_green " UP ")"
    LATENCY="$(ab::net::latency "${host}")ms"
  else
    STATUS="$(ab::color::bold_red "DOWN")"
    LATENCY="—"
  fi

  LAST_CHECK="$(ab::time::date "%H:%M:%S")"
  ab::table::add_row "${T}" "${name}" "${host}:${port}" "${STATUS}" "${LATENCY}" "${LAST_CHECK}"
done

ab::table::set_style unicode
ab::table::render "${T}"
```

---

## See Also

- [format module](../index.md#format) — `format::table` for simple inline tables
- [color module](color.md) — colored table content
- [json module](json.md) — JSON output from table data
