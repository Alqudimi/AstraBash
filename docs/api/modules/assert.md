# assert — Test Assertions

The `assert` module provides a complete test assertion library for shell scripts. It integrates with the AstraBash test runner and produces structured pass/fail output with diff-style diagnostics.

```bash
ab::import assert
```

---

## Overview

```bash
source astrabash.sh
ab::import assert

# Basic assertions
ab::assert::eq "$(my_function)" "expected_output"
ab::assert::true test -f /etc/os-release
ab::assert::match "$(hostname)" '^[a-z]'

# All failures print diagnostics and increment the failure counter
# ab::assert::summary prints the final pass/fail report
```

---

## Configuration

| Variable | Default | Description |
|---|---|---|
| `AB_ASSERT_BAIL` | `0` | Exit immediately on first failure when `1` |
| `AB_ASSERT_COLOR` | `1` | Color output (disable with `0`) |
| `AB_ASSERT_VERBOSE` | `0` | Print passing assertions when `1` |

---

## Core Assertions

### `ab::assert::eq ACTUAL EXPECTED [MESSAGE]`

Assert two strings are equal. Prints a diff-style diagnostic on failure.

```bash
ab::assert::eq "$(ab::str::upper "hello")" "HELLO"
ab::assert::eq "${STATUS}" "running" "Service should be running"
```

**Failure output:**
```
  ✖ expected equal
    expected: "running"
    actual:   "stopped"
```

### `ab::assert::ne ACTUAL EXPECTED [MESSAGE]`

Assert two strings are NOT equal.

```bash
ab::assert::ne "${ERROR}" "" "Error should not be empty"
```

### `ab::assert::true CMD [ARGS...] [-- MESSAGE]`

Assert command exits with code 0.

```bash
ab::assert::true test -f /etc/hostname
ab::assert::true ab::str::contains "${OUTPUT}" "success"
```

### `ab::assert::false CMD [ARGS...] [-- MESSAGE]`

Assert command exits non-zero.

```bash
ab::assert::false test -f /nonexistent/file
ab::assert::false ab::store::has "expired_key"
```

### `ab::assert::match STRING REGEX [MESSAGE]`

Assert string matches ERE regex.

```bash
ab::assert::match "hello-world" '^[a-z-]+$'
ab::assert::match "${VERSION}" '^[0-9]+\.[0-9]+\.[0-9]+$' "Version must be semver"
```

### `ab::assert::not_match STRING REGEX [MESSAGE]`

Assert string does NOT match regex.

```bash
ab::assert::not_match "${OUTPUT}" 'ERROR'
```

### `ab::assert::empty STRING [MESSAGE]`

Assert string is empty.

```bash
ab::assert::empty "${STDERR_OUTPUT}" "No errors expected"
```

### `ab::assert::not_empty STRING [MESSAGE]`

Assert string is not empty.

```bash
ab::assert::not_empty "${RESULT}" "Result must not be empty"
```

### `ab::assert::contains HAYSTACK NEEDLE [MESSAGE]`

Assert that HAYSTACK contains NEEDLE as a substring.

```bash
ab::assert::contains "${LOG_OUTPUT}" "Build complete"
```

### `ab::assert::file_exists PATH [MESSAGE]`

Assert file exists.

```bash
ab::assert::file_exists "/etc/hosts"
ab::assert::file_exists "${OUTPUT_FILE}" "Output file must be created"
```

### `ab::assert::file_not_exists PATH [MESSAGE]`

Assert file does NOT exist.

```bash
ab::assert::file_not_exists "/tmp/lockfile"
```

### `ab::assert::dir_exists PATH [MESSAGE]`

Assert directory exists.

```bash
ab::assert::dir_exists "${OUTPUT_DIR}"
```

### `ab::assert::exit_code ACTUAL_CODE EXPECTED_CODE [MESSAGE]`

Assert exit code matches expected value.

```bash
my_command; actual_rc=$?
ab::assert::exit_code "${actual_rc}" "0" "Should succeed"
```

---

## Numeric Assertions

### `ab::assert::gt A B [MESSAGE]`

Assert A > B (integer comparison).

```bash
ab::assert::gt "${COUNT}" "0" "At least one result required"
```

### `ab::assert::ge A B [MESSAGE]`

Assert A ≥ B.

```bash
ab::assert::ge "${LINES}" "10"
```

### `ab::assert::lt A B [MESSAGE]`

Assert A < B.

```bash
ab::assert::lt "${ELAPSED_MS}" "5000" "Should complete in under 5s"
```

### `ab::assert::le A B [MESSAGE]`

Assert A ≤ B.

### `ab::assert::between A MIN MAX [MESSAGE]`

Assert MIN ≤ A ≤ MAX.

```bash
ab::assert::between "${CPU_PCT}" "0" "100"
```

---

## Array Assertions

### `ab::assert::arr_contains ARRAY_NAME VALUE [MESSAGE]`

Assert array contains a specific value.

```bash
ab::arr::push fruits "apple" "banana" "cherry"
ab::assert::arr_contains fruits "banana"
```

### `ab::assert::arr_length ARRAY_NAME EXPECTED_LEN [MESSAGE]`

Assert array has exactly N elements.

```bash
ab::assert::arr_length fruits "3"
```

---

## Control Flow

### `ab::assert::fail [MESSAGE]`

Unconditional failure — useful for unreachable code paths.

```bash
case "${type}" in
  a) handle_a ;;
  b) handle_b ;;
  *) ab::assert::fail "Unexpected type: ${type}" ;;
esac
```

### `ab::assert::skip [MESSAGE]`

Mark a test as skipped (not failed, not passed).

```bash
if ! ab::clipboard::available; then
  ab::assert::skip "clipboard backend not available"
fi
```

---

## Reporting

### `ab::assert::summary`

Print final pass/fail/skip summary and return exit code 1 if any failures.

```bash
# Always call at the end of a test file
ab::assert::summary
```

**Output:**
```
── Results ──
  Passed:  15
  Failed:  0
  Skipped: 2
```

### `ab::assert::section TITLE`

Print a section header in output.

```bash
ab::assert::section "String Operations"
ab::assert::eq "$(ab::str::trim '  hi  ')" "hi"
```

### `ab::assert::reset`

Reset pass/fail counters. Use between independent test suites.

---

## Bail Mode

With `AB_ASSERT_BAIL=1`, the script exits immediately on the first failure:

```bash
AB_ASSERT_BAIL=1 bash tests/modules/test_str.sh
```

Useful for rapid feedback during development.

---

## Full Test File Example

```bash
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import assert str

ab::assert::section "String trim"
ab::assert::eq "$(ab::str::trim '  hello  ')" "hello"
ab::assert::eq "$(ab::str::trim '')" ""
ab::assert::eq "$(ab::str::trim '   ')" ""

ab::assert::section "String case"
ab::assert::eq "$(ab::str::upper 'hello')" "HELLO"
ab::assert::eq "$(ab::str::lower 'WORLD')" "world"

ab::assert::summary
```

---

## See Also

- [Testing Guide](../../docs/testing/guide.md) — full test infrastructure documentation
- [Test Template](../../reference/test-structure.md) — copy-paste ready test file template
