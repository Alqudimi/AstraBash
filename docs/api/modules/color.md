# color — Terminal Colors

<!-- Accuracy: rebuilt 2026-12-19 against modules/color/color.sh (v2.3.26).
     Every byte sequence below was captured with od -c; every error message
     is quoted verbatim from the source; every example block is executed at
     publish time by scripts/verify_color_doc.sh and
     scripts/execute_doc_examples.sh. -->

**العربية**: وحدة `color` توفّر ألوان ANSI وأنماط النص ودعم 256 لونًا وTrueColor، مع نظام ثيمات — وكل المخرجات تتحقق من دعم الطرفية وتتدهور تلقائيًا إلى نص عادي عندما تكون الألوان غير متاحة (أنبوب، `NO_COLOR`، `TERM=dumb`).

The `color` module provides ANSI color and style primitives, 256-color and
TrueColor (RGB/hex) support, a small theme system, and color-safe wrappers.
Every output function checks color availability and auto-degrades.

```bash
ab::import color
```

> **The one mental model you need before anything else.** The module has
> two kinds of functions:
>
> 1. **Escape emitters** — `fg`, `bg`, `bold`, `color256`, `rgb`, `hex`, …
>    They print an ANSI escape sequence and *nothing else* (no text
>    argument). Compose them around your text:
>    `printf '%s%s%s' "$(ab::color::fg red)" "text" "$(ab::color::reset)"`.
> 2. **Text-safe wrappers** — `paint COLOR TEXT`, `wrap CODE TEXT`,
>    `gradient START END TEXT`. They take the text as an argument and emit
>    escape + text + reset in one call. When color is unavailable they
>    print the text unchanged.
>
> There are **no** `red TEXT`-style single-name helpers in this module —
> that surface existed only in older docs and never in the code. If you
> want "wrap this text in red", use `ab::color::paint red "text"`.

---

## Quick start

Complete, copy-paste runnable (works identically in a terminal and in a
pipe — in a pipe every `paint` degrades to plain text, which is exactly
the contract):

```bash
#!/usr/bin/env bash
# color-quickstart.sh — signature: ab::color::paint
source /path/to/astrabash.sh
ab::import color

# Recommended: text-safe wrapper (auto-degrades when color is unavailable)
ab::color::paint green  "✔ tests passed"
ab::color::paint red    "✖ tests failed"
ab::color::paint yellow "⚠ disk almost full"

# Theme-aware roles (role -> color name resolved at call time)
ab::color::theme_load default
ab::color::paint "$(ab::color::theme_get success)" "deployed OK"
ab::color::paint "$(ab::color::theme_get error)"   "rollback!"

# Raw style emitters compose around text you print yourself
printf '%s%s%s\n' "$(ab::color::bold)" "Important heading" "$(ab::color::reset)"

# Measure without decoration (CI log diffing, grep, wc)
PAINTED="$(ab::color::paint red "error message")"
CLEAN="$(ab::color::strip "${PAINTED}")"
printf 'clean=%s\n' "${CLEAN}"
```

---

## Detection & state

Depth is detected **once at import time** and can be re-detected with
`ab::color::enable`:

| Condition (checked in order)                     | Result |
|---|---|
| `NO_COLOR` set to a non-empty value              | disabled (`depth` unchanged) |
| `TERM=dumb`                                      | disabled |
| stdout is not a TTY (`[[ ! -t 1 ]]`)             | disabled |
| `COLORTERM` is `truecolor` or `24bit`            | depth **3** (truecolor) |
| `TERM` contains `256color`, or `COLORTERM` contains `256` | depth **2** (256-color) |
| any other non-empty `TERM`                       | depth **1** (16 colors) |
| `TERM` empty                                     | depth **0** |

### `ab::color::enable`

Re-runs the detection above and re-enables. **Honest limitation**: on a
non-TTY this cannot force color on — detection flips `_AB_COLOR_ENABLED`
back to `0` because stdout is not a terminal. There is no force flag; run
your script in a real terminal (or under a pty) to get colors.

### `ab::color::disable`

Force-disable every emitter (they all print nothing afterwards).
Useful in CI pipelines and when capturing output for logs.

```bash
ab::color::disable   # all escapes go silent from here on
```

### `ab::color::is_enabled`

Exit code 0 when color output is currently enabled, 1 otherwise.

```bash
if ab::color::is_enabled; then
  PREFIX="$(ab::color::paint cyan "[INFO]")"
else
  PREFIX="[INFO]"
fi
```

### `ab::color::depth`

Prints the detected depth: `0` none, `1` 16-color, `2` 256-color,
`3` truecolor. Note: this reports the *detected* capability and is
independent of the enabled flag — after `ab::color::disable` in a
truecolor terminal, `depth` still prints `3`.

### `ab::color::supported`

Exit code 0 when color is enabled **and** depth ≥ 1 — i.e. anything you
print will actually be visible as color.

---

## Raw escape emitters

### `ab::color::ansi CODE`

Prints `ESC[CODEm` verbatim — the general-purpose builder for any code,
including multi-part ones (`1;31` = bold red). Prints nothing when
disabled.

Captured bytes (enabled terminal): `ab::color::ansi "1;31"` →
`\033[1;31m`.

### Style shortcuts — all print escapes only

| Function        | ANSI code | Captured bytes  |
|---|---|---|
| `ab::color::reset`     | 0 | `\033[0m` |
| `ab::color::bold`      | 1 | `\033[1m` |
| `ab::color::dim`       | 2 | `\033[2m` |
| `ab::color::italic`    | 3 | `\033[3m` |
| `ab::color::underline` | 4 | `\033[4m` |
| `ab::color::blink`     | 5 | `\033[5m` |
| `ab::color::inverse`   | 7 | `\033[7m` |
| `ab::color::strike`    | 9 | `\033[9m` |

(`ab::color::strike` is the strikethrough; `ab::color::inverse` swaps
foreground/background — those are the real names.)

---

## Named 16 colors — `fg` / `bg`

### `ab::color::fg NAME`

Prints the standard foreground escape for a color name.

### `ab::color::bg NAME`

Same for the background.

Full name table (identical names for both; bright colors are the
**`b`-prefixed** names — there is no `bright_red`):

| Name        | fg bytes    | bg bytes      |
|---|---|---|
| `black`     | `\033[30m`  | `\033[40m`    |
| `red`       | `\033[31m`  | `\033[41m`    |
| `green`     | `\033[32m`  | `\033[42m`    |
| `yellow`    | `\033[33m`  | `\033[43m`    |
| `blue`      | `\033[34m`  | `\033[44m`    |
| `magenta`   | `\033[35m`  | `\033[45m`    |
| `cyan`      | `\033[36m`  | `\033[46m`    |
| `white`     | `\033[37m`  | `\033[47m`    |
| `bblack` (alias `gray`, `grey`) | `\033[90m` | `\033[100m` |
| `bred`      | `\033[91m`  | `\033[101m`   |
| `bgreen`    | `\033[92m`  | `\033[102m`   |
| `byellow`   | `\033[93m`  | `\033[103m`   |
| `bblue`     | `\033[94m`  | `\033[104m`   |
| `bmagenta`  | `\033[95m`  | `\033[105m`   |
| `bcyan`     | `\033[96m`  | `\033[106m`   |
| `bwhite`    | `\033[97m`  | `\033[107m`   |

**Asymmetry you must know** (verified live):

- `fg` with an unknown name **silently falls back to white**
  (`ab::color::fg nosuch` → `\033[37m`, rc=0).
- `bg` has no default branch — an unknown name prints **nothing**
  (rc=0). A missing background is much less harmful than a wrong one,
  but your layout will lose its highlight silently.

---

## Text-safe wrappers (recommended path)

### `ab::color::paint COLOR_NAME TEXT`

Wrap TEXT in the named foreground color + reset. Captured bytes
(`paint red X`): `\033[31mX\033[0m`. When disabled: prints `X`.

### `ab::color::wrap CODE TEXT`

Wrap TEXT in the raw code you pass (any `ansi` code, e.g. `41` for a red
background, `1;4` for bold underline). Captured bytes (`wrap 41 HELLO`):
`\033[41mHELLO\033[0m`. When disabled: prints `HELLO`.

### `ab::color::strip TEXT`

Remove ANSI escape sequences (`ESC[...m`, `...K`, `...H`, cursor/style
letters) from text — no enable gate, always available.

```bash
PAINTED="$(ab::color::paint red "error message")"
CLEAN="$(ab::color::strip "${PAINTED}")"
# CLEAN == "error message" — identical in TTY and pipe
```

---

## 256-color

### `ab::color::color256 N` / `ab::color::color256_bg N`

Print the foreground (`38;5;N`) / background (`48;5;N`) escape for a
palette index. Requires depth ≥ 2 — below that they print nothing
(silently, rc=0). `N` must be 0–255; anything else (including `abc`,
`999`, `-1`) gets a warning on stderr and rc=1:

```text
[color::color256] N out of range: 999 (expected 0-255)
[color::color256_bg] N out of range: 999 (expected 0-255)
```

Captured bytes (`color256 208` — xterm orange): `\033[38;5;208m`.

```bash
printf '%s%s%s' "$(ab::color::color256 208)" "Orange text" "$(ab::color::reset)"
```

---

## TrueColor (24-bit)

### `ab::color::rgb R G B` / `ab::color::rgb_bg R G B`

Print the truecolor foreground (`38;2;R;G;B`) / background (`48;2;R;G;B`)
escape. Validation happens **before** any arithmetic, so a bad channel can
never abort a `set -e` caller:

- fewer than 3 arguments → rc=1,
  `[color::rgb] usage: ab::color::rgb R G B (each 0-255)`
- a channel outside 0–255 → rc=1,
  `[color::rgb] channel out of range: 300 (expected 0-255)`
  (same shape with the `[color::rgb_bg]` prefix for `rgb_bg`)

**Depth fallback chain** (verified):

| Detected depth | What `rgb 255 165 0` prints |
|---|---|
| 3 (truecolor)  | `\033[38;2;255;165;0m` |
| 2 (256-color)  | `\033[38;5;214m` — closest 6×6×6 cube index |
| 0–1 / disabled | nothing (rc=0) |

The cube approximation is `16 + 36*(R*5/255) + 6*(G*5/255) + (B*5/255)`
with bash integer truncation. Verified samples:

| Input            | Truecolor bytes            | Depth-2 fallback      |
|---|---|---|
| `rgb 255 165 0`  | `\033[38;2;255;165;0m`     | `\033[38;5;214m`      |
| `rgb 100 200 100`| `\033[38;2;100;200;100m`   | `\033[38;5;71m`       |
| `rgb_bg 30 30 46`| `\033[48;2;30;30;46m`      | `\033[48;5;16m`       |

### `ab::color::hex HEXCOLOR` / `ab::color::hex_bg HEXCOLOR`

Accept `RRGGBB` with an optional leading `#`, split into channels, and
delegate to `rgb` / `rgb_bg`. The six-hex-digit gate runs **first** — even
when color is disabled, invalid input still fails with rc=1 instead of
silently passing through:

```text
[color::hex] invalid hex color: zzzzzz (expected RRGGBB)
[color::hex_bg] invalid hex color: 12345 (expected RRGGBB)
```

Captured bytes (`hex "#FF5500"` in a truecolor terminal):
`\033[38;2;255;85;0m` — and `hex "FF5500"` (no `#`) prints the identical
bytes. At depth 2 the same call falls back to `\033[38;5;202m`, and
`hex_bg "#1E1E2E"` falls back to `\033[48;5;16m`.

```bash
printf '%s%s%s' "$(ab::color::hex "#FF5500")"    "Brand orange" "$(ab::color::reset)"
printf '%s%s%s' "$(ab::color::hex_bg "#1E1E2E")" " dark bg "    "$(ab::color::reset)"
```

### `ab::color::gradient START_HEX END_HEX TEXT`

Paint TEXT character by character, interpolating each channel linearly
from START_HEX to END_HEX (per character *i* of *len*:
`channel = start + (end-start)*i/len`, bash integer truncation), ending
with a reset. Requires depth ≥ 3 **and** enabled — otherwise TEXT is
printed unmodified (rc=0). Invalid hex → rc=1 with
`[color::gradient] invalid hex color: FF00 / 0000FF (expected RRGGBB)`.
Empty TEXT → nothing, rc=0.

Captured bytes for `gradient "#FF0000" "#0000FF" "red-to-blue"` (first
three characters and last): `\033[38;2;255;0;0m` `r`
`\033[38;2;232;0;23m` `e` `\033[38;2;209;0;46m` `d` …
`\033[38;2;24;0;231m` `e` + final `\033[0m` (the last character keeps
green at 0 — the end color is pure blue, so only the red→blue channels
interpolate).

```bash
ab::color::gradient "#FF0000" "#0000FF" "red to blue"
```

---

## Theme system

A theme maps **role names** to **color names** (the same names `fg`
accepts). Themes are plain in-process association state — set them by
calling the functions directly in your shell (not inside `$( … )`, which
would run in a subshell and discard the change).

### `ab::color::theme_list`

Prints the built-in theme names, one per line:

```text
default
solarized
```

### `ab::color::theme_load NAME`

Load a built-in theme. Unknown names warn and fail cleanly:
`[color] WARN: unknown theme: nope` + rc=1.

| Role        | `default` | `solarized` |
|---|---|---|
| `primary`   | `cyan`    | `blue`      |
| `secondary` | `blue`    | `cyan`      |
| `success`   | `green`   | `green`     |
| `warning`   | `yellow`  | `yellow`    |
| `error`     | `red`     | `red`       |
| `info`      | `bcyan`   | `bblue`     |
| `muted`     | `gray`    | `gray`      |
| `highlight` | `byellow` | `bmagenta`  |

### `ab::color::theme_get ROLE`

Print the color name currently mapped to ROLE (empty string if unset).

### `ab::color::theme_set ROLE COLOR`

Override one role — custom roles work too:

```bash
ab::color::theme_set primary magenta
ab::color::theme_set branch bcyan
ab::color::paint "$(ab::color::theme_get branch)" "feature/auth"
```

---

## `ab::color::palette`

Prints a swatch grid of the whole 256-color palette — Standard 16
(rows of 8), the 6×6×6 cube 16–231 (rows of 12), grayscale 232–255 —
26 lines in total. Handy for picking `color256` indices interactively.

```bash
ab::color::palette | less -R
```

---

## Degradation matrix (what a pipe / CI log actually receives)

| Function (call)                       | Enabled terminal        | Pipe / `NO_COLOR` |
|---|---|---|
| `paint red X`                         | `ESC[31m` + `X` + reset | `X` |
| `wrap 41 HELLO`                       | `ESC[41m` + `HELLO` + reset | `HELLO` |
| `gradient "#FF0000" "#0000FF" T`      | per-char truecolor      | `T` |
| `fg red` / `bg red` / `bold` / `ansi 1` | the escape bytes      | *empty*, rc=0 |
| `color256 208` (depth < 2)            | *empty*, rc=0           | *empty*, rc=0 |
| `rgb 255 165 0` (depth 2)             | `ESC[38;5;214m`         | *empty*, rc=0 |
| `hex "#FF5500"`                       | truecolor escape        | *empty*, rc=0 |
| `hex "#zzzzzz"` (invalid — gate is not enable-gated) | rc=1 + warning | rc=1 + warning |
| `strip "$PAINTED"`                    | plain text              | plain text |
| `theme_get error` / `theme_load x`    | role color / rc         | identical (no color dependence) |
| `is_enabled` / `supported`            | rc=0                    | rc=1 |

---

## Error surface (every warning, verbatim)

All failures are **warnings on stderr + rc=1** — never a `set -e` abort
(the validation runs before any arithmetic). The error gates only fire
while color is enabled, with one exception noted:

| Call | stderr (verbatim) | rc |
|---|---|---|
| `color256 999`   | `[color::color256] N out of range: 999 (expected 0-255)` | 1 |
| `color256 abc`   | `[color::color256] N out of range: abc (expected 0-255)` | 1 |
| `rgb 300 0 0`    | `[color::rgb] channel out of range: 300 (expected 0-255)` | 1 |
| `rgb 1 2`        | `[color::rgb] usage: ab::color::rgb R G B (each 0-255)` | 1 |
| `rgb_bg 300 0 0` | `[color::rgb_bg] channel out of range: 300 (expected 0-255)` | 1 |
| `hex zzzzzz`     | `[color::hex] invalid hex color: zzzzzz (expected RRGGBB)` | 1 |
| `hex_bg #12345`  | `[color::hex_bg] invalid hex color: 12345 (expected RRGGBB)` | 1 |
| `gradient "#FF00" "#0000FF" x` | `[color::gradient] invalid hex color: FF00 / 0000FF (expected RRGGBB)` | 1 |
| `theme_load nope` | `[color] WARN: unknown theme: nope` | 1 |

---

## Example: status dashboard (complete, runnable)

Uses only real functions — `paint` for text, `wrap` for fixed-width
badges, `dim` + `reset` for the heading:

```bash
#!/usr/bin/env bash
# color-dashboard.sh — signature: ab::color::theme_get
source /path/to/astrabash.sh
ab::import color

ab::color::theme_load default

print_status() {
  local name="$1" status="$2" latency="$3"
  case "${status}" in
    up)       BADGE="$(ab::color::paint "$(ab::color::theme_get success)" "  UP  ")" ;;
    down)     BADGE="$(ab::color::paint "$(ab::color::theme_get error)"   " DOWN ")" ;;
    degraded) BADGE="$(ab::color::paint "$(ab::color::theme_get warning)" "DEGRD ")" ;;
    *)        BADGE="$(ab::color::paint "$(ab::color::theme_get muted)"   " ???  ")" ;;
  esac
  printf '%s %-20s %s\n' "${BADGE}" "${name}" "${latency}"
}

printf '\n%s%s%s\n\n' "$(ab::color::bold)" "Service Status" "$(ab::color::reset)"
print_status "api-gateway"   "up"       "12ms"
print_status "auth-service"  "up"       "8ms"
print_status "data-pipeline" "degraded" "450ms"
print_status "email-service" "down"     "—"
printf '\n'
```

In a pipe the badges degrade to plain `  UP  ` / ` DOWN ` tokens — the
same script is therefore CI-log-safe (grep the token, ignore the layout).

## Example: truecolor banner with graceful fallback (complete, runnable)

```bash
#!/usr/bin/env bash
# color-banner.sh — signature: ab::color::gradient
source /path/to/astrabash.sh
ab::import color

case "$(ab::color::depth)" in
  3) ab::color::gradient "#FF8800" "#8833FF" "AstraBash v2.3.26" ;;
  2) printf '%s%s%s\n' "$(ab::color::color256 208)" "AstraBash v2.3.26" "$(ab::color::reset)" ;;
  *) printf 'AstraBash v2.3.26\n' ;;
esac

# Bright names are b-prefixed: bred, byellow, bcyan… (never bright_red)
ab::color::paint byellow "hint: run ab::color::palette to pick 256-color indices"
```

---

## See Also

- [ansi module](ansi.md) — lower-level escape helpers (cursor, erase, scroll)
- [fmt module](fmt.md) — formatted text helpers
- [log module](log.md) — log levels with color, built on this module
- [accuracy audit](../accuracy-audit.md) — how this page was verified
