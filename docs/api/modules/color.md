# color — Terminal Colors

The `color` module provides ANSI terminal color and formatting primitives for building rich command-line interfaces.

```bash
ab::import color
```

---

## Text Colors

### `ab::color::red TEXT`
### `ab::color::green TEXT`
### `ab::color::yellow TEXT`
### `ab::color::blue TEXT`
### `ab::color::magenta TEXT`
### `ab::color::cyan TEXT`
### `ab::color::white TEXT`
### `ab::color::black TEXT`

Wrap text in the given foreground color.

```bash
ab::color::green "✔ Success"
ab::color::red   "✖ Error"
ab::color::yellow "⚠ Warning"
ab::color::cyan  "→ Info"
```

---

## Background Colors

### `ab::color::bg_red TEXT`
### `ab::color::bg_green TEXT`
### `ab::color::bg_yellow TEXT`
### `ab::color::bg_blue TEXT`
### `ab::color::bg_magenta TEXT`
### `ab::color::bg_cyan TEXT`
### `ab::color::bg_white TEXT`
### `ab::color::bg_black TEXT`

```bash
ab::color::bg_red "CRITICAL"
ab::color::bg_green " PASSED "
```

---

## Text Styles

### `ab::color::bold TEXT`

```bash
ab::color::bold "Important message"
```

### `ab::color::dim TEXT`

Dimmed/faded text.

### `ab::color::italic TEXT`

### `ab::color::underline TEXT`

### `ab::color::strikethrough TEXT`

### `ab::color::blink TEXT`

Blinking text (supported in most terminals).

### `ab::color::reverse TEXT`

Swap foreground and background.

---

## Combining Styles

### `ab::color::style TEXT [CODES...]`

Apply multiple ANSI codes.

```bash
ab::color::style "Error" red bold underline
```

### `ab::color::bold_red TEXT`
### `ab::color::bold_green TEXT`
### `ab::color::bold_yellow TEXT`
### `ab::color::bold_blue TEXT`

Convenience combinations.

```bash
ab::color::bold_red   "FATAL ERROR"
ab::color::bold_green "SUCCESS"
```

---

## 256-Color & True Color

### `ab::color::color256 N`

Print the foreground escape for a 256-color palette code (0–255). The
function emits the escape sequence only — print your text around it (or use
`ab::color::wrap`). `N` outside 0–255 is rejected with a `[color::color256]`
warning and rc=1 (2.3.23).

```bash
printf '%s%s%s' "$(ab::color::color256 208)" "Orange text" "$(ab::color::reset)"
printf '%s%s%s' "$(ab::color::color256 27)"  "Royal blue"  "$(ab::color::reset)"
```

### `ab::color::color256_bg N`

Same as `color256`, but for the background (48;5 escape). Same 0–255 gate.

### `ab::color::rgb R G B`

Print the truecolor (24-bit) foreground escape for the three channels, each
validated to 0–255 with a `[color::rgb] channel out of range` warning and
rc=1 otherwise (2.3.23). Print your text around the escape:

```bash
printf '%s%s%s' "$(ab::color::rgb 255 165 0)"   "Orange"        "$(ab::color::reset)"
printf '%s%s%s' "$(ab::color::rgb 100 200 100)" "Custom green"  "$(ab::color::reset)"
```

### `ab::color::rgb_bg R G B`

Truecolor background escape (48;2). Same validation contract as `rgb`.

### `ab::color::hex HEXCOLOR` / `ab::color::hex_bg HEXCOLOR`

Convert `#RRGGBB` (leading `#` optional) to the truecolor foreground /
background escape. Invalid input — anything that is not exactly six hex
digits — is rejected with a `[color::hex] invalid hex color` warning and
rc=1 instead of a hard arithmetic abort under `set -e` (2.3.23).

```bash
printf '%s%s%s' "$(ab::color::hex "#FF5500")"    "Brand orange" "$(ab::color::reset)"
printf '%s%s%s' "$(ab::color::hex_bg "#1E1E2E")" " dark bg "    "$(ab::color::reset)"
```

### `ab::color::gradient START_HEX END_HEX TEXT`

Paint TEXT with a per-character truecolor gradient from START_HEX to END_HEX
(six hex digits each; invalid values are rejected with rc=1, 2.3.23). When
color is disabled or the terminal lacks truecolor, TEXT is printed unmodified.

```bash
ab::color::gradient "#FF0000" "#0000FF" "red to blue"
```

---

## Reset

### `ab::color::reset`

Print the ANSI reset sequence.

### `ab::color::strip TEXT`

Remove all ANSI escape sequences from text.

```bash
CLEAN="$(ab::color::strip "$(ab::color::red "error message")")"
```

---

## Conditional Color

### `ab::color::if_tty COLORED_TEXT PLAIN_TEXT`

Print COLORED_TEXT if stdout is a TTY, otherwise PLAIN_TEXT.

```bash
STATUS="$(ab::color::if_tty "$(ab::color::green "OK")" "OK")"
```

### `ab::color::enabled`

Exit 0 if color output is enabled (TTY + not `NO_COLOR`).

```bash
if ab::color::enabled; then
  PREFIX="$(ab::color::cyan "[INFO]")"
else
  PREFIX="[INFO]"
fi
```

### `ab::color::disable`

Force-disable all color output.

```bash
ab::color::disable   # useful in CI pipelines
```

### `ab::color::enable`

Re-enable color output.

---

## Color Detection

### `ab::color::term_colors`

Print the number of colors the terminal supports.

```bash
COLORS="$(ab::color::term_colors)"
[[ "${COLORS}" -ge 256 ]] && ab::log::info "256-color support available"
```

### `ab::color::supports_truecolor`

Exit 0 if terminal supports 24-bit true color.

---

## Palette Reference

| Code | Color |
|---|---|
| `red` | Red |
| `green` | Green |
| `yellow` | Yellow |
| `blue` | Blue |
| `magenta` | Magenta/Purple |
| `cyan` | Cyan |
| `white` | White |
| `black` | Black |
| `bright_red` | Bright red |
| `bright_green` | Bright green |
| `bright_yellow` | Bright yellow |
| `bright_blue` | Bright blue |
| `bright_magenta` | Bright magenta |
| `bright_cyan` | Bright cyan |
| `bright_white` | Bright white |

---

## Example: Status Dashboard

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import color format log

print_status() {
  local name="$1" status="$2" latency="$3"

  case "${status}" in
    up)      INDICATOR="$(ab::color::bold_green "  UP  ")" ;;
    down)    INDICATOR="$(ab::color::bold_red   " DOWN ")" ;;
    degraded)INDICATOR="$(ab::color::bold_yellow "DEGRD ")" ;;
    *)       INDICATOR="$(ab::color::dim        " ??? ")" ;;
  esac

  printf '%s %-20s %s\n' "${INDICATOR}" "${name}" "${latency}"
}

printf '\n%s\n\n' "$(ab::color::bold "Service Status — $(date)")"
print_status "api-gateway"    "up"       "12ms"
print_status "auth-service"   "up"       "8ms"
print_status "data-pipeline"  "degraded" "450ms"
print_status "email-service"  "down"     "—"
printf '\n'
```

---

## See Also

- [ansi module](ansi.md) — low-level ANSI escape codes
- [fmt module](../index.md#fmt) — formatted terminal output
- [log module](../index.md#log) — colored log messages
