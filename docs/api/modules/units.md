# units — Human-Friendly Unit Conversions

The `units` module converts between human-readable and machine-readable units: byte sizes (`1.5 KiB` <-> `1536`), durations (`1h 2m 3s` <-> seconds), and temperatures (C / F / K).

Everything is **pure shell** — bash 64-bit integer arithmetic only, no `awk`, no `bc`, no `python`. Decimal values are carried internally as *milli-units* (the value × 1000), so results keep 3-decimal precision and round half away from zero. Nothing forks, so the converters are cheap enough to call inside tight loops.

Every numeric argument is validated **before** any arithmetic: bad input gets a `[units] WARN: ...` line on stderr and a return code of 1 — never a silent `0`, never an aborted script under `set -e`.

```bash
ab::import units
```

---

## Quick Start

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

# Byte sizes — human display and back
ab::units::to_human 1536                 # → 1.5 KiB
ab::units::parse_human "1.5 KiB"         # → 1536

# Durations — seconds and back
ab::units::to_duration 3661              # → 1h 1m 1s
ab::units::parse_duration "1h 1m 1s"     # → 3661

# Temperature
ab::units::temp_convert 37 C F           # → 98.6
```

---

## Byte Sizes

The module knows two byte-unit families and you may mix them freely:

| Family | Units | Base | Spelled |
|---|---|---|---|
| IEC (binary) | KiB, MiB, GiB, TiB | 1024 | kib, mib, gib, tib |
| SI (decimal) | KB, MB, GB, TB | 1000 | kb, mb, gb, tb |
| Plain | B | 1 | b |

Unit spellings are case-insensitive (`"1 MiB"`, `"1 mib"` and `"1MIB"` are identical). A bare integer always means plain bytes.

### `ab::units::to_human BYTES [FORMAT]`

Formats a byte count as a compact human string, auto-picking the largest unit the value reaches. `FORMAT` selects the scale family: `iec` (default) or `si`. Display keeps at most 2 decimals (half-up rounding) with trailing zeros trimmed.

```bash
ab::units::to_human 0                    # → 0 B
ab::units::to_human 999                  # → 999 B
ab::units::to_human 1024                 # → 1 KiB
ab::units::to_human 1536                 # → 1.5 KiB
ab::units::to_human 1048576              # → 1 MiB
ab::units::to_human 34359738368          # → 32 GiB
ab::units::to_human 1099511627776        # → 1 TiB
ab::units::to_human 1500 si              # → 1.5 KB   (SI family)
ab::units::to_human 1500                 # → 1.46 KiB (IEC is the default — 1500/1024, not 1500/1000)
```

### `ab::units::parse_human STRING`

The inverse: parse a human byte size back to whole bytes. Accepts an optional space between number and unit, any unit spelling from the table above, and bare integers. A fractional result is rounded to the nearest byte.

```bash
ab::units::parse_human "1.5 KiB"         # → 1536
ab::units::parse_human "10MB"            # → 10000000
ab::units::parse_human "10 MB"           # → 10000000 (space is optional)
ab::units::parse_human "0.5 GiB"         # → 536870912
ab::units::parse_human "12345"           # → 12345 (bare = bytes)
ab::units::parse_human "1.1 KiB"         # → 1126 (1126.4 rounds to nearest byte)
```

Round-trip safety: exact-representable values survive `to_human` → `parse_human` unchanged (`1536` → `"1.5 KiB"` → `1536`). Values rounded for display (2 decimals) intentionally do **not** round-trip exactly — that is the display contract, not a bug.

### `ab::units::convert_bytes VALUE FROM TO`

Converts a byte amount between any two units, SI and IEC mixed. `VALUE` may be decimal; the output keeps up to 3 decimals with trailing zeros trimmed. `TO=B` always yields a whole byte count.

```bash
ab::units::convert_bytes 1048576 B MiB   # → 1
ab::units::convert_bytes 1.5 GB MB       # → 1500
ab::units::convert_bytes 1 GiB MB        # → 1073.742
ab::units::convert_bytes 1 KiB KB        # → 1.024
ab::units::convert_bytes 3 GB B          # → 3000000000
ab::units::convert_bytes 5000000 B GB    # → 0.005
```

---

## Durations

### `ab::units::to_duration SECONDS`

Renders a second count as a compact human duration. Zero components are omitted; `0` prints as `0s`.

```bash
ab::units::to_duration 0                 # → 0s
ab::units::to_duration 59                # → 59s
ab::units::to_duration 60                # → 1m
ab::units::to_duration 3661              # → 1h 1m 1s
ab::units::to_duration 86401             # → 1d 1s
ab::units::to_duration 90061             # → 1d 1h 1m 1s
```

### `ab::units::parse_duration STRING`

The inverse: parse a duration back to total seconds. Compact and spaced forms are equivalent (`1h1m1s` == `1h 1m 1s`); suffixes are lowercase `d`/`h`/`m`/`s`; a bare integer means plain seconds.

```bash
ab::units::parse_duration "90"           # → 90
ab::units::parse_duration "1h 1m 1s"     # → 3661
ab::units::parse_duration "1h30m"        # → 5400
ab::units::parse_duration "2d"           # → 172800
```

`to_duration` ↔ `parse_duration` is an exact round-trip for every integer second count.

---

## Temperature

### `ab::units::temp_convert VALUE FROM TO`

Converts between Celsius (`C`), Fahrenheit (`F`) and Kelvin (`K`). `VALUE` may be negative and decimal; unit letters are case-insensitive. Arithmetic runs in milli-degrees, so results carry 3-decimal precision.

```bash
ab::units::temp_convert 37 C F           # → 98.6
ab::units::temp_convert 98.6 F C         # → 37
ab::units::temp_convert 100 C K          # → 373.15
ab::units::temp_convert 273.15 K C       # → 0
ab::units::temp_convert 32 F K           # → 273.15
ab::units::temp_convert 310.15 K F       # → 98.6
ab::units::temp_convert -40 C F          # → -40   (the famous crossover)
```

Same-unit conversions are identity (and normalize the decimal formatting): `ab::units::temp_convert 36.6 c c` → `36.6`.

> **Note:** the converter is pure arithmetic — values below absolute zero are converted, not rejected.

---

## Error Handling

Every rejection follows the house convention: one `[units] WARN: ...` line on **stderr** + return code `1`. Warnings are your only signal — the stdout of a failed call is empty.

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

if ! size="$(ab::units::parse_human "1 XB" 2>/dev/null)"; then
  echo "invalid size, falling back to 0"
  size=0
fi
echo "size=${size}"        # → size=0

# The same rejection under set -e does NOT abort your script:
ab::units::to_duration "1h2x" || echo "invalid duration, continuing"
```

Rejected inputs include: non-numeric or negative numbers where non-negative is required, unknown units, empty strings, durations with unknown suffixes or uppercase letters, and values whose 64-bit arithmetic would overflow (bash silently *wraps* out-of-range numbers, so the module validates magnitudes as strings before evaluating anything).

---

## Numeric Contract

- **Milli-domain arithmetic.** Decimals are stored × 1000 internally; `37.5 C` is `37500` until it is printed. Output decimals are rounded half away from zero and trimmed (`1.500` → `1.5`, `2.000` → `2`).
- **Fraction truncation on input.** More than 3 fractional digits are truncated: `37.5555` is read as `37.555`.
- **No octal traps.** User input like `010` is forced decimal (10, not 8) with the `10#` prefix everywhere.
- **64-bit ceiling.** Anything beyond 2⁶³−1 (9,223,372,036,854,775,807) is rejected with an out-of-range warning instead of silently wrapping into garbage.

---

## Complete Example: Disk Usage Report

```bash
#!/usr/bin/env bash
# Human-readable disk report with units — copy, paste, run.
set -euo pipefail
source /path/to/astrabash.sh
ab::import units
ab::import str

FILES=("access.log:1048576" "core.dump:734003200" "video.mp4:2201170739" "notes.txt:512")

printf '%-12s %14s %10s\n' "FILE" "BYTES" "HUMAN"
for entry in "${FILES[@]}"; do
  name="${entry%%:*}"
  bytes="${entry##*:}"
  printf '%-12s %14s %10s\n' "${name}" "${bytes}" "$(ab::units::to_human "${bytes}")"
done

# Budget line: a 2 GiB limit stated by a human, checked against real bytes
LIMIT="$(ab::units::parse_human "2 GiB")"
echo "limit=${LIMIT} bytes ($(ab::units::to_human "${LIMIT}"))"

for entry in "${FILES[@]}"; do
  name="${entry%%:*}"
  bytes="${entry##*:}"
  if (( bytes > LIMIT )); then
    echo "OVER: ${name} needs $(ab::units::to_human "${bytes}") of the $(ab::units::to_human "${LIMIT}") budget"
  fi
done
```

Output (this exact script was executed on an AstraBash 2.3.25 checkout before publishing):

```text
FILE                  BYTES      HUMAN
access.log          1048576      1 MiB
core.dump         734003200    700 MiB
video.mp4        2201170739   2.05 GiB
notes.txt               512      512 B
limit=2147483648 bytes (2 GiB)
OVER: video.mp4 needs 2.05 GiB of the 2 GiB budget
```

Two things worth noticing in the real output: `2201170739` bytes display as `2.05 GiB` (the true ratio is 2.0499…, rounded half-up to 2 decimals), and `734003200` shows exactly `700 MiB` because it is an exact multiple of 1 MiB — no invented decimals. Every documented output in this page comes from actually running the call, not from estimating.

## Complete Example: Countdown from a Human Spec

```bash
#!/usr/bin/env bash
# Sleep for a human-specified duration — copy, paste, run.
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

SPEC="${1:-45s}"                       # try: ./script.sh "1h 30m"
SECONDS_TOTAL="$(ab::units::parse_duration "${SPEC}")"
echo "sleeping ${SECONDS_TOTAL}s (= $(ab::units::to_duration "${SECONDS_TOTAL}"))"

REMAINING="${SECONDS_TOTAL}"
while (( REMAINING > 0 )); do
  STEP=$(( REMAINING > 5 ? 5 : REMAINING ))
  sleep "${STEP}"
  REMAINING=$(( REMAINING - STEP ))
  echo "  $(ab::units::to_duration "${REMAINING}") left"
done
echo "done after $(ab::units::to_duration "${SECONDS_TOTAL}")"
```

```text
$ ./script.sh 45s
sleeping 45s (= 45s)
  40s left
  35s left
  30s left
  25s left
  20s left
  15s left
  10s left
  5s left
  0s left
done after 45s
```

And the human form parses the same way it prints: `./script.sh "1h 30m"` starts with `sleeping 5400s (= 1h 30m)`.

---

## See Also

- [math module](math.md) — integer arithmetic helpers (`math::add`, `math::clamp`, ...)
- [str module](str.md) — string manipulation for formatting reports
- [file module](file.md) — `file::size` returns the byte counts this module formats
- [Arabic twin](units.ar.md) — الترجمة العربية الكاملة لهذه الصفحة
