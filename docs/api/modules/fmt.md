# fmt — String Formatting

The `fmt` module provides `printf`-style string formatting, template interpolation, and output utilities.

```bash
ab::import fmt
```

---

## Formatted Output

### `ab::fmt::printf FORMAT [ARGS...]`

Safe `printf` wrapper — never fails on unknown format specifiers.

```bash
ab::fmt::printf "Hello, %s!" "World"          # → Hello, World!
ab::fmt::printf "Pi is %.2f" 3.14159          # → Pi is 3.14
ab::fmt::printf "%05d" 42                     # → 00042
ab::fmt::printf "%-20s %s" "Name:" "Alice"    # → Name:                Alice
```

### `ab::fmt::sprintf VAR FORMAT [ARGS...]`

Format into a variable (no subshell).

```bash
ab::fmt::sprintf MSG "Hello, %s! You have %d messages." "Alice" 5
echo "${MSG}"   # → Hello, Alice! You have 5 messages.
```

### `ab::fmt::println FORMAT [ARGS...]`

Like `printf` but appends a newline.

---

## String Interpolation

### `ab::fmt::interpolate TEMPLATE [VAR=VALUE...]`

Interpolate `{{VARIABLE}}` placeholders.

```bash
TEMPLATE="Hello, {{NAME}}! Your order {{ID}} is {{STATUS}}."
ab::fmt::interpolate "${TEMPLATE}" \
  NAME="Alice" \
  ID="ORD-4892" \
  STATUS="shipped"
# → Hello, Alice! Your order ORD-4892 is shipped.
```

### `ab::fmt::interpolate_env TEMPLATE`

Interpolate using current environment variables.

```bash
export USER="alice"
export HOME="/home/alice"
ab::fmt::interpolate_env "User: {{USER}} at {{HOME}}"
# → User: alice at /home/alice
```

---

## Number Formatting

### `ab::fmt::int N`

Format as integer (strip decimals).

```bash
ab::fmt::int 3.14    # → 3
ab::fmt::int 99.9    # → 99
```

### `ab::fmt::float N [DECIMALS]`

Format as float with N decimal places (default: 2).

```bash
ab::fmt::float 3.14159       # → 3.14
ab::fmt::float 3.14159 4     # → 3.1416
ab::fmt::float 100           # → 100.00
```

### `ab::fmt::hex N`

Format integer as hexadecimal.

```bash
ab::fmt::hex 255     # → ff
ab::fmt::hex 255     # with prefix: → 0xff
```

### `ab::fmt::oct N`

Format integer as octal.

### `ab::fmt::bin N`

Format integer as binary.

```bash
ab::fmt::bin 42   # → 101010
```

---

## Alignment and Width

### `ab::fmt::ljust STRING WIDTH [FILL]`

Left-justify (right-pad) to WIDTH.

```bash
ab::fmt::ljust "hello" 10     # → "hello     "
ab::fmt::fmt::ljust "hello" 10 "." # → "hello....."
```

### `ab::fmt::rjust STRING WIDTH [FILL]`

Right-justify (left-pad) to WIDTH.

```bash
ab::fmt::rjust "42" 8      # → "      42"
ab::fmt::rjust "42" 8 "0"  # → "00000042"
```

### `ab::fmt::center STRING WIDTH [FILL]`

Center STRING in WIDTH.

```bash
ab::fmt::center "hello" 11   # → "   hello   "
```

---

## Multi-Line Formatting

### `ab::fmt::wrap TEXT WIDTH`

Wrap TEXT at WIDTH characters, respecting word boundaries.

```bash
ab::fmt::wrap "This is a long sentence that needs to be wrapped at a specific column width." 40
# → This is a long sentence that needs to
# → be wrapped at a specific column width.
```

### `ab::fmt::indent TEXT N [CHAR]`

Indent each line of TEXT by N characters.

```bash
ab::fmt::indent "line one\nline two" 4
# →     line one
# →     line two
```

---

## Production Example: Notification Formatter

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import fmt log

format_alert() {
  local level="$1" service="$2" message="$3" ts="$4"
  ab::fmt::printf "[%s] %-12s %-30s %s" \
    "${level}" "${service}" "${message}" "${ts}"
}

format_alert "CRIT" "api-gateway"   "Connection timeout"     "14:22:01"
format_alert "WARN" "auth-service"  "High latency: 850ms"    "14:22:05"
format_alert "INFO" "data-pipeline" "Batch complete (10K rows)" "14:22:10"
```

---

## See Also

- [str module](str.md) — string operations
- [format module](format.md) — bytes/duration/number human-readable formatting
- [template module](template.md) — file-based template rendering
