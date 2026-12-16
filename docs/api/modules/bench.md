# bench — Micro-benchmarking

**العربية | [Arabic](bench.ar.md)**

The `bench` module measures how long commands and functions take: single-shot
timing in milliseconds or nanoseconds, multi-iteration statistics
(min/max/avg/stddev), A/B comparison, warm-up runs, and a baseline/assert
pair for regression gates. Everything is integer milliseconds — no external
profiler, no `bc`, no `python` needed.

```bash
ab::import bench
```

> **Accuracy note (2026-12-17, AstraBash 2.3.22).** This page documents the
> **real** `bench` API — all **9** exported functions, every example executed
> before publication (`scripts/verify_bench_cli_docs.sh`). The previous
> version of this page documented a fictional API (`ab::bench::boot_modes`,
> `ab::bench::compare_all`, `ab::bench::export`, `ab::bench::get_stat`,
> `ab::bench::run_bash`, `ab::bench::start_timer`, `ab::bench::stop_timer`,
> `ab::bench::time`, `ab::bench::time_block`) — none of those exist. See
> ["What does NOT exist"](#what-does-not-exist) and the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page — the swallowing contract.** `time_ms`, `time_ns`,
> `run`, `report`, `warmup`, `baseline` and `assert_faster` all execute your
> command with its **stdout and stderr discarded** and its **exit code
> ignored** (`|| true`). They always return 0 themselves (the two exceptions:
> `stats` with no values returns 1, and `assert_faster` returns 1 on
> regression or missing baseline). If you need the command's output, run the
> command yourself and time it with `time_ms bash -c '…'` — the timing is
> what these functions produce, never the payload.

---

## Quick start

A complete, copy-paste-runnable script:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # adjust to your checkout
ab::import bench

work() {
  local total=0
  local i
  for ((i = 0; i < 2000; i++)); do
    total=$((total + i))
  done
}

# 1. Time one call (prints elapsed milliseconds, nothing else)
ms="$(ab::bench::time_ms work)"
echo "work took ${ms}ms"

# 2. Statistics over 5 runs
ab::bench::run "work" 5 work
# [bench] work  iters=5  min=4ms  max=9ms  avg=5ms  total=27ms

# 3. Per-iteration report
ab::bench::report "work" 3 work
# [bench] Running: work  (3 iterations)
#   run   1: 5ms
#   run   2: 5ms
#   run   3: 4ms
# [bench::stats] work  n=3  min=4ms  max=5ms  avg=4ms  stddev=~0ms

# 4. Regression gate: the optimized rewrite must stay under the old code
old_impl() { sleep 0.05; }                 # the previous version, kept for reference
new_impl() { true; }                       # the optimized rewrite
ab::bench::baseline "old-impl" old_impl    # stderr: [bench::baseline] old-impl = 52ms
ab::bench::assert_faster "old-impl" new_impl
# [bench::assert_faster] PASS: old-impl took 0ms <= baseline 52ms
```

---

## Core API

### Single-shot timing — `ab::bench::time_ms` / `ab::bench::time_ns`

| Function | Signature | Prints |
|---|---|---|
| `ab::bench::time_ms` | `CMD [ARGS…]` | elapsed **milliseconds** (integer) |
| `ab::bench::time_ns` | `CMD [ARGS…]` | elapsed **nanoseconds** (integer) |

Both discard the command's output and exit code; both use `EPOCHREALTIME`
internally on bash ≥ 5 (sub-millisecond resolution) and fall back to
`date +%s%N` elsewhere.

```bash
ms="$(ab::bench::time_ms sleep 0.05)"      # → e.g. 52
ns="$(ab::bench::time_ns sleep 0.05)"      # → e.g. 51706000
echo "elapsed = $(ab::bench::time_ms echo hi)ms"   # the command's stdout ("hi") is discarded
```

### Statistics over many runs — `ab::bench::run NAME ITERATIONS CMD [ARGS…]`

Runs the command `ITERATIONS` times, printing one colored summary line:

```bash
ab::bench::run "sleeper" 3 sleep 0.01
# [bench] sleeper  iters=3  min=11ms  max=12ms  avg=11ms  total=35ms
```

Fields: `min` / `max` / `avg` (integer mean) / `total`. The line goes to
**stdout** and always ends rc 0. Two honest edge cases:

- `ITERATIONS=0` prints the sentinel `min=999999999ms` (the pre-loop min is
  never replaced) with `avg=0ms` — treat it as "no data", don't parse `min`.
- The command's own failures are swallowed (`|| true`), so a broken command
  benchmarks as "fast", not as an error.

Usage gate (2.3.23): fewer than 2 arguments or a non-numeric `ITERATIONS`
prints `[bench::run] usage: …` / `[bench::run] ITERATIONS must be a number`
to stderr and returns 1 — instead of the raw `$2: unbound variable` death
earlier versions produced under `set -u`.

### Warm-up — `ab::bench::warmup ITERATIONS CMD [ARGS…]`

Runs the command `ITERATIONS` times with **no output at all** — for warming
caches/bytecode before the measured `run`:

```bash
ab::bench::warmup 2 true && echo "warmed, rc 0"
```

Same usage gate as `run`: missing arguments or a non-numeric `ITERATIONS`
print a usage line to stderr and return 1 (2.3.23).

### A/B comparison — `ab::bench::compare NAME_A CMD_A NAME_B CMD_B [ITERATIONS]`

Runs both commands `ITERATIONS` times (default **10**) alternating A, B per
iteration, then prints both averages and who won:

```bash
fast_impl() { true; }
slow_impl() { sleep 0.02; }
ab::bench::compare "fast" fast_impl "slow" slow_impl 3
# [bench::compare]  iters=3
#   fast                   avg=0ms  total=2ms
#   slow                   avg=21ms  total=65ms
#   fast is faster by ~100%
```

Equal averages print `Both are equal` (yellow). The winner line computes
`(loser - winner) * 100 / loser` as an integer percentage. Fewer than 4
arguments or a non-numeric `ITERATIONS` print
`[bench::compare] usage: …` to stderr and return 1 (2.3.23).

> **`CMD_A`/`CMD_B` must be a single word** — a function name or an
> executable. The compare loop calls `ab::bench::time_ms "${cmd_a}"` with the
> whole string quoted, so `ab::bench::compare a "echo hello" b "echo world"`
> looks for a command literally named `echo hello`, finds nothing, and —
> because of the swallowing contract — silently "benchmarks" nothing at
> ~0ms and prints `Both are equal`. To compare implementations that take
> arguments, wrap each in a zero-argument function, as in the example above.

### Statistics for raw values — `ab::bench::stats NAME VALUE…`

Computes min/max/avg/**stddev** over raw integer millisecond values you
already collected (this is what `report` calls internally). With **no
values it returns 1**:

```bash
ab::bench::stats "sample" 10 20 30
# [bench::stats] sample  n=3  min=10ms  max=30ms  avg=20ms  stddev=~8ms

ab::bench::stats "empty"; echo "rc=$?"    # → rc=1 (no values)
```

`stddev` is an integer square root (Newton's method) of the integer variance
— accurate enough for gating, not for scientific reporting.

### Verbose per-iteration report — `ab::bench::report NAME ITERATIONS CMD [ARGS…]`

Like `run` but prints each iteration and a `stats` footer:

```bash
ab::bench::report "loop" 3 true
# [bench] Running: loop  (3 iterations)
#   run   1: 1ms
#   run   2: 1ms
#   run   3: 1ms
# [bench::stats] loop  n=3  min=1ms  max=1ms  avg=1ms  stddev=~0ms
```

Same usage gate as `run`: fewer than 2 arguments or a non-numeric
`ITERATIONS` print `[bench::report] usage: …` to stderr and return 1 (2.3.23).

### Baseline registration — `ab::bench::baseline NAME CMD [ARGS…]`

Times the command once and stores the milliseconds in the module's global
map `_AB_BENCH_BASELINES[NAME]`. The confirmation line goes to **stderr**
(stdout stays clean):

```bash
ab::bench::baseline "myop" true
# stderr: [bench::baseline] myop = 1ms
```

Fewer than 2 arguments print `[bench::baseline] usage: …` to stderr and
return 1 (2.3.23).

### Regression gate — `ab::bench::assert_faster NAME CMD [ARGS…]`

Times the command once and compares against the stored baseline:

| Situation | Output | rc |
|---|---|---|
| elapsed ≤ baseline | `[bench::assert_faster] PASS: NAME took Xms <= baseline Yms` (stdout) | 0 |
| elapsed > baseline | `FAIL: NAME took Xms > baseline Yms` (stderr) | 1 |
| no such baseline | `[bench::assert_faster] no baseline for NAME` (stderr) | 1 |
| fewer than 2 arguments | `[bench::assert_faster] usage: …` (stderr, 2.3.23) | 1 |

```bash
ab::bench::baseline "myop" true
ab::bench::assert_faster "myop" true          # PASS, rc 0

ab::bench::baseline "tight" true              # baseline recorded 0ms
(ab::bench::assert_faster "tight" "sleep0.05x") 2>/dev/null; echo "rc=$?"
# FAIL: tight took 1ms > baseline 0ms
# rc=1

ab::bench::assert_faster "never-registered" true 2>/dev/null; echo "rc=$?"
# no baseline for never-registered
# rc=1
```

> **Timing is wall-clock and integer-rounded.** A trivial command measures
> 0–2ms, so a baseline of `0ms` makes almost any later run "slower" — set
> baselines from realistic work (like `run`/`report` averages), and treat
> 1–2ms deltas as noise, not regressions.

---

## Complete runnable example — a performance regression gate

```bash
#!/usr/bin/env bash
# bench_gate.sh — fail CI when a function becomes slower than its baseline
set -euo pipefail
source /path/to/astrabash.sh
ab::import bench

serialize() {                     # the function under test
  local out="" i
  for ((i = 1; i <= 300; i++)); do out+="${i},"; done
  printf '%s' "${out}" >/dev/null
}

# Warm up, measure honestly, record the baseline from the measured MAXIMUM
# with a 2x margin — a gate seeded from a single cold shot or a bare average
# flakes when the next run lands above the mean.
ab::bench::warmup 3 serialize
summary="$(ab::bench::run "serialize" 10 serialize)"
max="${summary##*max=}"; max="${max%%ms*}"
_AB_BENCH_BASELINES["serialize"]="$((max * 2))"   # honest baseline + margin

# Regression gate: the same workload must stay within the baseline.
if ab::bench::assert_faster "serialize" serialize; then
  echo "serialize is within baseline — gate passed"
else
  echo "serialize regressed — gate failed" >&2
  exit 1
fi
```

## Complete runnable example — comparing two implementations

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import bench

# Two word-counting implementations. compare needs zero-argument functions,
# so the input is fixed inside each.
count_case() {
  local s="The Quick Brown Fox"
  [[ "${s}" == *"Fox"* ]] && echo "${s}"
}
count_glob() {
  local s="The Quick Brown Fox"
  [[ "${s}" == *F*x* ]] && echo "${s}"
}

ab::bench::warmup 5 count_case
ab::bench::warmup 5 count_glob
ab::bench::compare "case-match" count_case "glob-match" count_glob 50
```

---

## Golden rules

1. **`compare` takes single-word commands.** Anything with arguments must be
   wrapped in a function first — otherwise the run is silently empty (see
   the swallowing contract).
2. **Output and exit code of the timed command are always discarded.** If
   the command must succeed for the benchmark to be meaningful, check it
   separately (`ab::bench::time_ms` cannot tell you the command failed).
3. **Baseline from a margin, not one cold shot.** A cold first run of
   `baseline` on a sub-millisecond command stores `0ms` and every later
   assert fails. Measure with `run`/`report`, then seed
   `_AB_BENCH_BASELINES[NAME]` with the measured **maximum × 2** (or another
   margin you can defend) — a bare average flakes when the next run lands
   above the mean.
4. **1–2ms is noise.** Integer millisecond wall-clock timing on a loaded
   machine jitters by ±2ms; gate on workloads that take ≥ 10ms or run
   several iterations and compare averages yourself with `stats`.
5. **`stats` with no values returns 1** — protect it under `set -e` when
   your value list can be empty (`ab::bench::stats "x" "${vals[@]:-}" || true`).

---

## What does NOT exist

These names appear in older examples and AI-generated snippets. They are
**not part of the framework** — calling any of them fails. The verified
replacement is in parentheses:

| Ghost | Reality |
|---|---|
| `ab::bench::time CMD…` | `ab::bench::time_ms CMD…` (note the `_ms`) |
| `ab::bench::time_block LABEL` | no start/stop block timer — capture `ab::bench::time_ms` before/after yourself |
| `ab::bench::start_timer NAME` / `ab::bench::stop_timer NAME` | no named timers — use `baseline`/`assert_faster`, or `time_ms` twice |
| `ab::bench::run_bash NAME N SCRIPT` | wrap the script: `ab::bench::run NAME N bash -c 'SCRIPT'` |
| `ab::bench::compare_all ITERATIONS FN…` | call `ab::bench::compare` pairwise |
| `ab::bench::get_stat NAME STAT` | parse the `run`/`stats` line yourself (`avg="${line##*avg=}"`) |
| `ab::bench::export NAME FILE [FORMAT]` | no export — redirect the printed lines to a file |
| `ab::bench::boot_modes` | no such benchmark — see [for-ai-models.md](../../for-ai-models.md) for the five boot modes |

See the [accuracy audit](../accuracy-audit.md) for the methodology.

---

## See Also

- [time module](time.md) — timestamps, sleeps and duration formatting
- [math module](math.md) — the arithmetic behind the statistics
- [assert module](assert.md) — the assertion framework this module pairs with in CI gates
- [Performance guide](../../performance/index.md) — profiling the framework's own boot
