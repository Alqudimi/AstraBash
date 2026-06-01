# Writing Tests

Complete guide to writing and running tests in AstraBash.

---

## Test Infrastructure Overview

AstraBash uses BATS (Bash Automated Testing System) with custom helper functions in `tests/helpers/`.

```
tests/
  run_all.sh              ← runs every test file
  helpers/
    test_helper.sh        ← describe/it/assert/end macros
    fixtures/             ← test data files
  modules/
    test_str.sh           ← str module tests
    test_arr.sh           ← arr module tests
    test_task.sh          ← task module tests
    ...                   ← one file per module
  integration/
    test_boot.sh          ← boot sequence tests
    test_compat.sh        ← cross-shell compatibility
    test_plugins.sh       ← plugin system tests
  performance/
    test_boot_time.sh     ← boot performance regression
    test_module_perf.sh   ← module performance regression
```

---

## Writing a Module Test

```bash
#!/usr/bin/env bash
# tests/modules/test_str.sh
set -euo pipefail

# Load test helpers
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/test_helper.sh"

# Load the module
source astrabash.sh
ab::import str

# ─── Test groups ────────────────────────────────────────────────────────────

describe "ab::str::trim"

  it "trims leading and trailing whitespace"
    RESULT="$(ab::str::trim "  hello world  ")"
    assert_equals "hello world" "${RESULT}"
  end

  it "trims tabs and newlines"
    RESULT="$(ab::str::trim $'\t hello\t\n')"
    assert_equals "hello" "${RESULT}"
  end

  it "returns empty string unchanged"
    RESULT="$(ab::str::trim "")"
    assert_equals "" "${RESULT}"
  end

  it "trims string that is only whitespace"
    RESULT="$(ab::str::trim "   ")"
    assert_equals "" "${RESULT}"
  end

end


describe "ab::str::upper"

  it "converts lowercase to uppercase"
    assert_equals "HELLO" "$(ab::str::upper "hello")"
  end

  it "converts mixed case"
    assert_equals "HELLO WORLD" "$(ab::str::upper "Hello World")"
  end

  it "leaves already uppercase unchanged"
    assert_equals "HELLO" "$(ab::str::upper "HELLO")"
  end

  it "handles empty string"
    assert_equals "" "$(ab::str::upper "")"
  end

end


describe "ab::str::replace"

  it "replaces first occurrence"
    RESULT="$(ab::str::replace "hello world hello" "hello" "bye")"
    assert_equals "bye world hello" "${RESULT}"
  end

  it "handles no match gracefully"
    RESULT="$(ab::str::replace "hello world" "xyz" "abc")"
    assert_equals "hello world" "${RESULT}"
  end

  it "handles empty replacement (delete)"
    RESULT="$(ab::str::replace "hello world" "world" "")"
    assert_equals "hello " "${RESULT}"
  end

end


describe "ab::str::split"

  it "splits by comma"
    mapfile -t PARTS < <(ab::str::split "a,b,c" ",")
    assert_equals 3 "${#PARTS[@]}"
    assert_equals "a" "${PARTS[0]}"
    assert_equals "b" "${PARTS[1]}"
    assert_equals "c" "${PARTS[2]}"
  end

  it "handles no delimiter (returns original)"
    mapfile -t PARTS < <(ab::str::split "hello" ",")
    assert_equals 1 "${#PARTS[@]}"
    assert_equals "hello" "${PARTS[0]}"
  end

end


describe "ab::str::contains"

  it "returns 0 when substring found"
    assert_rc 0 ab::str::contains "hello world" "world"
  end

  it "returns 1 when substring not found"
    assert_rc 1 ab::str::contains "hello world" "xyz"
  end

  it "is case sensitive"
    assert_rc 1 ab::str::contains "hello world" "World"
  end

end

# Run all tests defined above
run_tests
```

---

## Assert Functions

| Function | Description |
|---|---|
| `assert_equals EXPECTED ACTUAL` | Fail if values differ |
| `assert_not_equals A B` | Fail if values are equal |
| `assert_empty VALUE` | Fail if VALUE is non-empty |
| `assert_not_empty VALUE` | Fail if VALUE is empty |
| `assert_true CONDITION` | Fail if condition is false (non-zero) |
| `assert_false CONDITION` | Fail if condition is true (zero) |
| `assert_rc EXPECTED_RC CMD [ARGS...]` | Fail if command exit code differs |
| `assert_output EXPECTED CMD [ARGS...]` | Fail if command output differs |
| `assert_contains HAYSTACK NEEDLE` | Fail if string not found in output |
| `assert_not_contains HAYSTACK NEEDLE` | Fail if string IS found in output |
| `assert_file_exists PATH` | Fail if file doesn't exist |
| `assert_file_not_exists PATH` | Fail if file exists |
| `assert_dir_exists PATH` | Fail if directory doesn't exist |
| `assert_matches STRING PATTERN` | Fail if string doesn't match glob pattern |

---

## Testing Async Tasks

Async tests require extra care:

```bash
describe "ab::task::run_async"

  it "runs a function in the background"
    slow_fn() { sleep 0.1; printf "done"; }
    ab::task::run_async slow_fn
    TID="${_AB_TASK_LAST_ID}"

    # Verify it started running
    assert_true ab::task::is_running "${TID}" ||
      { wait; assert_true ab::task::is_complete "${TID}"; }

    # Wait for completion
    ab::task::wait "${TID}"
    assert_equals "0" "$(ab::task::exit_code "${TID}")"
    assert_equals "done" "$(ab::task::output "${TID}")"
  end

  it "captures exit code on failure"
    failing_fn() { return 42; }
    ab::task::run_async failing_fn
    TID="${_AB_TASK_LAST_ID}"

    ab::task::wait "${TID}" || true
    assert_equals "42" "$(ab::task::exit_code "${TID}")"
  end

  it "does NOT start task when called with $()"
    # This is a regression test for the $() anti-pattern
    BEFORE_COUNT="$(ab::task::list | wc -l)"

    # This kills the task — we test that we detect it
    # (Don't do this in real code!)
    TID_WRONG="$(ab::task::run_async sleep 100)"

    AFTER_COUNT="$(ab::task::list | wc -l)"

    # Count should be the same — task was killed by subshell
    assert_equals "${BEFORE_COUNT}" "${AFTER_COUNT}"
  end

end
```

---

## Testing Concurrent Code

```bash
describe "ab::lock::with"

  it "prevents concurrent access"
    COUNTER_FILE="$(mktemp)"
    echo 0 > "${COUNTER_FILE}"

    increment() {
      ab::lock::with "test-counter" bash -c "
        N=\$(cat '${COUNTER_FILE}')
        echo \$(( N + 1 )) > '${COUNTER_FILE}'
      "
    }

    # Run 20 concurrent increments
    TIDS=()
    for _ in {1..20}; do
      ab::task::run_async increment
      TIDS+=("${_AB_TASK_LAST_ID}")
    done

    for tid in "${TIDS[@]}"; do
      ab::task::wait "${tid}"
    done

    FINAL="$(cat "${COUNTER_FILE}")"
    rm -f "${COUNTER_FILE}"

    assert_equals "20" "${FINAL}"
  end

end
```

---

## Test Fixtures

Put test data in `tests/helpers/fixtures/`:

```bash
# Create fixture files
echo "hello,world,test" > tests/helpers/fixtures/simple.csv
echo -e "line1\nline2\nline3" > tests/helpers/fixtures/lines.txt

# Use in tests
source "$(dirname "${BASH_SOURCE[0]}")/../helpers/test_helper.sh"
FIXTURE_DIR="${TEST_HELPERS_DIR}/fixtures"

describe "ab::file::read_lines"
  it "reads all lines from a file"
    mapfile -t LINES < <(ab::file::read_lines "${FIXTURE_DIR}/lines.txt")
    assert_equals 3 "${#LINES[@]}"
    assert_equals "line1" "${LINES[0]}"
  end
end
```

---

## Running Tests

```bash
# Run all tests
make test

# Run a specific module's tests
bash tests/modules/test_str.sh

# Run with verbose output
BATS_VERBOSE=1 bash tests/modules/test_str.sh

# Run with filter
TEST_FILTER="trim" bash tests/run_all.sh

# Run on Zsh
zsh tests/run_all.sh

# Run health check
make health
```

---

## Test Output Format

```
✓ ab::str::trim: trims leading and trailing whitespace
✓ ab::str::trim: trims tabs and newlines
✓ ab::str::trim: returns empty string unchanged
✓ ab::str::upper: converts lowercase to uppercase
✗ ab::str::upper: mixed case (FAILED)
  Expected: "HELLO WORLD"
  Actual:   "hello World"

Tests: 47 passed, 1 failed (48 total)
```

---

## CI Integration

```yaml
# .github/workflows/qa.yml (test section)
- name: Run tests
  run: make test

- name: Upload test results
  if: always()
  uses: actions/upload-artifact@v4
  with:
    name: test-results
    path: test-results/
```

---

## See Also

- [Testing Guide](../docs/testing/guide.md) — full testing documentation
- [BATS Documentation](https://bats-core.readthedocs.io/) — BATS reference
- [Module Best Practices](Module-Best-Practices.md) — testing requirements
