# ansi — Terminal Control & Color Sequences

**العربية | [Arabic](ansi.ar.md)**

The `ansi` module is the low-level terminal layer of AstraBash: cursor
movement, screen erasing, scrolling, text attributes, and named / 256-color /
truecolor codes, plus an escape-sequence **stripper** and terminal
**capability detection**. Every byte sequence documented below was captured
with `od -c` during verification — the tables show the exact bytes each
function emits.

```bash
ab::import ansi
```

> **Accuracy note (2026-12-16, AstraBash 2.3.20).** This page documents the
> **real** `ansi` API — all **30** exported functions, every example executed
> before publication (`scripts/verify_ansi_assert_docs.sh`, 114 assertions).
> The previous version of this page documented a fictional API
> (`ab::ansi::color`, `ab::ansi::style`, `ab::ansi::wrap`, `ab::ansi::esc`,
> `ab::ansi::csi`, `ab::ansi::raw`, `ab::ansi::is_tty`, `ab::ansi::cols`,
> `ab::ansi::rows`, `ab::ansi::size`, `ab::ansi::cursor_to`,
> `ab::ansi::clear_line`, `ab::ansi::clear_screen`,
> `ab::ansi::clear_to_end_of_line`, `ab::ansi::clear_to_start_of_line`) —
> none of those exist. See ["What does NOT exist"](#what-does-not-exist)
> and the [accuracy audit](../accuracy-audit.md).

> **How to read this page — two function families.** This is the single most
> important thing to understand about `ansi`:
>
> 1. **Emitter functions** (cursor movement, erase, scroll, save/restore,
>    hide/show) print the sequence **directly to stdout — but only when
>    stdout is a real terminal**. When stdout is a pipe or a file they print
>    nothing at all, so your redirected output never fills with garbage.
>    Set `AB_ANSI_FORCE=1` to force emission for tests and screenshots.
> 2. **Composer functions** (attributes, colors, `strip`,
>    `supports_color`, `color_depth`) **always work** — they return a string
>    through standard `printf`, designed for `$(...)` composition.
>
> ```
> # Non-TTY stdout (piped): emit function is silent, composer still returns bytes
> ab::ansi::cursor_up | wc -c     # → 0   (gated)
> ab::ansi::bold | wc -c          # → 4   (always: ESC [ 1 m)
> ```

---

## Quick start

A complete, copy-paste-runnable script:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # adjust to your checkout
ab::import ansi

# 1. Save cursor position, move, then restore it
ab::ansi::cursor_save
ab::ansi::cursor_pos 10 1
echo "Written at row 10 — the cursor came back below after restore"
ab::ansi::cursor_restore

# 2. Compose a styled message (composers always work, even in pipes)
banner="$(printf '%s%s%s' "$(ab::ansi::bold)" "$(ab::ansi::fg blue)" "Deploy OK" "$(ab::ansi::reset)")"
printf '%s\n' "$banner"

# 3. Redraw a progress line on the same row (emitters need a TTY or force)
export AB_ANSI_FORCE=1              # remove on a real terminal
for pct in 25 50 75 100; do
  printf '%s%s' "$(ab::ansi::erase_line)" "downloading … ${pct}%"
  sleep 0.2
done
printf '\n'
AB_ANSI_FORCE=0

# 4. Strip every escape sequence from a string (log sanitising)
dirty="$(printf '\033[31mred\033[0m plain')"
printf '%s\n' "$(ab::ansi::strip "$dirty")"   # → plain

# 5. Ask the terminal what it can do (non-TTY → 0 / rc 1)
if ab::ansi::supports_color; then
  echo "terminal color depth: $(ab::ansi::color_depth) colors"
else
  echo "no color support — output is clean ASCII"
fi
```

---

## TTY awareness and `AB_ANSI_FORCE`

| Situation | Emitter functions | Composer functions |
|---|---|---|
| stdout is a terminal | print the escape bytes | return the bytes |
| stdout is piped / redirected to a file | print **nothing** (0 bytes) | return the bytes |
| `AB_ANSI_FORCE=1` in the environment | print the escape bytes | return the bytes |

```bash
# Tests and CI have no TTY — force emission to assert on real bytes:
export AB_ANSI_FORCE=1
ab::ansi::cursor_up 3 | od -c        # → \033 [ 3 A
AB_ANSI_FORCE=0                      # or `unset` — both are safe (2.3.21+)
```

- `ab::ansi::supports_color` returns rc=1 on a non-TTY stdout, rc=0 on a TTY
  (unless `TERM=dumb`), rc=0 always under `AB_ANSI_FORCE=1`.
- `ab::ansi::color_depth` prints `0` on a non-TTY stdout, `8` (basic) on a
  plain TTY, `256` when `TERM` contains `256color`, and `16777216` when
  `COLORTERM` is `truecolor`/`24bit` or `TERM_PROGRAM` is
  `iTerm.app`/`Hyper`/`vscode`.

> **`unset AB_ANSI_FORCE` is safe** (as of 2.3.21). Every flag read inside
> the module uses `${AB_ANSI_FORCE:-0}`, so even under `set -u` — where an
> unset variable normally aborts the script — the functions keep answering
> instead of dying with "AB_ANSI_FORCE: unbound variable". Resetting to a
> plain `AB_ANSI_FORCE=0` is equivalent; re-exporting `AB_ANSI_FORCE=1`
> afterwards re-enables forced emission. Verify both in one child shell:
>
> ```shell
> set -u
> unset AB_ANSI_FORCE
> ab::ansi::color_depth        # → 0 (clean non-TTY answer, no crash)
> ab::ansi::supports_color; echo "rc=$?"   # → rc=1 (no color), no abort
> export AB_ANSI_FORCE=1
> ab::ansi::cursor_up 3 | od -c            # → real ESC bytes again
> ```
>
> Regression coverage: `tests/modules/test_ansi.sh` (unset-safety section,
> byte-checked).

---

## Core API

### Cursor movement

All movement functions take an optional count, default `1`. Sequence layout:
`ESC [ <count> <letter>`.

| Function | Emits | Meaning |
|---|---|---|
| `ab::ansi::cursor_up [N]` | `ESC[N A` | move up N rows |
| `ab::ansi::cursor_down [N]` | `ESC[N B` | move down N rows |
| `ab::ansi::cursor_right [N]` | `ESC[N C` | move right N columns |
| `ab::ansi::cursor_left [N]` | `ESC[N D` | move left N columns |
| `ab::ansi::cursor_pos [ROW] [COL]` | `ESC[ROW;COL H` | jump to absolute position (1-indexed) |
| `ab::ansi::cursor_save` | `ESC[s` | remember current position |
| `ab::ansi::cursor_restore` | `ESC[u` | return to remembered position |

Verified bytes (with `AB_ANSI_FORCE=1`):

```bash
ab::ansi::cursor_up       # → ESC[1A   (default N=1)
ab::ansi::cursor_up 3     # → ESC[3A
ab::ansi::cursor_down 2   # → ESC[2B
ab::ansi::cursor_right    # → ESC[1C
ab::ansi::cursor_left 4   # → ESC[4D
ab::ansi::cursor_pos 10 20    # → ESC[10;20H
ab::ansi::cursor_pos          # → ESC[1;1H  (defaults row=1 col=1)
ab::ansi::cursor_save         # → ESC[s
ab::ansi::cursor_restore      # → ESC[u
```

### Cursor visibility

```bash
ab::ansi::cursor_hide    # → ESC[?25l   hide the cursor (spinners, menus)
ab::ansi::cursor_show    # → ESC[?25h   bring it back — ALWAYS pair with hide
```

```bash
# Complete pattern for a spinner-like region:
ab::ansi::cursor_hide
# … do work, draw with cursor_up / erase_line …
ab::ansi::cursor_show
```

### Erasing

| Function | Emits | Meaning |
|---|---|---|
| `ab::ansi::erase_line` | `ESC[2K` + CR | wipe the whole line **and** return the cursor to column 1 |
| `ab::ansi::erase_to_eol` | `ESC[K` | wipe from cursor to end of line |
| `ab::ansi::erase_screen` | `ESC[2J` + `ESC[H` | wipe the screen and home the cursor |

```bash
ab::ansi::erase_line       # → ESC[2K\r
ab::ansi::erase_to_eol     # → ESC[K
ab::ansi::erase_screen     # → ESC[2JESC[H
```

> `erase_line` includes the carriage return (`\r`), so
> `printf '%s%s' "$(ab::ansi::erase_line)" "new text"` overwrites the line
> from column 1 — the standard progress-redraw pattern.

### Scrolling

```bash
ab::ansi::scroll_up 2     # → ESC[2S   scroll the visible buffer up N lines
ab::ansi::scroll_down     # → ESC[1T   scroll down (default N=1)
```

### Text attributes (composer family)

Every attribute function prints its SGR code; they are **not** TTY-gated.
There is exactly one function per attribute — no multi-attribute `style`.

| Function | Emits |
|---|---|
| `ab::ansi::reset` | `ESC[0m` |
| `ab::ansi::bold` | `ESC[1m` |
| `ab::ansi::dim` | `ESC[2m` |
| `ab::ansi::italic` | `ESC[3m` |
| `ab::ansi::underline` | `ESC[4m` |
| `ab::ansi::blink` | `ESC[5m` |
| `ab::ansi::inverse` | `ESC[7m` |

```bash
# Compose attribute + color + text + reset — the canonical pattern:
printf '%s%s%s\n' "$(ab::ansi::bold)" "Headline" "$(ab::ansi::reset)"
printf '%s%s%s%s%s\n' \
  "$(ab::ansi::underline)" "$(ab::ansi::fg red)" "urgent" "$(ab::ansi::reset)"
```

### Named colors — `ab::ansi::fg NAME` / `ab::ansi::bg NAME`

Both take a color **name** (lowercase or UPPERCASE — lookup is
case-insensitive via `${color,,}`), default `default`, and print the SGR
sequence. Unknown names fall back to the default code (39 fg / 49 bg) —
they do **not** error.

| Name | fg code | bg code | | Bright name | fg | bg |
|---|---|---|---|---|---|---|
| `black` | 30 | 40 | | `bright_black` | 90 | 100 |
| `red` | 31 | 41 | | `bright_red` | 91 | 101 |
| `green` | 32 | 42 | | `bright_green` | 92 | 102 |
| `yellow` | 33 | 43 | | `bright_yellow` | 93 | 103 |
| `blue` | 34 | 44 | | `bright_blue` | 94 | 104 |
| `magenta` | 35 | 45 | | `bright_magenta` | 95 | 105 |
| `cyan` | 36 | 46 | | `bright_cyan` | 96 | 106 |
| `white` | 37 | 47 | | `bright_white` | 97 | 107 |
| `default` | 39 | 49 | | | | |

Verified bytes:

```bash
ab::ansi::fg red            # → ESC[31m
ab::ansi::bg yellow         # → ESC[43m
ab::ansi::fg bright_blue    # → ESC[94m
ab::ansi::bg bright_white   # → ESC[107m
ab::ansi::fg MAGENTA        # → ESC[35m   (case-insensitive)
ab::ansi::fg                # → ESC[39m   (no arg = default)
ab::ansi::fg nosuchcolor    # → ESC[39m   (unknown = default, no error)
ab::ansi::bg                # → ESC[49m
```

### 256-color palette — `ab::ansi::fg256 N` / `ab::ansi::bg256 N`

```bash
ab::ansi::fg256 208     # → ESC[38;5;208m   (orange from the xterm palette)
ab::ansi::fg256         # → ESC[38;5;15m    (default 15 = bright white)
ab::ansi::bg256 17      # → ESC[48;5;17m
ab::ansi::bg256         # → ESC[48;5;0m     (default 0 = black)
```

Palette cheat sheet: `0–7` standard colors, `8–15` bright, `16–231` 6×6×6
RGB cube, `232–255` grayscale ramp.

### Truecolor — `ab::ansi::fg_rgb R G B` / `ab::ansi::bg_rgb R G B`

```bash
ab::ansi::fg_rgb 255 100 0    # → ESC[38;2;255;100;0m   (orange)
ab::ansi::fg_rgb              # → ESC[38;2;255;255;255m (defaults 255 255 255)
ab::ansi::bg_rgb 10 20 30     # → ESC[48;2;10;20;30m
ab::ansi::bg_rgb              # → ESC[48;2;0;0;0m       (defaults 0 0 0)
```

```bash
# Banner composed from truecolor + reset, verified byte-for-byte:
banner="$(printf '%s%s%s' "$(ab::ansi::fg_rgb 255 100 0)" "Orange" "$(ab::ansi::reset)")"
# banner bytes: ESC[38;2;255;100;0m Orange ESC[0m
printf '%s\n' "$banner"
ab::ansi::strip "$banner"     # → Orange   (escape bytes removed)
```

### `ab::ansi::strip STRING`

Remove **all** ANSI escape sequences from a string — both SGR color codes
(`ESC[…m`) and cursor/erase/position codes (sequences ending in
`G K H F J A B C D s u h l`). Implemented with `sed`; leaves plain text
untouched.

```bash
ab::ansi::strip "$(printf '\033[31mred\033[0m plain')"   # → red plain
ab::ansi::strip "$(printf 'x\033[2Ky\033[10;20Hz')"      # → xyz
ab::ansi::strip "plain text"                             # → plain text
```

Typical use: sanitise tool output before writing it into a log file, or
compute the visible length of a colored string:

```bash
visible_len() { ab::ansi::strip "$1" | wc -m; }
```

### Capability detection — `ab::ansi::supports_color` / `ab::ansi::color_depth`

```bash
if ab::ansi::supports_color; then
  case "$(ab::ansi::color_depth)" in
    16777216) echo "truecolor terminal" ;;
    256)      echo "256-color terminal" ;;
    8)        echo "basic 16-color terminal" ;;
    0)        echo "no terminal — writing clean text" ;;
  esac
fi
```

Detection logic (verified):

| Environment | `supports_color` | `color_depth` prints |
|---|---|---|
| stdout not a TTY | rc=1 | `0` |
| TTY, `TERM=vt100` (no COLORTERM) | rc=0 | `8` |
| TTY, `TERM=xterm-256color` | rc=0 | `256` |
| TTY, `COLORTERM=truecolor` | rc=0 | `16777216` |
| `AB_ANSI_FORCE=1`, any TERM | rc=0 | follows the TERM rules above |

---

## Complete runnable example — animated progress line

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import ansi

# Simulate a download with a single redrawing line.
# Works on a real TTY as-is; in CI set AB_ANSI_FORCE=1.
[[ -t 1 ]] || export AB_ANSI_FORCE=1

printf '%s' "downloading … 0%"
for pct in 10 20 30 40 50 60 70 80 90 100; do
  sleep 0.1
  printf '%s%s' "$(ab::ansi::erase_line)" "downloading … ${pct}%"
done
printf '\n%s%s%s%s\n' \
  "$(ab::ansi::bold)" "$(ab::ansi::fg green)" "download complete" "$(ab::ansi::reset)"
```

## Complete runnable example — safe color for scripts that may be piped

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import ansi

# Color decisions made once, then pure composition:
if ab::ansi::supports_color; then
  ok="$(ab::ansi::fg green)"; err="$(ab::ansi::fg red)"; off="$(ab::ansi::reset)"
else
  ok=""; err=""; off=""
fi

report() {
  if [[ "$1" == "ok" ]]; then
    printf '%s✓ %s%s\n' "$ok" "$2" "$off"
  else
    printf '%s✗ %s%s\n' "$err" "$2" "$off"
  fi
}

report ok  "tests passed"
report err "disk almost full"

# The redirected file stays 100% clean:
ab::ansi::strip "$(report ok "piped through strip")"
```

---

## Golden rules

1. **Quote every command substitution** — `printf '%s' "$(ab::ansi::bold)"`,
   never unquoted `$(...)`: escape bytes are safe, but the habit prevents
   real bugs elsewhere.
2. **Always end a styled run with `ab::ansi::reset`** — un-reset attributes
   bleed into everything the script prints afterwards.
3. **Emitters for direct drawing, composers for building strings.** If you
   are inside `$(...)`, you want the composer family (`bold`, `fg`, …) — the
   emitter family would print nothing there unless forced.
4. **Pair `cursor_hide` with `cursor_show`** — a hidden cursor in a crashed
   script is a support ticket. Use a trap: `trap 'ab::ansi::cursor_show' EXIT`.
5. **Never `unset AB_ANSI_FORCE`** under `set -u` — assign `AB_ANSI_FORCE=0`.
6. **`strip` before measuring** — `wc -m` on a colored string counts escape
   bytes; strip first, then measure.

---

## What does NOT exist

These names appear in older examples and AI-generated snippets. They are
**not part of the framework** — calling any of them fails. The verified
replacements are in parentheses:

| Ghost | Reality |
|---|---|
| `ab::ansi::color FG [BG]` | `ab::ansi::fg NAME` + `ab::ansi::bg NAME` (separate fg/bg) |
| `ab::ansi::style STYLES…` | one function per attribute: `ab::ansi::bold`, `ab::ansi::italic`, … |
| `ab::ansi::wrap TEXT CODES…` | `printf '%s%s%s' "$(ab::ansi::bold)" "$TEXT" "$(ab::ansi::reset)"` |
| `ab::ansi::esc` / `ab::ansi::csi` | `printf '\033[…'` yourself (no sequence builder exists) |
| `ab::ansi::cursor_to ROW COL` | `ab::ansi::cursor_pos ROW COL` |
| `ab::ansi::clear_line` | `ab::ansi::erase_line` |
| `ab::ansi::clear_screen` | `ab::ansi::erase_screen` |
| `ab::ansi::clear_to_end_of_line` | `ab::ansi::erase_to_eol` |
| `ab::ansi::clear_to_start_of_line` | no equivalent — emit `ESC[1K` yourself: `printf '\033[1K'` |
| `ab::ansi::is_tty` | `[[ -t 1 ]]` (plain bash) |
| `ab::ansi::raw` | no equivalent — raw mode needs `stty raw -echo` (external) |
| `ab::ansi::cols` | `tput cols` or `${COLUMNS:-80}` (no framework helper) |
| `ab::ansi::rows` | `tput lines` (no framework helper) |
| `ab::ansi::size` | `tput cols` + `tput lines` (no framework helper) |

For high-level, auto-degrading color helpers (they check capability for you),
see the [color module](color.md).

See the [accuracy audit](../accuracy-audit.md) for the methodology.

---

## See Also

- [color module](color.md) — high-level color helpers with themes
- [assert module](assert.md) — testing framework (colors its output)
- [progress module](progress.md) — progress bars built on these sequences
- [ui module](ui.md) — boxes, tables and status lines
