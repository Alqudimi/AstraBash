# Module Best Practices

Guidelines for writing production-quality AstraBash modules. These standards are enforced by the CI pipeline and required for all contributed modules.

---

## 1. Load Guard (Idempotency)

Every module must be idempotent — safe to `source` multiple times:

```bash
# First line of every module, before any code
[[ -n "${_AB_MOD_MYMOD_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMOD_LOADED=1

# Mark loaded in registry (if loaded outside of ab::import)
ab::registry::mark_loaded "mymod" "${BASH_SOURCE[0]}"
```

---

## 2. Strict Mode

Enable strict mode at the top of every module:

```bash
[[ -n "${_AB_MOD_MYMOD_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMOD_LOADED=1

set -euo pipefail
```

Note: `set -euo pipefail` applies to the sourcing shell — that's intentional.

---

## 3. Naming Conventions

| Element | Pattern | Example |
|---|---|---|
| Public function | `ab::<module>::<verb>` | `ab::str::trim` |
| Private function | `_ab_<module>_<name>` | `_ab_str_expand_escapes` |
| Module load guard | `_AB_MOD_<NAME>_LOADED` | `_AB_MOD_STR_LOADED` |
| Module state variable | `_AB_<MOD>_<NAME>` | `_AB_LOG_LEVEL` |
| Module constant | `AB_<MOD>_<NAME>` | `AB_LOG_DEFAULT_LEVEL` |

Never use names without namespacing — they pollute the global shell namespace.

---

## 4. Input Validation

Validate inputs at the top of every public function:

```bash
ab::mymod::process() {
  # Arity check
  if [[ "$#" -lt 2 ]]; then
    ab::error::throw "Usage: ab::mymod::process FILE OUTPUT_DIR" 2
    return 2
  fi

  local file="$1"
  local output_dir="$2"

  # Existence check
  if [[ ! -f "${file}" ]]; then
    ab::error::throw "File not found: ${file}" 3
    return 3
  fi

  # Type check
  if [[ ! -d "${output_dir}" ]]; then
    ab::error::throw "Output directory does not exist: ${output_dir}" 3
    return 3
  fi

  # ... do work
}
```

---

## 5. Cross-Shell Compatibility

Never use Bash-isms directly. Always use the compat layer:

```bash
# ❌ Bash-only
declare -A my_map
my_map["key"]="value"
echo "${my_map[key]}"
echo "${#my_map[@]}"
echo "${(U)var}"     # Zsh-only case conversion

# ✅ Cross-shell via compat layer
ab::compat::declare_assoc my_map
ab::compat::assoc_set my_map "key" "value"
ab::compat::assoc_get my_map "key"
ab::compat::assoc_count my_map   # not ${#my_map[@]} — nounset safe
ab::str::upper "${var}"          # not ${var^^} or ${(U)var}
```

Commonly tested compatibility concerns:
- Case conversion: `${var^^}` vs `${(U)var}` → use `ab::str::upper`
- Array syntax: minor differences → use `ab::arr::*`
- Process substitution: same in both ✅
- `EPOCHREALTIME`: Bash 5.0+, Zsh 5.4+ → use `ab::time::now_ms` or `ab::compat::hrtime_ms`
- `command_not_found_handle` vs `command_not_found_handler`: handled by autoload.sh ✅

---

## 6. Error Handling

Use fail-fast with meaningful messages:

```bash
ab::mymod::fetch() {
  local url="$1"
  local output

  # Check dependency
  command -v curl &>/dev/null || {
    ab::log::fatal "curl not found — required by mymod::fetch"
  }

  # Capture output and check exit code separately
  if ! output="$(curl -fsSL "${url}" 2>&1)"; then
    ab::log::error "Failed to fetch: ${url}"
    ab::log::debug "curl output: ${output}"
    return 1
  fi

  printf '%s' "${output}"
}
```

---

## 7. Output Conventions

```bash
# ✅ Print results to stdout
get_value() {
  printf '%s' "${result}"   # no trailing newline for single values
}

# ✅ Print multiple items line-by-line
list_items() {
  printf '%s\n' "${item1}" "${item2}" "${item3}"
}

# ✅ Log messages go to stderr via ab::log::*
ab::mymod::process() {
  ab::log::info "Processing..."  # goes to stderr, not stdout
  printf '%s' "${result}"        # result goes to stdout
}

# ❌ Never use echo for return values
# echo can be intercepted, printf is safer
```

---

## 8. Dependency Declaration

Declare all module dependencies in `manifest.sh`:

```bash
# modules/mymod/manifest.sh
AB_MODULE_ID="mymod"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="My module"
AB_MODULE_DEPS=("str" "log" "file")  # ← these are loaded before mymod
AB_MODULE_EXPORTS=("ab::mymod::process" "ab::mymod::fetch")
AB_MODULE_LAZY=1  # lazy-load (only import when ab::import mymod is called)
```

---

## 9. Temporary File Management

Always clean up temporary files:

```bash
ab::mymod::process_file() {
  local input="$1"
  local TMPFILE

  # Create in a predictable temp dir
  TMPFILE="$(mktemp "${TMPDIR:-/tmp}/astrabash.mymod.XXXXXX")"

  # Clean up on exit, including errors
  trap 'rm -f "${TMPFILE}"' RETURN

  # Use the temp file
  transform_data "${input}" > "${TMPFILE}"
  process_transformed "${TMPFILE}"
  # TMPFILE is automatically removed when function returns
}
```

---

## 10. Testing Requirements

Every public function needs tests:

```bash
#!/usr/bin/env bash
# tests/modules/test_mymod.sh

source "$(dirname "${BASH_SOURCE[0]}")/../helpers/test_helper.sh"

describe "ab::mymod::process"

  it "processes a valid file"
    RESULT="$(ab::mymod::process "${FIXTURE_DIR}/valid.txt")"
    assert_equals "expected output" "${RESULT}"
  end

  it "returns 1 for missing file"
    assert_rc 1 ab::mymod::process "/nonexistent/file.txt"
  end

  it "returns 2 for wrong arity"
    assert_rc 2 ab::mymod::process   # no args
  end

end

describe "ab::mymod::fetch"

  it "fetches a URL"
    # Use a local test server or mock
    RESULT="$(ab::mymod::fetch "http://localhost:${TEST_PORT}/data")"
    assert_not_empty "${RESULT}"
  end

end

run_tests
```

---

## 11. Documentation Requirements

Every public function must be documented in `docs/api/modules/<name>.md`:

```markdown
### `ab::mymod::process FILE OUTPUT_DIR`

Process FILE and write results to OUTPUT_DIR.

| Parameter | Type | Description |
|---|---|---|
| `FILE` | path | Input file (must exist) |
| `OUTPUT_DIR` | path | Output directory (must exist) |

Returns:
- `0`: Success
- `1`: Processing error
- `2`: Invalid arguments
- `3`: File or directory not found

Examples:
\`\`\`bash
ab::mymod::process input.csv /tmp/output/
\`\`\`
```

---

## 12. Performance Considerations

For modules that may be called in hot loops:

```bash
# ✅ Cache expensive operations
ab::mymod::get_platform() {
  # Cache the result — this is called thousands of times
  if [[ -z "${_AB_MYMOD_PLATFORM_CACHE:-}" ]]; then
    _AB_MYMOD_PLATFORM_CACHE="$(uname -s)"
  fi
  printf '%s' "${_AB_MYMOD_PLATFORM_CACHE}"
}

# ✅ Avoid subshells in hot loops
# ❌ SLOW: generates a subshell each iteration
for item in "${items[@]}"; do
  RESULT="$(ab::str::trim "${item}")"
done

# ✅ FAST: use nameref or global var
ab::str::trim_into() {
  # Stores result in variable instead of subshell
  printf -v "$1" '%s' "$(ab::str::trim "$2")"
}
for item in "${items[@]}"; do
  ab::str::trim_into TRIMMED "${item}"
done
```

---

## See Also

- [Creating Modules](../docs/module-system/creating-modules.md) — step-by-step creation guide
- [Module System Overview](../docs/module-system/overview.md) — architecture
- [Testing Guide](../docs/testing/guide.md) — test infrastructure
- [Contribution Guide](../docs/contributor-guide/index.md) — how to submit a PR
