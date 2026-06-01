# ansi — ANSI Escape Codes

The `ansi` module provides low-level ANSI/VT100 terminal escape code generation for cursor control, screen management, and terminal capabilities.

```bash
ab::import ansi
```

> **Note:** For high-level text coloring, use the [color module](color.md). This module is for advanced terminal control.

---

## Colors & Styles

### `ab::ansi::color FOREGROUND [BACKGROUND]`

Generate an ANSI color code. Colors: `black`, `red`, `green`, `yellow`, `blue`, `magenta`, `cyan`, `white`, `bright_*` variants, `default`.

```bash
ab::ansi::color red                  # → \e[31m
ab::ansi::color white blue           # → \e[37;44m  (white on blue)
ab::ansi::color bright_green         # → \e[92m
```

### `ab::ansi::style STYLES...`

Generate text style codes. Styles: `bold`, `dim`, `italic`, `underline`, `blink`, `reverse`, `strikethrough`.

```bash
ab::ansi::style bold underline   # → \e[1;4m
```

### `ab::ansi::reset`

Print the full reset sequence `\e[0m`.

### `ab::ansi::wrap TEXT CODES...`

Wrap text in ANSI codes with automatic reset.

```bash
ab::ansi::wrap "Hello" bold red   # → \e[1;31mHello\e[0m
```

---

## Cursor Control

### `ab::ansi::cursor_up [N]`

Move cursor up N lines (default: 1).

```bash
ab::ansi::cursor_up
ab::ansi::cursor_up 3
```

### `ab::ansi::cursor_down [N]`

Move cursor down N lines.

### `ab::ansi::cursor_right [N]`

Move cursor right N columns.

### `ab::ansi::cursor_left [N]`

Move cursor left N columns.

### `ab::ansi::cursor_to ROW COL`

Move cursor to absolute position.

```bash
ab::ansi::cursor_to 1 1   # top-left corner
```

### `ab::ansi::cursor_save`

Save cursor position.

### `ab::ansi::cursor_restore`

Restore previously saved cursor position.

### `ab::ansi::cursor_hide`

Hide the cursor.

### `ab::ansi::cursor_show`

Show the cursor.

### `ab::ansi::cursor_pos`

Print current cursor position as `ROW COL`.

```bash
read -r ROW COL <<< "$(ab::ansi::cursor_pos)"
```

---

## Screen Control

### `ab::ansi::clear_screen`

Clear the entire screen and move cursor to top-left.

### `ab::ansi::clear_line`

Clear the current line (cursor stays).

### `ab::ansi::clear_to_end_of_line`

Clear from cursor to end of line.

### `ab::ansi::clear_to_start_of_line`

Clear from start of line to cursor.

### `ab::ansi::scroll_up [N]`

Scroll screen up N lines.

### `ab::ansi::scroll_down [N]`

Scroll screen down N lines.

---

## Terminal Size

### `ab::ansi::cols`

Print terminal width in columns.

```bash
COLS="$(ab::ansi::cols)"
```

### `ab::ansi::rows`

Print terminal height in rows.

```bash
ROWS="$(ab::ansi::rows)"
```

### `ab::ansi::size`

Print terminal size as `ROWS COLS`.

```bash
read -r ROWS COLS <<< "$(ab::ansi::size)"
```

---

## Terminal Detection

### `ab::ansi::is_tty`

Exit 0 if stdout is a terminal.

```bash
ab::ansi::is_tty || ab::log::info "Redirected — no ANSI output"
```

### `ab::ansi::supports_color`

Exit 0 if terminal supports colors.

### `ab::ansi::color_depth`

Print color depth: `1` (mono), `8` (basic), `256`, or `16777216` (truecolor).

```bash
DEPTH="$(ab::ansi::color_depth)"
```

---

## Building Progress UIs

```bash
# Update a line in-place (progress bar)
draw_progress() {
  local pct="$1" label="$2"
  local filled=$(( pct / 2 ))    # 50 max chars = 100%
  local empty=$(( 50 - filled ))
  local bar
  bar="$(printf '%0.s█' $(seq 1 "${filled}"))"
  bar+="$(printf '%0.s░' $(seq 1 "${empty}"))"

  # Move to column 1 and redraw
  printf '\r%s [%s] %3d%%' "${label}" "${bar}" "${pct}"
}

for i in $(seq 0 5 100); do
  draw_progress "${i}" "Processing"
  sleep 0.1
done
printf '\n'
```

---

## Raw Escape Codes

### `ab::ansi::esc`

Print `\e` (escape character).

### `ab::ansi::csi`

Print `\e[` (Control Sequence Introducer).

### `ab::ansi::raw SEQUENCE`

Print a raw escape sequence.

```bash
ab::ansi::raw "2J"   # → \e[2J  (clear screen)
ab::ansi::raw "?25l" # → \e[?25l  (hide cursor)
```

---

## See Also

- [color module](color.md) — high-level coloring API
- [fmt module](../index.md#fmt) — formatted terminal output
- [spinner module](spinner.md) — animated terminal spinners
