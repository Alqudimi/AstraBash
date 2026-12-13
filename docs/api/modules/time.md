# time — Date/Time Operations

**العربية | [Arabic](time.ar.md)**

The `time` module covers the four things every script needs from time:
*read* the clock (now, epoch, parts), *format* it (custom patterns, ISO-8601,
RFC 3339), *do arithmetic* (add/subtract/diff, comparisons), and *measure*
(nam​ed high-resolution timers, human durations, sub-second sleeps). It uses
Bash 5's `EPOCHSECONDS`/`printf %(...)T` when available and falls back to
`date(1)`; timers use nanosecond clocks via the compat layer.

```bash
ab::import time
```

> **Accuracy note (2026-12-14, AstraBash 2.3.9).** This page documents the
> **real** `time` API — all **30** exported functions, every example executed
> before publication. This page previously documented a fictional API
> (`ab::time::to_iso8601`, `ab::time::from_iso8601`, `ab::time::human`,
> `ab::time::format_duration`, `ab::time::format_duration_ms`,
> `ab::time::sleep_until`, `ab::time::throttle`, `ab::time::is_expired`,
> `ab::time::is_between`, `ab::time::is_weekday`, `ab::time::is_weekend`,
> `ab::time::days_in_month`, `ab::time::day_of_week`, `ab::time::convert`,
> `ab::time::to_rfc2822`, `ab::time::elapsed`) — none of these exist. The
> real names are `iso8601`, `parse`, `duration_human`, `sleep`,
> `sleep_ms`, `weekday`, and so on; throttling lives in
> [`task`](task.md)/[`retry`](retry.md). See the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page.** Printers → capture with `x="$(...)"`. Timers are
> **named** and in-memory: `timer_start` stores a nanosecond stamp under a
> name, `timer_stop` prints elapsed milliseconds and clears the stamp,
> `timer_elapsed` prints without clearing. Timer outputs below are
> approximate (they measure real sleeps).

---

## Current time

### `ab::time::now`

Print `YYYY-MM-DD HH:MM:SS` in local time.

```bash
echo "$(ab::time::now)"   # → 2026-12-13 19:06:26 (example run)
```

### `ab::time::epoch`

Print Unix seconds (integer).

```bash
echo "$(ab::time::epoch)"   # → 1797188786 (example run)
```

### `ab::time::now_ms` / `ab::time::now_ns`

Print high-resolution milliseconds / nanoseconds — for measuring code paths.

```bash
echo "$(ab::time::now_ms)"   # → 1797188786184 (example run)
echo "$(ab::time::now_ns)"   # → 1797189019033016000 (example run)
```

---

## Date parts

### `ab::time::date` / `year` / `month` / `day` / `hour` / `minute` / `second` / `weekday`

One printer per part; numeric parts are zero-padded two digits; `weekday`
prints the day name.

```bash
echo "$(ab::time::date)"     # → 2026-12-13
echo "$(ab::time::year)"     # → 2026
echo "$(ab::time::month)"    # → 12
echo "$(ab::time::day)"      # → 13
echo "$(ab::time::hour)"     # → 19
echo "$(ab::time::minute)"   # → 06
echo "$(ab::time::second)"   # → 26
echo "$(ab::time::weekday)"  # → Sunday
```

### `ab::time::utc` / `ab::time::local` / `ab::time::timezone`

UTC stamp, local stamp with zone name, and the zone name alone.

```bash
echo "$(ab::time::utc)"       # → 2026-12-13 19:06:26
echo "$(ab::time::local)"     # → 2026-12-13 19:06:26 UTC
echo "$(ab::time::timezone)"  # → UTC
```

---

## Formatting

### `ab::time::format [FMT] [EPOCH]`

Format now (or the given epoch) with a `strftime` pattern (default
`%Y-%m-%d %H:%M:%S`). Works on GNU and BSD `date`.

```bash
echo "$(ab::time::format '%d/%m/%Y')"                 # → 13/12/2026
echo "$(ab::time::format '%Y-%m-%d %H:%M' 1797188786)" # → 2026-12-13 19:06
```

### `ab::time::iso8601 [EPOCH]`

Print ISO-8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`) for now or the given epoch.

```bash
echo "$(ab::time::iso8601)"             # → 2026-12-13T19:06:26Z
echo "$(ab::time::iso8601 1700000000)"  # → 2023-11-14T22:13:20Z
```

### `ab::time::rfc3339`

Print RFC 3339 UTC with explicit offset (`+00:00`).

```bash
echo "$(ab::time::rfc3339)"   # → 2026-12-13T19:06:26+00:00
```

---

## Arithmetic

### `ab::time::add EPOCH AMOUNT [UNIT]` / `ab::time::sub EPOCH AMOUNT [UNIT]`

Shift an epoch by AMOUNT. UNIT (default `seconds`) accepts the prefixes:
`second*`, `minute*`, `hour*`, `day*`, `week*`, `month*` (30 d), `year*`
(365 d) — month/year are fixed-length approximations, not calendar-aware.

```bash
e="$(ab::time::epoch)"
e2="$(ab::time::add "$e" 90 minutes)"
echo "$e2"                                     # → 1797194186 (example run)
echo "$(ab::time::sub "$e2" 1 day)"            # → 1797107786 (example run)
```

### `ab::time::diff FROM TO [UNIT]`

Print `TO − FROM` in the given unit: `seconds` (default) | `minutes` |
`hours` | `days`.

```bash
e="$(ab::time::epoch)"; e2="$(ab::time::add "$e" 90 minutes)"
echo "$(ab::time::diff "$e" "$e2")"             # → 5400
echo "$(ab::time::diff "$e" "$e2" minutes)"     # → 90
```

### `ab::time::is_before A B` / `ab::time::is_after A B`

Predicates on two epochs.

```bash
e="$(ab::time::epoch)"; e2="$(ab::time::add "$e" 90 minutes)"
ab::time::is_before "$e" "$e2" && echo yes || echo no   # → yes
ab::time::is_after  "$e" "$e2" && echo yes || echo no   # → no
```

### `ab::time::parse DATE_STRING`

Convert a date string to epoch seconds (GNU `date -d`, BSD fallback, then
`python3` ISO fallback).

```bash
echo "$(ab::time::parse '2026-12-14T10:00:00')"   # → 1797242400
```

---

## Sleeps

### `ab::time::sleep SECONDS` / `ab::time::sleep_ms MILLISECONDS`

Plain sleep and millisecond-precision sleep (awk converts ms → fractional
seconds).

```bash
ab::time::sleep 1        # one second
ab::time::sleep_ms 50    # fifty milliseconds — verified
```

---

## Named timers

### `ab::time::timer_start [NAME]`

Record a nanosecond stamp under NAME (default `default`).

### `ab::time::timer_stop [NAME]`

Print elapsed **milliseconds** since `timer_start NAME` and clear the stamp.
Prints `0` when no stamp exists (and does not abort under `set -e`).

### `ab::time::timer_elapsed [NAME]`

Same as `timer_stop` but **keeps** the stamp — safe to poll while work is
still running.

```bash
ab::time::timer_start build
sleep 0.15
echo "$(ab::time::timer_stop build)"    # → 154  (≈150 ms + overhead)

ab::time::timer_start api
sleep 0.05
echo "$(ab::time::timer_elapsed api)"   # → 53
ab::time::timer_stop api >/dev/null     # clear the stamp
```

---

## Human durations

### `ab::time::duration_human SECONDS`

Render seconds as `Nd Nh Nm Ns`, skipping zero units.

```bash
echo "$(ab::time::duration_human 90061)"   # → 1d 1h 1m 1s
echo "$(ab::time::duration_human 125)"     # → 2m 5s
```

Pair it with a timer for readable reports:

```bash
ab::time::timer_start job
do_work   # your function
ms="$(ab::time::timer_stop job)"
echo "job took $(ab::time::duration_human $((ms / 1000)))"
```

---

## Function inventory (all 30 exports)

| Function | Kind | Purpose |
| --- | --- | --- |
| `ab::time::now` | printer | local `YYYY-MM-DD HH:MM:SS` |
| `ab::time::now_ms` | printer | epoch milliseconds |
| `ab::time::now_ns` | printer | epoch nanoseconds |
| `ab::time::epoch` | printer | epoch seconds |
| `ab::time::date` | printer | `YYYY-MM-DD` |
| `ab::time::year` | printer | `YYYY` |
| `ab::time::month` | printer | `MM` |
| `ab::time::day` | printer | `DD` |
| `ab::time::hour` | printer | `HH` |
| `ab::time::minute` | printer | `MM` |
| `ab::time::second` | printer | `SS` |
| `ab::time::weekday` | printer | day name |
| `ab::time::utc` | printer | UTC stamp |
| `ab::time::local` | printer | local stamp + zone |
| `ab::time::timezone` | printer | zone name |
| `ab::time::format` | printer | strftime, optional epoch |
| `ab::time::iso8601` | printer | ISO-8601 UTC |
| `ab::time::rfc3339` | printer | RFC 3339 UTC |
| `ab::time::add` | printer | epoch + amount |
| `ab::time::sub` | printer | epoch − amount |
| `ab::time::diff` | printer | TO−FROM in unit |
| `ab::time::is_before` | predicate | A < B |
| `ab::time::is_after` | predicate | A > B |
| `ab::time::parse` | printer | string → epoch |
| `ab::time::sleep` | action | sleep seconds |
| `ab::time::sleep_ms` | action | sleep milliseconds |
| `ab::time::timer_start` | action | start named timer |
| `ab::time::timer_stop` | printer | elapsed ms, clears |
| `ab::time::timer_elapsed` | printer | elapsed ms, keeps |
| `ab::time::duration_human` | printer | human duration |

---

## Related modules

- [`bench`](bench.md) — statistical benchmarking built on timers.
- [`validate`](validate.md) — `is_date`/`is_time` shape checks.
- [`task`](task.md) — run work in the background and measure/wait on it.
- [`retry`](retry.md) — bounded retries with delays between attempts.
