# Testing Guide

Complete reference for writing, running, and maintaining AstraBash tests.

---

## Test Infrastructure

AstraBash uses a custom test runner with a lightweight assertion library — no external frameworks required.

```
tests/
  runner.sh                    ← auto-discovers all test_*.sh files
  bench_core.sh                ← core benchmarks
  bench_advanced.sh            ← full advanced benchmark suite
  modules/                     ← one test file per module (~30 files)
    test_arr.sh
    test_str.sh
    test_task.sh
    test_store.sh
    test_assert.sh
    test_format.sh
    test_mutex.sh
    ...
  runtime/                     ← runtime subsystem tests
    test_kernel.sh
    test_lock.sh
    test_events.sh              (21 assertions)
    test_signal.sh              (15 assertions)
    test_resolver.sh            (15 assertions)
    test_capability.sh          (13 assertions)
    test_manifest.sh            (40 assertions — all 29 modules)
  integration/                 ← cross-module and health tests
    test_boot_modes.sh          (12 assertions)
    test_error_handling.sh      (26 assertions)
    test_health_check.sh        (162 assertions — the health gate)
    test_stress.sh              (15 assertions)
    test_integration.sh
```

---

## Running Tests

### Full Suite

```bash
# Via Makefile (recommended)
make test               # full suite, 30s timeout per file
make test-health        # health check only (162 assertions)
make test-runtime       # runtime subsystems only
make test-integration   # integration tests only

# Direct runner
bash tests/runner.sh --timeout 30
bash tests/runner.sh --timeout 60   # slower CI environments

# Parallel mode (faster on multi-core)
bash tests/runner.sh --parallel --jobs 4
```

### Single File

```bash
bash tests/modules/test_str.sh
bash tests/runtime/test_lock.sh
bash tests/integration/test_health_check.sh

# With timeout
timeout 30 bash tests/modules/test_task.sh
```

### Category Runs

```bash
make test-runtime      # events + signal + resolver + capability + manifest
make test-integration  # boot_modes + error_handling + health_check + stress
make test-lock         # lock subsystem only
make test-task         # task/async only
make test-store        # store only
make test-format       # format module only
make test-mutex        # mutex module only
```

---

## Writing a Test File

Every test follows the same template — copy this exactly:

```bash
#!/usr/bin/env bash
# =============================================================================
# Tests: <module_name> module
# =============================================================================
set -euo pipefail

# ── Path setup ────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"  # adjust depth as needed

# ── Boot config (ALWAYS set both before sourcing) ─────────────────────────────
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0   # CRITICAL — prevents plugin noise in test output
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import <module_name>

# ── Counters (MUST use += not ++) ─────────────────────────────────────────────
TESTS_PASSED=0
TESTS_FAILED=0

# ── Test helpers (copy verbatim — do not modify) ──────────────────────────────
_t_ok()    { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail()  { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"; }
_t_eq()    { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_ne()    { [[ "$2" != "$3" ]] && _t_ok "$1" || _t_fail "$1" "not $2" "$3"; }
_t_true()  { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_false() { local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()   { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ═══════════════════════════════════════════════════════════════════════════════
# Tests
# ═══════════════════════════════════════════════════════════════════════════════

_t_hdr "Basic Operations"
_t_eq  "operation result"   "expected"   "$(ab::<module>::<function> arg)"
_t_true  "condition holds"  ab::<module>::<boolean_function>
_t_false "condition false"  ab::<module>::<should_fail>

_t_hdr "Edge Cases"
_t_eq  "empty string"    ""   "$(ab::<module>::<function> "")"
_t_eq  "zero value"      "0"  "$(ab::<module>::<function> 0)"

_t_hdr "Error Handling"
_t_false "missing required arg" ab::<module>::<function>

# ═══════════════════════════════════════════════════════════════════════════════
# Results (ALWAYS at the end — do not modify)
# ═══════════════════════════════════════════════════════════════════════════════
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

---

## Test Helper Reference

| Helper | Signature | Description |
|---|---|---|
| `_t_ok "name"` | `name` | Record unconditional pass |
| `_t_fail "name" "expected" "got"` | `name expected got` | Record unconditional fail |
| `_t_eq "name" "expected" "actual"` | `name expected actual` | String equality |
| `_t_ne "name" "val1" "val2"` | `name val1 val2` | String inequality |
| `_t_true "name" CMD [ARGS...]` | `name cmd...` | CMD must exit 0 |
| `_t_false "name" CMD [ARGS...]` | `name cmd...` | CMD must exit non-0 |
| `_t_hdr "Section"` | `section` | Print section header |

### Important: `_t_true` / `_t_false` Run Commands Directly

```bash
# _t_true uses: if CMD; then ...
# This means:
#   - set -e does NOT trigger on failure inside CMD (safe)
#   - state changes inside CMD ARE visible (good for side-effect testing)
#   - CMD is NOT run in a subshell (different from _t_eq which uses $())

_t_true "file created" test -f "/tmp/output.txt"      # uses: if test -f
_t_true "import works" ab::import mymodule             # state visible to later tests
```

---

## Testing Async Tasks

### The `$()` Problem in Tests

```bash
# ❌ WRONG — $() blocks until task finishes (defeats async purpose)
TID="$(ab::task::run_async sleep 5)"
_t_true "is_running" ab::task::is_running "${TID}"   # always false — already done!

# ✅ CORRECT — direct call
ab::task::run_async sleep 5
TID="${_AB_TASK_LAST_ID}"
_t_true "is_running" ab::task::is_running "${TID}"   # correctly true
ab::task::wait "${TID}"
```

### Sleep Duration for `is_running` Tests

Use at least `sleep 2` to guarantee the task is still running when `is_running` is called:

```bash
ab::task::run_async sleep 2   # 2 seconds minimum — not sleep 0.05
TID="${_AB_TASK_LAST_ID}"
_t_true "still running" ab::task::is_running "${TID}"
ab::task::wait "${TID}"
```

### Complete Async Test Example

```bash
_t_hdr "Async Task"

# Start a background task
ab::task::run_async bash -c 'sleep 2; echo "task output"'
TID="${_AB_TASK_LAST_ID}"

_t_true  "is_running after start"  ab::task::is_running  "${TID}"
_t_false "not done immediately"    ab::task::is_done     "${TID}"

# Wait for completion
ab::task::wait "${TID}"

_t_false "not running after wait"  ab::task::is_running  "${TID}"
_t_true  "done after wait"         ab::task::is_done     "${TID}"
_t_eq    "output correct"  "task output"  "$(ab::task::output "${TID}")"
_t_eq    "exit code 0"     "0"  "$(ab::task::exit_code "${TID}")"
```

---

## Testing the Lock Subsystem

Lock tests must use an isolated temp directory to avoid test interference:

```bash
_t_hdr "Lock Subsystem"

# Isolation: use a temp directory
export AB_LOCK_DIR
AB_LOCK_DIR="$(mktemp -d)"
source "${AB_ROOT_DIR}/runtime/lock.sh"

# Basic acquire/release
ab::lock::acquire "test_lock"
_t_true "is_locked after acquire"  ab::lock::is_locked "test_lock"
ab::lock::release "test_lock"
_t_false "not locked after release" ab::lock::is_locked "test_lock"

# Cross-process: timeout test
ab::lock::acquire "timeout_test"
RC=0
(
  export AB_LOCK_DIR   # MUST export for subshell to see it
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::acquire "timeout_test" 1 2>/dev/null  # 1s timeout
) || RC=$?
_t_ne "timeout returns non-zero" "0" "${RC}"
ab::lock::release "timeout_test"

# Cleanup
ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}"
```

> ⚠️ **Critical:** `AB_LOCK_DIR` must be `export`ed before any subshell. Without `export`, the subshell uses a different directory and sees no contention — making the test pass trivially (wrongly).

---

## Testing Boot Modes

Boot tests spawn subshells — each costs ~50ms on bare metal, ~2.4s on cloud. Consolidate assertions to minimize spawns:

```bash
_t_hdr "Boot Modes"

# ✅ ONE spawn, MULTIPLE assertions
result="$(AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 bash -c "
  source '${AB_ROOT_DIR}/astrabash.sh'
  printf 'version:%s\n' \"\${AB_VERSION}\"
  printf 'mode:%s\n' \"\${AB_BOOT_MODE}\"
  printf 'shell:%s\n' \"\${AB_SHELL}\"
" 2>/dev/null)"

_t_eq "version set" "2.3.0" "$(printf '%s' "${result}" | grep '^version:' | cut -d: -f2)"
_t_eq "mode set"    "fast"  "$(printf '%s' "${result}" | grep '^mode:' | cut -d: -f2)"

# Aim for ≤5 subshell spawns per test file
```

---

## Testing Edge Cases

### Safe Arithmetic in Tests

```bash
# ❌ WRONG — exits when TESTS_PASSED is 0
(( TESTS_PASSED++ ))

# ✅ CORRECT — the template helpers already use this form
TESTS_PASSED=$(( TESTS_PASSED + 1 ))
```

### Bail Test Isolation

```bash
# ❌ WRONG — exit 1 in outer shell kills the test runner
test_bail() {
  ab::assert::bail "test bail"
  exit 1   # kills entire runner!
}

# ✅ CORRECT — run in subshell so exit is contained
RC=0
(
  source "${AB_ROOT_DIR}/astrabash.sh"
  ab::import assert
  ab::assert::bail "test bail"
) || RC=$?
_t_ne "bail exits non-zero" "0" "${RC}"
```

---

## Running the Health Check

The health check is the comprehensive gate used in CI:

```bash
# Must complete with 162 assertions, all passing
bash tests/integration/test_health_check.sh

# Via Makefile
make test-health
```

The health check covers:
- All 14 runtime subsystems (kernel, compat, registry, cache, events, signal, lock, context, capability, manifest, resolver, autoload, plugin, profiler)
- All 29+ modules (presence, loadability, basic API)
- Boot mode switching
- Cross-module integration
- Stress scenarios

---

## Test Coverage Requirements

| Contribution | Test requirement |
|---|---|
| New module | `tests/modules/test_<name>.sh` with ≥ 10 assertions |
| Bug fix | Regression test that fails before fix, passes after |
| New runtime subsystem | `tests/runtime/test_<name>.sh` |
| Performance change | Before/after benchmark in PR description |

---

## Common Test Mistakes

| Mistake | Symptom | Fix |
|---|---|---|
| `TID=$(run_async ...)` | `is_running` always false | Direct call + `_AB_TASK_LAST_ID` |
| Very short sleep in async test | Flaky `is_running` | Use `sleep 2` minimum |
| No `AB_PLUGINS_ENABLED=0` | Plugin noise / failures | Set before `source astrabash.sh` |
| Missing `AB_BOOT_MODE=fast` | Slow test startup | Set before `source astrabash.sh` |
| `(( counter++ ))` in test | Exits when counter=0 | `counter=$(( counter + 1 ))` |
| `exit 1` in outer shell | Kills entire runner | Run bail tests in `( ) || RC=$?` |
| Shared `AB_LOCK_DIR` | Tests interfere | `mktemp -d` per lock test run |
| Too many boot subshells | Timeout in CI | Consolidate to ≤5 spawns, multi-key output |
| Not exporting `AB_LOCK_DIR` | Lock contention invisible | `export AB_LOCK_DIR` before fork |
