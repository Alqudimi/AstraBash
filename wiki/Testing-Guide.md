# Testing Guide

> Complete guide to running, writing, and debugging AstraBash tests.
> Covers the test infrastructure, test patterns, CI integration, and common pitfalls.

---

## Table of Contents

- [Running Tests](#running-tests)
- [Test Suite Structure](#test-suite-structure)
- [Writing Tests](#writing-tests)
- [Test Helpers Reference](#test-helpers-reference)
- [Testing Async Tasks](#testing-async-tasks)
- [Testing Locks](#testing-locks)
- [Testing Plugins](#testing-plugins)
- [Testing Error Handling](#testing-error-handling)
- [Testing Cross-Shell Compatibility](#testing-cross-shell-compatibility)
- [CI Integration](#ci-integration)
- [Common Mistakes](#common-mistakes)
- [Debugging Failing Tests](#debugging-failing-tests)

---

## Running Tests

```bash
# Full test suite (40+ files, 1517+ assertions)
make test

# Health gate (162 assertions, all subsystems)
make test-health

# Runtime subsystems only
make test-runtime

# Specific module
bash tests/modules/test_str.sh
bash tests/modules/test_task.sh

# All module tests
make test-modules

# With timeout (for CI)
timeout 120 make test

# Benchmarks
make benchmark
make bench-advanced

# Full QA pipeline (lint + validate + namespaces + tests + health)
make qa
```

### Expected Results

```
Tests passed: 1517+
Tests failed: 0
Exit code: 0
```

If any test fails, the test file exits with code 1 and `make test` fails the build.

---

## Test Suite Structure

```
tests/
├── runner.sh                   ← main test runner
├── health/
│   └── test_health.sh          ← 162 health assertions (runtime gate)
├── runtime/
│   ├── test_compat.sh
│   ├── test_registry.sh
│   ├── test_cache.sh
│   ├── test_events.sh
│   ├── test_lock.sh
│   ├── test_signal.sh
│   └── test_autoload.sh
└── modules/
    ├── test_str.sh
    ├── test_arr.sh
    ├── test_task.sh
    ├── test_log.sh
    └── ... (one file per module)
```

Each test file:
- Boots AstraBash with `AB_PLUGINS_ENABLED=0` (plugins disabled for isolation)
- Imports the module(s) being tested
- Runs assertions using the test helper functions
- Exits 0 on all pass, exits 1 on any failure
- Is self-contained (no shared state between files)

---

## Writing Tests

### Minimal Test File

```bash
#!/usr/bin/env bash
set -euo pipefail

# ── Setup ─────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# ALWAYS disable plugins in tests — prevents interference
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

ab::import str   # import module(s) under test

# ── Test helpers ──────────────────────────────────────────────────────────────
TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() {
  TESTS_FAILED=$(( TESTS_FAILED + 1 ))
  printf '  \033[0;31m✖\033[0m %s\n' "$1"
  [[ -n "${2:-}" ]] && printf '    expected: %s\n' "$2"
  [[ -n "${3:-}" ]] && printf '    got:      %s\n' "$3"
}
_t_eq()    { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_ne()    { [[ "$2" != "$3" ]] && _t_ok "$1" || _t_fail "$1" "!= $2" "$3"; }
_t_true()  { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "exit 0" "exit non-zero"; fi; }
_t_false() { local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "exit non-zero" "exit 0"; fi; }
_t_contains() { [[ "$2" == *"$3"* ]] && _t_ok "$1" || _t_fail "$1" "contains '$3'" "$2"; }
_t_hdr()   { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ── Tests ─────────────────────────────────────────────────────────────────────

_t_hdr "ab::str::trim"
_t_eq  "trims leading spaces"  "hello"        "$(ab::str::trim "   hello")"
_t_eq  "trims trailing spaces" "hello"        "$(ab::str::trim "hello   ")"
_t_eq  "trims both sides"      "hello world"  "$(ab::str::trim "  hello world  ")"
_t_eq  "empty string"          ""             "$(ab::str::trim "")"
_t_eq  "no-op on clean string" "hello"        "$(ab::str::trim "hello")"

_t_hdr "ab::str::upper"
_t_eq  "lowercase to upper"   "HELLO"    "$(ab::str::upper "hello")"
_t_eq  "mixed case"           "HELLO"    "$(ab::str::upper "HeLLo")"
_t_eq  "already upper"        "HELLO"    "$(ab::str::upper "HELLO")"
_t_eq  "empty string"         ""         "$(ab::str::upper "")"
_t_eq  "with numbers"         "HELLO123" "$(ab::str::upper "hello123")"

_t_hdr "module state"
_t_true "str is loaded" ab::registry::is_loaded "str"

# ── Results ───────────────────────────────────────────────────────────────────
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed: %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed: %d\n\033[0m' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

---

## Test Helpers Reference

| Helper | Usage | Description |
|---|---|---|
| `_t_ok "name"` | `_t_ok "test name"` | Record a pass |
| `_t_fail "name" [expected] [got]` | `_t_fail "name" "1" "2"` | Record a failure |
| `_t_eq "name" expected got` | `_t_eq "x" "1" "${val}"` | Assert equality |
| `_t_ne "name" unexpected got` | `_t_ne "x" "1" "${val}"` | Assert inequality |
| `_t_true "name" cmd [args]` | `_t_true "loaded" ab::registry::is_loaded str` | Assert exit 0 |
| `_t_false "name" cmd [args]` | `_t_false "empty" ab::str::contains "" "x"` | Assert exit non-zero |
| `_t_contains "name" haystack needle` | `_t_contains "has x" "${out}" "hello"` | Assert substring |
| `_t_hdr "section"` | `_t_hdr "Trim tests"` | Print section header |

### Adding Custom Helpers

```bash
# Assert exit code
_t_exits() {
  local name="$1" expected_code="$2"; shift 2
  local actual_code=0
  "$@" 2>/dev/null || actual_code=$?
  _t_eq "${name}" "${expected_code}" "${actual_code}"
}

# Assert output matches regex
_t_matches() {
  local name="$1" pattern="$2" got="$3"
  if [[ "${got}" =~ ${pattern} ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "matches /${pattern}/" "${got}"
  fi
}

# Assert output is empty
_t_empty() {
  local name="$1" got="$2"
  [[ -z "${got}" ]] && _t_ok "${name}" || _t_fail "${name}" "(empty)" "${got}"
}

# Assert numeric greater than
_t_gt() {
  local name="$1" a="$2" b="$3"
  (( a > b )) && _t_ok "${name}" || _t_fail "${name}" "> ${b}" "${a}"
}
```

---

## Testing Async Tasks

The most common mistake: using `$()` to capture task IDs.

```bash
ab::import task

_t_hdr "ab::task::run_async"

# ✅ CORRECT: direct call, capture _AB_TASK_LAST_ID immediately
ab::task::run_async echo "hello"
TID="${_AB_TASK_LAST_ID}"   # MUST be on the very next line

_t_true  "task created"    [[ -n "${TID}" ]]
_t_true  "task is running" ab::task::is_running "${TID}"

# Wait with timeout (don't hang the test suite)
ab::task::wait "${TID}" 5   # 5-second timeout

_t_true  "task done"       ab::task::is_done "${TID}"
_t_eq    "exit code 0"     "0"     "$(ab::task::exit_code "${TID}")"
_t_eq    "output"          "hello" "$(ab::task::output "${TID}")"

# ── Test failure case ──────────────────────────────────────────────────────────
ab::task::run_async bash -c 'exit 42'
T_FAIL="${_AB_TASK_LAST_ID}"
ab::task::wait "${T_FAIL}" 5

_t_true  "failed task is failed"     ab::task::is_failed "${T_FAIL}"
_t_eq    "failed task exit code"     "42"   "$(ab::task::exit_code "${T_FAIL}")"

# ── Test parallel execution ────────────────────────────────────────────────────
_t_hdr "Parallel execution timing"

SECONDS=0
ab::task::run_async sleep 1; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async sleep 1; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async sleep 1; T3="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}" 5
ab::task::wait "${T2}" 5
ab::task::wait "${T3}" 5
elapsed="${SECONDS}"

_t_true "3 parallel 1s tasks complete < 3s" (( elapsed < 3 ))
```

---

## Testing Locks

```bash
ab::import lock 2>/dev/null || true   # lock is a runtime subsystem, always available

# Use a temp directory per test run (prevents cross-test interference)
export AB_LOCK_DIR
AB_LOCK_DIR="$(mktemp -d)"
trap 'rm -rf "${AB_LOCK_DIR}"' EXIT

_t_hdr "ab::lock basics"

_t_true  "acquire succeeds"    ab::lock::acquire "test_lock" 5
_t_true  "is locked after acq" ab::lock::is_locked "test_lock"
_t_false "timeout-0 acquire fails while held" ab::lock::acquire "test_lock" 0
_t_true  "release succeeds"    ab::lock::release "test_lock"
_t_false "is NOT locked after" ab::lock::is_locked "test_lock"
_t_true  "timeout-0 acquire succeeds after release" ab::lock::acquire "test_lock" 0
_t_true  "release again"       ab::lock::release "test_lock"

_t_hdr "ab::lock::with"

result=""
ab::lock::with "test_lock" bash -c 'echo "critical section"'
_t_eq "lock::with runs command" "critical section" "$(ab::lock::with "test_lock" echo "critical section")"

_t_hdr "ab::lock stale detection"

# Simulate a stale lock by writing a dead PID
mkdir -p "${AB_LOCK_DIR}/stale.lock"
echo "99999999" > "${AB_LOCK_DIR}/stale.lock/pid"  # non-existent PID
date +%s > "${AB_LOCK_DIR}/stale.lock/timestamp"

_t_true "acquires over stale lock" ab::lock::acquire "stale" 2
_t_true "release stale"            ab::lock::release "stale"
```

---

## Testing Plugins

```bash
# Test WITH plugin enabled (integration test)
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=1
AB_PLUGIN_MYPLUGIN_ENABLED=1
source "${AB_ROOT_DIR}/astrabash.sh"

_t_hdr "myplugin integration"
_t_true "plugin is active"    ab::plugin::is_active "myplugin"
_t_true "greet function works" ab::plugin::myplugin::greet "Alice"

# Test WITHOUT plugin (unit test of plugin behavior)
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/plugins/myplugin/plugin.sh"

# Manually activate
ab::plugin::myplugin::on_activate
_t_true "manual activate works" ab::plugin::myplugin::is_active

# Test cleanup
ab::plugin::myplugin::on_deactivate
_t_false "after deactivate, not active" ab::plugin::myplugin::is_active
```

---

## Testing Error Handling

```bash
# Test that a function exits non-zero on bad input
_t_false "rejects empty name" ab::mymodule::greet ""

# Test that the correct error message is emitted
error_msg=""
error_catcher() { error_msg="$1"; }
ab::events::on "ERROR_THROWN" error_catcher

ab::mymodule::greet "" 2>/dev/null || true   # suppress set -e exit

ab::events::off "ERROR_THROWN" error_catcher
_t_contains "error message mentions 'name'" "${error_msg}" "name"

# Test exit code
( ab::mymodule::greet "" ) 2>/dev/null
actual_code=$?
_t_eq "exits 1 on error" "1" "${actual_code}"
```

---

## Testing Cross-Shell Compatibility

```bash
# Run your test under both shells
for shell in bash zsh; do
  if command -v "${shell}" >/dev/null 2>&1; then
    printf '\n[%s]\n' "${shell}"
    "${shell}" tests/modules/test_mymodule.sh
  fi
done
```

The CI compatibility matrix runs tests on:
- Bash 4.4, 5.0, 5.1, 5.2
- Zsh 5.0, 5.8, 5.9

---

## CI Integration

### GitHub Actions

```yaml
# .github/workflows/ci.yml
name: Test

on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Setup AstraBash
        run: |
          export AB_BOOT_MODE=fast
          bash bin/ab generate    # ensure maps are current

      - name: Run tests
        run: |
          export AB_BOOT_MODE=fast
          export AB_PLUGINS_ENABLED=0
          make test

      - name: Health check
        run: make test-health

      - name: Full QA
        run: make qa
```

### Test Output in CI

The test runner produces structured output compatible with most CI systems:

```
── ab::str::trim ──
  ✔ trims leading spaces
  ✔ trims trailing spaces
  ✔ empty string

── Results ──
  Passed: 42
  Failed: 0
```

On failure:

```
── ab::str::trim ──
  ✔ trims leading spaces
  ✖ trims trailing spaces
    expected: hello
    got:      hello   
```

---

## Common Mistakes

| Mistake | Symptom | Fix |
|---|---|---|
| `TID="$(run_async ...)"` | Task always done immediately | Direct call + `_AB_TASK_LAST_ID` |
| Missing `AB_PLUGINS_ENABLED=0` | Plugin log output in test results | Add before `source` |
| `(( counter++ ))` with `set -e` | Test suite exits at counter=0 | Use `counter=$(( counter + 1 ))` |
| `exit 1` inside test (not `_t_fail`) | Aborts entire test run | Use `_t_fail` instead |
| Shared state between tests | Tests pass alone, fail together | Isolate state with `mktemp` |
| Not exporting `AB_LOCK_DIR` | Locks don't work cross-process | `export AB_LOCK_DIR` |
| Not cleaning up `mktemp -d` | Test directories accumulate | Use `trap 'rm -rf "${dir}"' EXIT` |
| Testing in `scan` mode | Slow tests; picks up module changes | Use `fast` mode unless testing discovery |

---

## Debugging Failing Tests

```bash
# 1. Run single failing test with verbose output
bash -x tests/modules/test_str.sh 2>&1 | head -100

# 2. Enable AstraBash debug logging
AB_LOG_LEVEL=DEBUG bash tests/modules/test_str.sh

# 3. Check what a module's exports look like
bash -c '
  source astrabash.sh
  ab::import str
  ab::registry::get_exports str | tr " " "\n"
'

# 4. Check if a function exists after import
bash -c '
  source astrabash.sh
  ab::import str
  declare -f ab::str::trim || echo "MISSING: ab::str::trim"
'

# 5. Run health check to find framework issues
bash bin/ab health --verbose

# 6. Check for syntax errors in the module
bash -n modules/str/str.sh && echo "syntax OK"

# 7. Validate the manifest
bash bin/ab validate str
```
