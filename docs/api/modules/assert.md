# assert — Testing & Assertion Framework

**العربية | [Arabic](assert.ar.md)**

The `assert` module is a complete TAP-capable testing framework in pure
bash: 14 value assertions, 7 command/file assertions, nested suites,
skip/TODO markers, a human report and a TAP v13 report, plus bail and
verbose modes. It powers the framework's own test suites.

```bash
ab::import assert
```

> **Accuracy note (2026-12-16, AstraBash 2.3.20).** This page documents the
> **real** `assert` API — all **36** exported functions, every example
> executed before publication (`scripts/verify_ansi_assert_docs.sh`,
> 114 assertions). The previous version of this page documented a fictional
> API (`ab::assert::arr_contains`, `ab::assert::arr_length`,
> `ab::assert::between`, `ab::assert::exit_code`, `ab::assert::fail`,
> `ab::assert::file_not_exists`, `ab::assert::ge`, `ab::assert::le`,
> `ab::assert::match`, `ab::assert::not_match`, `ab::assert::section`,
> `ab::assert::summary`) — none of those exist. See
> ["What does NOT exist"](#what-does-not-exist) and the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page — the counting model.** Every assertion takes a
> **name as its first argument** (shown on failure). A passing assertion
> increments the internal passed counter and prints **nothing** in the
> default (non-verbose) mode. A failing assertion increments the failed
> counter, prints a `✖ FAIL` block to stdout, and **returns 1** — so under
> `set -e` you must protect expected failures (`... || true`) or run them
> in a subshell. `report` prints the summary block and **returns the number
> of failures**, which is the standard way to end a test script.

---

## Quick start

A complete, copy-paste-runnable test script:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # adjust to your checkout
ab::import assert

tmpdir="$(mktemp -d)"
printf 'port=8080\n' > "${tmpdir}/config.ini"

ab::assert::suite_begin "my-app tests"

# --- value assertions -------------------------------------------------
ab::assert::eq "greeting" "hello" "$(echo hello)"
ab::assert::ne "different ids" "a" "b"
ab::assert::contains "config mentions port" "$(cat "${tmpdir}/config.ini")" "8080"
ab::assert::matches "id format" "user_123" '^[a-z]+_[0-9]+$'
ab::assert::gt "enough budget" 500 100

# --- command assertions ------------------------------------------------
ab::assert::exits_ok "config readable" cat "${tmpdir}/config.ini"
ab::assert::output_eq "file content" "port=8080" cat "${tmpdir}/config.ini"
ab::assert::file_exists "fixture produced" "${tmpdir}/config.ini"

# --- expected failure must be protected under set -e --------------------
(ab::assert::eq "deliberate fail" "a" "b") || true

ab::assert::suite_end

rm -rf "${tmpdir}"
ab::assert::report          # prints the block below and returns failures
# ══ Test Results ══
#   Passed:  8
#   Failed:  1
#
#   Failed tests:
#     ✖ 9: deliberate fail
```

```bash
# CI mode — TAP output for the test runner:
ab::assert::tap_report
# TAP version 13
# 1..9
# # passed: 8
# # failed: 1
# # skipped: 0
```

---

## Core API

### Value assertions — comparison, emptiness, regex, numbers

All take the test name first, then the values. Each returns 0 on pass, 1 on
fail (after printing the `✖ FAIL` block with expected/got lines).

| Function | Passes when |
|---|---|
| `ab::assert::eq NAME EXPECTED ACTUAL` | `EXPECTED == ACTUAL` (string equality) |
| `ab::assert::ne NAME EXPECTED ACTUAL` | the two strings differ |
| `ab::assert::null NAME VALUE` | `VALUE` is empty (`-z`) |
| `ab::assert::not_null NAME VALUE` | `VALUE` is non-empty (`-n`) |
| `ab::assert::empty NAME VALUE` | alias of `null` |
| `ab::assert::not_empty NAME VALUE` | alias of `not_null` |
| `ab::assert::contains NAME HAYSTACK NEEDLE` | `HAYSTACK` contains `NEEDLE` (glob `*NEEDLE*`) |
| `ab::assert::not_contains NAME HAYSTACK NEEDLE` | `HAYSTACK` does not contain `NEEDLE` |
| `ab::assert::matches NAME STR PATTERN` | `STR` matches the ERE `PATTERN` (`=~`) |
| `ab::assert::not_matches NAME STR PATTERN` | `STR` does not match `PATTERN` |
| `ab::assert::gt NAME A B` | arithmetic `A > B` |
| `ab::assert::lt NAME A B` | arithmetic `A < B` |
| `ab::assert::gte NAME A B` | arithmetic `A >= B` (equality passes) |
| `ab::assert::lte NAME A B` | arithmetic `A <= B` (equality passes) |

```bash
ab::assert::reset
ab::assert::eq "two equals two" "2" "2"          # silent, rc 0
echo "$(ab::assert::passed)"                     # → 1

ab::assert::eq "mismatch" "a" "b"                # rc 1 and prints:
#   ✖ FAIL  mismatch
#          Expected: a
#          Got:      b

ab::assert::ne "different" "a" "b"               # rc 0
ab::assert::null "empty" ""                      # rc 0
ab::assert::not_null "value" "hello"             # rc 0
ab::assert::empty "empty2" ""                    # rc 0 (alias)
ab::assert::not_empty "value2" "hello"           # rc 0 (alias)
ab::assert::contains "has world" "hello world" "world"      # rc 0
ab::assert::not_contains "no xyz" "hello world" "xyz"       # rc 0
ab::assert::matches "id" "user_123" '^[a-z]+_[0-9]+$'       # rc 0
ab::assert::not_matches "no digits" "hello" '^[0-9]+$'      # rc 0
ab::assert::gt "10>5" 10 5                       # rc 0
ab::assert::lt "3<7" 3 7                         # rc 0
ab::assert::gte "5>=5" 5 5                       # rc 0
ab::assert::lte "5<=5" 5 5                       # rc 0
```

> **Regex quoting.** `matches` expands `PATTERN` unquoted inside
> `[[ str =~ pattern ]]` — pass the pattern as a single quoted word:
> `ab::assert::matches "id" "user_123" '^[a-z]+_[0-9]+$'`.

### Command assertions — `true` / `false`

`ab::assert::true NAME CMD…` passes when CMD exits 0;
`ab::assert::false NAME CMD…` passes when CMD exits non-zero. STDERR of the
command is discarded in both.

```bash
ab::assert::true  "hostname file exists"  test -f /etc/hostname
ab::assert::false "missing file"          test -f /nonexistent-file-xyz
ab::assert::true  "service responds"      curl -sf http://localhost:8080/health
```

### File & command assertions

| Function | Passes when |
|---|---|
| `ab::assert::file_exists NAME PATH` | `PATH` exists and is a regular file |
| `ab::assert::dir_exists NAME PATH` | `PATH` exists and is a directory |
| `ab::assert::cmd_exists NAME CMD` | `CMD` is found in `PATH` (`command -v`) |
| `ab::assert::exits_ok NAME CMD…` | CMD exits 0 (all output discarded) |
| `ab::assert::exits_fail NAME CMD…` | CMD exits non-zero (all output discarded) |
| `ab::assert::output_eq NAME EXPECTED CMD…` | CMD's stdout equals `EXPECTED` exactly |
| `ab::assert::output_contains NAME NEEDLE CMD…` | CMD's stdout contains `NEEDLE` |

`output_eq` / `output_contains` are **set -e safe for failing commands**
(2.3.23): when CMD itself exits non-zero, the capture survives, the
comparison still runs, and the mismatch is recorded as a normal failed
assertion (`✖ FAIL` + `Expected:` message, rc=1). Earlier versions aborted
the caller at the raw capture assignment under `set -e`.

```bash
touch /tmp/artifact.txt; mkdir -p /tmp/build
ab::assert::file_exists "artifact" /tmp/artifact.txt    # rc 0
ab::assert::dir_exists "build dir" /tmp/build           # rc 0
ab::assert::cmd_exists "bash" bash                      # rc 0
ab::assert::cmd_exists "nope" nosuchcmd-xyz             # rc 1 and prints:
#   ✖ FAIL  nope
#          Expected: command exists: nosuchcmd-xyz
#          Got:      not found in PATH

ab::assert::exits_ok "true" true                        # rc 0
ab::assert::exits_fail "false" false                    # rc 0
ab::assert::output_eq "echo hello" "hello" echo hello   # rc 0
ab::assert::output_contains "ell" ell echo hello        # rc 0

# A FAILING command is recorded as a failed assertion — never an abort:
ab::assert::output_eq "t1" "hello" false 2>/dev/null || echo "rc=$?"
#   ✖ FAIL  t1
#          Expected: hello
#          Got:      ''
# rc=1
```

```bash
# The killer feature: assert on the OUTPUT of your own script.
ab::assert::output_eq "version flag" "2.3.20" ./myapp --version
ab::assert::output_contains "has summary" "TOTAL" ./myapp report
```

### Suites — `ab::assert::suite_begin NAME` / `ab::assert::suite_end`

`suite_begin` pushes the name onto a suite stack and prints the name **bold
and indented by nesting depth** (two spaces per level, depth 1 flush-left).
`suite_end` pops the stack and prints nothing.

```bash
ab::assert::suite_begin "DB tests"
ab::assert::suite_begin "users table"
ab::assert::eq "row count" "5" "5"
ab::assert::suite_end
ab::assert::suite_end
```

Output bytes (verified with `od -c` — the 2.3.20 release fixed suite headers
that previously printed literal `\033[1m` text instead of real ESC bytes):

```
\n ESC[1m DB tests ESC[0m \n
\n␣␣ESC[1m users table ESC[0m \n
```

### Named test blocks — `ab::assert::test NAME CMD…`

Runs CMD (a command or a function call **in the current shell**), propagates
CMD's exit code, and — in verbose mode — prints `▶ NAME` first. It records
**nothing by itself**: the assertions you call inside it do the counting.

```bash
ab::assert::test "counter increments" bash_compile_and_check
ab::assert::test "inner assertions" ab::assert::eq "inner" x x   # the inner eq counts
(ab::assert::test "failing block" false) >/dev/null 2>&1 || true   # rc 1 propagates
```

> **Functions must be called directly** —
> `ab::assert::test "t" ab::assert::eq inner x x` works, but wrapping in
> `bash -c '…'` spawns a child shell that **does not have the module's
> functions** and fails with rc 127.

### Skip and TODO markers

```bash
ab::assert::skip "slow network test" "not ready yet"
#   ○ SKIP  slow network test (not ready yet)

ab::assert::todo "planned feature"
#   ◌ TODO  planned feature
```

`skip` increments the skipped counter; `todo` increments an internal TODO
counter; both increment the total test number that `tap_report` plans with
(`1..N`).

### Reports

`ab::assert::report` prints the human summary and **returns the failure
count** (the standard `exit` signal for a test script):

```
══ Test Results ══
  Passed:  2
  Failed:  0
  Skipped: 1
  TODO:    1
```

```bash
# The standard ending:
ab::assert::report
# rc == number of failures — under set -e a failing suite stops here.
```

`ab::assert::tap_report` prints a TAP v13 header, the plan line `1..N`
(N = passed + failed + skipped + todo) and `# passed/failed/skipped`
comments:

```
TAP version 13
1..4
# passed: 2
# failed: 0
# skipped: 1
```

> `tap_report` does **not** print per-test `ok`/`not ok` lines and does not
> include a TODO comment — it is a summary reporter, not a full TAP stream.

### Counters — `ab::assert::passed` / `ab::assert::failed` / `ab::assert::skipped`

Print the counters (useful for custom summaries):

```bash
echo "passed=$(ab::assert::passed) failed=$(ab::assert::failed) skipped=$(ab::assert::skipped)"
```

### Configuration — `ab::assert::set_bail N` / `ab::assert::set_verbose N`

| Call | Effect |
|---|---|
| `ab::assert::set_bail 1` | on the **first failure**, print the report to stderr and `exit 1` — the whole process stops |
| `ab::assert::set_bail 0` | default — failures are recorded, the script continues |
| `ab::assert::set_verbose 1` | passing assertions print `✔ PASS name`; test blocks print `▶ name` |
| `ab::assert::set_verbose 0` | default — passes are silent |

```bash
# bail mode kills the process on first failure (run via a subshell here):
(ab::assert::set_bail 1; ab::assert::eq "first" a b)   # → prints report, exits 1

# verbose passes:
ab::assert::set_verbose 1
ab::assert::eq "visible" x x        #   ✔ PASS  visible
ab::assert::set_verbose 0
ab::assert::eq "invisible" x x      # (prints nothing)
```

### `ab::assert::reset`

Zero all counters, clear the failure list and the suite stack. Call it
between independent test groups:

```bash
ab::assert::reset   # passed=0 failed=0 skipped=0 todo=0 test_num=0
```

---

## Complete runnable example — testing a real script

```bash
#!/usr/bin/env bash
# test_myapp.sh — run with: bash test_myapp.sh
# Builds a tiny mock app in a temp dir, then tests its CLI contract.
set -euo pipefail
source /path/to/astrabash.sh
ab::import assert

appdir="$(mktemp -d)"
cat > "${appdir}/myapp" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --help)    echo "usage: myapp [--help] [--version]" ;;
  --version) echo "1.4.2" ;;
  stats)     echo "records: 42" ;;
  init)      mkdir -p "${MYAPP_HOME:-$HOME/.myapp}" && printf '{}' > "${MYAPP_HOME:-$HOME/.myapp}/config.json" ;;
  *)         exit 2 ;;
esac
EOF
chmod +x "${appdir}/myapp"

ab::assert::suite_begin "myapp CLI"

# --help exits 0 and mentions usage
ab::assert::exits_ok "help flag" "${appdir}/myapp" --help
ab::assert::output_contains "help text" "usage" "${appdir}/myapp" --help

# version format X.Y.Z
ver="$("${appdir}/myapp" --version)"
ab::assert::matches "version format" "$ver" '^[0-9]+\.[0-9]+\.[0-9]+$'

# config file was produced and has JSON braces
export MYAPP_HOME="${appdir}/home"          # keep the test sandboxed
"${appdir}/myapp" init >/dev/null
ab::assert::file_exists "config created" "${MYAPP_HOME}/config.json"
ab::assert::output_contains "json braces" "{" cat "${MYAPP_HOME}/config.json"

# numeric sanity
ab::assert::output_contains "records loaded" "42" "${appdir}/myapp" stats

ab::assert::suite_end
ab::assert::report
rm -rf "${appdir}"
```

## Complete runnable example — strict CI mode

```bash
#!/usr/bin/env bash
# ci_tests.sh — stop at the first failure, verbose progress, TAP at the end
set -euo pipefail
source /path/to/astrabash.sh
ab::import assert

ab::assert::set_bail 1       # first failure = report to stderr + exit 1
ab::assert::set_verbose 1    # show every PASS line

ab::assert::suite_begin "ci"
ab::assert::cmd_exists "bash available" bash
ab::assert::exits_ok "true works" true
ab::assert::output_eq "smoke output" "OK" echo OK
ab::assert::suite_end
# In a real CI pipeline, replace the commands above with your own:
#   ab::assert::exits_ok "unit tests" bash tests/unit.sh
```

---

## Golden rules

1. **Name every assertion** — the name is the first argument and the only
   thing you see when a suite fails three days later.
2. **Protect expected failures under `set -e`** — wrap in a subshell with
   `|| true`, or the first `rc 1` kills your test script.
3. **End with `ab::assert::report`** — its return value IS your exit code;
   never `exit 0` by hand after a failing suite.
4. **`reset` between independent groups** — counters are global module
   state; stale numbers produce lying summaries.
5. **Call functions directly in `test` blocks** — `bash -c '…'` children do
   not inherit module functions (rc 127).
6. **`set_bail 1` is for CI, not for local runs** — locally you usually want
   the full report; in CI you want the first failure immediately.

---

## What does NOT exist

These names appear in older examples and AI-generated snippets. They are
**not part of the framework** — calling any of them fails. The verified
replacements are in parentheses:

| Ghost | Reality |
|---|---|
| `ab::assert::ge NAME A B` | `ab::assert::gte NAME A B` |
| `ab::assert::le NAME A B` | `ab::assert::lte NAME A B` |
| `ab::assert::between NAME V MIN MAX` | `ab::assert::gte … && ab::assert::lte …` (two assertions) |
| `ab::assert::exit_code NAME N CMD…` | `ab::assert::exits_ok` / `ab::assert::exits_fail` (only 0/non-0 checks exist) |
| `ab::assert::file_not_exists NAME PATH` | `! [[ -f $PATH ]]` yourself (no negated file assert) |
| `ab::assert::arr_contains NAME ARR VALUE` | loop with `ab::assert::contains`, or `ab::arr::contains` + `ab::assert::true` |
| `ab::assert::arr_length NAME ARR N` | `ab::assert::eq NAME "$N" "${#ARR[@]}"` |
| `ab::assert::match NAME STR PATTERN` | `ab::assert::matches` (note the *es*) |
| `ab::assert::not_match NAME STR PATTERN` | `ab::assert::not_matches` |
| `ab::assert::section TITLE` | `ab::assert::suite_begin TITLE` / `ab::assert::suite_end` |
| `ab::assert::summary` | `ab::assert::report` (human) / `ab::assert::tap_report` (TAP) |
| `ab::assert::fail NAME` | no direct force-fail — call `ab::assert::eq NAME want got` with known-different values |

See the [accuracy audit](../accuracy-audit.md) for the methodology.

---

## See Also

- [arr module](arr.md) — array helpers used inside array assertions
- [ansi module](ansi.md) — the escape sequences behind the colored output
- [test guide](../../testing/guide.md) — the framework's own test suite
  entry point that consumes this module
