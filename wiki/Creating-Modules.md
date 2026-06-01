# Creating Modules

> Complete guide to building a production-quality AstraBash module from scratch.  
> For the quick scaffold workflow, see [Module Best Practices](Module-Best-Practices).

---

## Table of Contents

- [Module Anatomy](#module-anatomy)
- [Step 1 — Plan Your Module](#step-1--plan-your-module)
- [Step 2 — Create the Directory](#step-2--create-the-directory)
- [Step 3 — Write the Manifest](#step-3--write-the-manifest)
- [Step 4 — Write the Implementation](#step-4--write-the-implementation)
- [Step 5 — Register the Module](#step-5--register-the-module)
- [Step 6 — Write Tests](#step-6--write-tests)
- [Step 7 — Validate](#step-7--validate)
- [Complete Example — `greeter` Module](#complete-example--greeter-module)
- [Critical Rules](#critical-rules)
- [Common Mistakes](#common-mistakes)
- [Advanced Patterns](#advanced-patterns)

---

## Module Anatomy

```
modules/<name>/
├── <name>.sh       ← implementation (load guard + private state + public API)
└── manifest.sh     ← metadata (id, version, deps, exports, compat)
```

Every module must follow this structure exactly. No subdirectories, no extra files.

---

## Step 1 — Plan Your Module

Before writing any code, answer:

1. **What is the module's single responsibility?** Modules do one thing. `str` handles strings.
   `task` handles async jobs. `http` handles HTTP calls. If you can't describe it in one sentence,
   split it into two modules.

2. **What are all the public functions?** List every function in `AB_MODULE_EXPORTS`. Everything
   else is private. Public functions are `ab::<module>::<verb>`.

3. **What are the dependencies?** What other modules does yours require? List in `AB_MODULE_DEPS`.
   What external commands does it require? List in `AB_MODULE_REQUIRES`.

4. **Is it lazy?** Almost always yes (`AB_MODULE_LAZY=1`). Set to `0` only for modules that
   provide global behavior that must be active before any function is called.

---

## Step 2 — Create the Directory

```bash
# Option A: scaffold with CLI (recommended)
bash bin/ab new module mymodule

# Option B: manual
mkdir -p modules/mymodule
```

The CLI scaffold creates both files with correct boilerplate.

---

## Step 3 — Write the Manifest

The manifest is a bash-syntax file that sets metadata variables. It is parsed by AstraBash's
manifest subsystem by sourcing it in a clean subshell.

```bash
# modules/mymodule/manifest.sh
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module Manifest: mymodule
# =============================================================================

# ── Identity ──────────────────────────────────────────────────────────────────
AB_MODULE_ID="mymodule"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="One-line description of what this module does"
AB_MODULE_AUTHOR="Your Name"
AB_MODULE_LICENSE="MIT"

# ── Loading behavior ──────────────────────────────────────────────────────────
AB_MODULE_LAZY=1              # 1=lazy (default), 0=eager (loads at ab::import time)

# ── Dependencies ──────────────────────────────────────────────────────────────
AB_MODULE_DEPS=()             # modules auto-imported BEFORE this one
AB_MODULE_OPTIONAL_DEPS=()   # NOT auto-imported; checked for capability hints
AB_MODULE_REQUIRES=()        # external commands; ab::import fails if any is missing

# Example with deps:
# AB_MODULE_DEPS=("log" "str")
# AB_MODULE_REQUIRES=("curl" "jq")

# ── Compatibility ─────────────────────────────────────────────────────────────
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")  # all = fully compatible
# Use ("bash5" "zsh") if you need Bash 5+ features like ${var@U}
# Use ("bash4" "bash5") if you don't support Zsh

# ── Classification ────────────────────────────────────────────────────────────
AB_MODULE_TAGS=("utility")    # used by `ab list <tag>`
# Common tags: text, data, io, system, async, devops, ui, utility, runtime

# ── Public API ────────────────────────────────────────────────────────────────
# MUST list every public function. Missing entries won't get lazy stubs.
AB_MODULE_EXPORTS=(
  "ab::mymodule::greet"
  "ab::mymodule::version"
)
```

### Manifest Field Reference

| Field | Required | Type | Description |
|---|---|---|---|
| `AB_MODULE_ID` | ✅ | String | Unique identifier; must match directory name |
| `AB_MODULE_VERSION` | ✅ | SemVer | e.g., `1.0.0` |
| `AB_MODULE_DESCRIPTION` | ✅ | String | One-line description |
| `AB_MODULE_AUTHOR` | ✅ | String | Author name |
| `AB_MODULE_LAZY` | ✅ | 0 or 1 | 1 = lazy loading (default) |
| `AB_MODULE_DEPS` | ✅ | Array | Modules imported before this one |
| `AB_MODULE_OPTIONAL_DEPS` | ✅ | Array | Optional deps (NOT auto-imported) |
| `AB_MODULE_REQUIRES` | ✅ | Array | External commands checked at import |
| `AB_MODULE_COMPAT` | ✅ | Array | Supported shells |
| `AB_MODULE_TAGS` | ✅ | Array | Classification tags |
| `AB_MODULE_EXPORTS` | ✅ | Array | ALL public function names |

---

## Step 4 — Write the Implementation

```bash
# modules/mymodule/mymodule.sh
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: mymodule — One-line description
# Author: Your Name   Version: 1.0.0
# =============================================================================

# ── Load guard ────────────────────────────────────────────────────────────────
# MUST be the first two executable lines. The :- is critical for set -u safety.
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMODULE_LOADED=1

# ── Strict mode ───────────────────────────────────────────────────────────────
set -euo pipefail

# ── Internal state (_AB_MYMODULE_ prefix) ─────────────────────────────────────
readonly _AB_MYMODULE_VERSION="1.0.0"
_AB_MYMODULE_DEFAULT_NAME="world"

# ── Private helpers (_ab_mymodule_ prefix) ────────────────────────────────────
_ab_mymodule_validate_name() {
  local name="${1:-}"
  if [[ -z "${name}" ]]; then
    ab::error::throw "ab::mymodule::greet: name cannot be empty" 1
  fi
  if [[ "${#name}" -gt 100 ]]; then
    ab::error::throw "ab::mymodule::greet: name too long (max 100 chars)" 1
  fi
}

# ── Public API (ab::mymodule:: prefix) ────────────────────────────────────────

# Print a greeting message.
#
# Usage:
#   ab::mymodule::greet [NAME]
#
# Arguments:
#   NAME  — person to greet (default: "world")
#
# Output:
#   Prints "Hello, NAME!" to stdout
#
# Exit codes:
#   0 — success
#   1 — NAME is empty or too long
#
# Example:
#   ab::mymodule::greet "Alice"   # → Hello, Alice!
#   ab::mymodule::greet           # → Hello, world!
ab::mymodule::greet() {
  local name="${1:-${_AB_MYMODULE_DEFAULT_NAME}}"
  _ab_mymodule_validate_name "${name}"
  printf 'Hello, %s!\n' "${name}"
}

# Print the module version.
#
# Usage:
#   ab::mymodule::version
#
# Output:
#   Prints version string to stdout
ab::mymodule::version() {
  printf '%s\n' "${_AB_MYMODULE_VERSION}"
}
```

### Implementation Rules

| Rule | Good | Bad |
|---|---|---|
| Load guard | `[[ -n "${_AB_MOD_X:-}" ]]` | `[[ -n "${_AB_MOD_X}" ]]` (no `:-`) |
| Public prefix | `ab::mymodule::verb` | `mymodule_verb` or `verb` |
| Private prefix | `_ab_mymodule_helper` | `helper` or `mymodule_helper` |
| State prefix | `_AB_MYMODULE_VAR` | `MYMODULE_VAR` or `_mymodule_var` |
| Printf format | `printf '%s\n' "${val}"` | `echo "${val}"` or `printf "${val}"` |
| Local vars | `local name="$1"` | `name="$1"` (global leak) |
| Arithmetic | `x=$(( x + 1 ))` | `(( x++ ))` (exits with 0 under `set -e`) |
| Required arg | `local x="${1:?func: arg required}"` | `local x="$1"` (silent empty) |

---

## Step 5 — Register the Module

```bash
# Rebuild autoload.map and manifests.cache
bash bin/ab generate

# Verify registration
bash bin/ab inspect mymodule
ab list | grep mymodule
```

After `ab generate`, the module is available in `fast` and `ultra` boot modes.

---

## Step 6 — Write Tests

Every module must have a test file at `tests/modules/test_<name>.sh`.

```bash
#!/usr/bin/env bash
# =============================================================================
# Tests for: mymodule
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# IMPORTANT: disable plugins in all tests
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

ab::import mymodule

# ── Test helpers ──────────────────────────────────────────────────────────────
TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n  expected: %s\n  got:      %s\n' "$1" "${2:-?}" "${3:-?}"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_ne()   { [[ "$2" != "$3" ]] && _t_ok "$1" || _t_fail "$1" "!= $2" "$3"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "exit 0" "exit non-zero"; fi; }
_t_false(){ local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}" "exit non-zero" "exit 0"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ── Tests ─────────────────────────────────────────────────────────────────────

_t_hdr "ab::mymodule::greet"
_t_eq "default greeting"       "Hello, world!"  "$(ab::mymodule::greet)"
_t_eq "custom name"            "Hello, Alice!"  "$(ab::mymodule::greet Alice)"
_t_eq "name with spaces"       "Hello, Bob Smith!" "$(ab::mymodule::greet "Bob Smith")"
_t_eq "special chars in name"  "Hello, O'Brien!" "$(ab::mymodule::greet "O'Brien")"

_t_hdr "ab::mymodule::greet — error cases"
_t_false "empty name exits non-zero"  ab::mymodule::greet ""

_t_hdr "ab::mymodule::version"
_t_eq "returns version" "1.0.0" "$(ab::mymodule::version)"

_t_hdr "module properties"
_t_true "module is loaded" ab::registry::is_loaded "mymodule"

# ── Results ───────────────────────────────────────────────────────────────────
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed: %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed: %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

### Running Tests

```bash
# Run just your module's tests
bash tests/modules/test_mymodule.sh

# Run all tests
make test

# Run with verbose output
VERBOSE=1 bash tests/modules/test_mymodule.sh
```

---

## Step 7 — Validate

```bash
# Validate manifests (checks required fields, format, consistency)
bash bin/ab validate

# Run full QA pipeline (lint + validate + namespaces + tests + health)
make qa

# All stages must pass before submitting a PR
```

---

## Complete Example — `greeter` Module

A production-quality module with multiple functions, error handling, and tests.

### `modules/greeter/manifest.sh`

```bash
#!/usr/bin/env bash
AB_MODULE_ID="greeter"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Multi-language greeting utilities"
AB_MODULE_AUTHOR="Your Name"
AB_MODULE_LICENSE="MIT"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=("str" "log")
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("utility" "text")
AB_MODULE_EXPORTS=(
  "ab::greeter::hello"
  "ab::greeter::farewell"
  "ab::greeter::list_languages"
)
```

### `modules/greeter/greeter.sh`

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: greeter — Multi-language greeting utilities
# =============================================================================

[[ -n "${_AB_MOD_GREETER_LOADED:-}" ]] && return 0
readonly _AB_MOD_GREETER_LOADED=1

set -euo pipefail

# ── Internal state ────────────────────────────────────────────────────────────
ab::compat::declare_assoc _AB_GREETER_HELLOS
ab::compat::declare_assoc _AB_GREETER_FAREWELLS

ab::compat::assoc_set _AB_GREETER_HELLOS    "en" "Hello"
ab::compat::assoc_set _AB_GREETER_HELLOS    "es" "Hola"
ab::compat::assoc_set _AB_GREETER_HELLOS    "fr" "Bonjour"
ab::compat::assoc_set _AB_GREETER_HELLOS    "de" "Hallo"
ab::compat::assoc_set _AB_GREETER_HELLOS    "ar" "مرحبا"
ab::compat::assoc_set _AB_GREETER_FAREWELLS "en" "Goodbye"
ab::compat::assoc_set _AB_GREETER_FAREWELLS "es" "Adiós"
ab::compat::assoc_set _AB_GREETER_FAREWELLS "fr" "Au revoir"
ab::compat::assoc_set _AB_GREETER_FAREWELLS "de" "Auf Wiedersehen"
ab::compat::assoc_set _AB_GREETER_FAREWELLS "ar" "وداعا"

# ── Private helpers ───────────────────────────────────────────────────────────
_ab_greeter_validate_lang() {
  local lang="${1:-}"
  if ! ab::compat::assoc_has _AB_GREETER_HELLOS "${lang}"; then
    ab::error::throw "ab::greeter: unknown language '${lang}'. Use: $(ab::greeter::list_languages)" 1
  fi
}

# ── Public API ────────────────────────────────────────────────────────────────

# Print a greeting in the specified language.
#
# Usage:
#   ab::greeter::hello NAME [LANG]
#
# Arguments:
#   NAME — person to greet (required)
#   LANG — language code: en|es|fr|de|ar (default: en)
#
# Example:
#   ab::greeter::hello "Alice"        # → Hello, Alice!
#   ab::greeter::hello "Alice" "es"   # → Hola, Alice!
ab::greeter::hello() {
  local name="${1:?ab::greeter::hello: NAME is required}"
  local lang="${2:-en}"
  _ab_greeter_validate_lang "${lang}"
  local greeting
  greeting="$(ab::compat::assoc_get _AB_GREETER_HELLOS "${lang}")"
  printf '%s, %s!\n' "${greeting}" "${name}"
}

# Print a farewell in the specified language.
#
# Usage:
#   ab::greeter::farewell NAME [LANG]
ab::greeter::farewell() {
  local name="${1:?ab::greeter::farewell: NAME is required}"
  local lang="${2:-en}"
  _ab_greeter_validate_lang "${lang}"
  local farewell
  farewell="$(ab::compat::assoc_get _AB_GREETER_FAREWELLS "${lang}")"
  printf '%s, %s!\n' "${farewell}" "${name}"
}

# List available language codes.
#
# Usage:
#   ab::greeter::list_languages
#
# Output:
#   Space-separated list of language codes
ab::greeter::list_languages() {
  ab::compat::assoc_keys _AB_GREETER_HELLOS | tr '\n' ' '
}
```

---

## Critical Rules

### 1. Load Guard — `:-` is Mandatory

```bash
# ✅ CORRECT — safe with set -u
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0

# ❌ WRONG — "unbound variable" with set -u
[[ -n "${_AB_MOD_MYMODULE_LOADED}" ]] && return 0
```

`set -u` (nounset) treats any reference to an unset variable as an error. The `:-` expansion
provides an empty default, making the check safe before the variable is ever set.

### 2. Export List Must Be Complete

Every function that can be called via `ab::<module>::*` must be in `AB_MODULE_EXPORTS`. Functions
NOT in the export list:
- Will NOT get lazy stubs installed
- Will NOT appear in `ab inspect` output
- Will NOT be validated by `ab validate`

### 3. Arithmetic Safety

```bash
# ✅ SAFE — always evaluates to the new value, never exits non-zero
count=$(( count + 1 ))

# ❌ DANGEROUS — exits non-zero when count is 0 (under set -e)
(( count++ ))
(( ++count ))

# If you must use (( )):
(( count++ )) || true   # the || true prevents set -e from exiting
```

### 4. Printf Format Safety

```bash
# ✅ SAFE — format string prevents injection
printf '%s\n' "${user_input}"
printf '%d\n' "${number}"

# ❌ DANGEROUS — user input interpreted as format string
printf "${user_input}"   # if input is "%s%n", undefined behavior
echo "${user_input}"     # echo with -e flag may interpret escapes
```

### 5. Always Use `local` in Functions

```bash
# ✅ CORRECT — all variables local
ab::mymodule::process() {
  local input="$1"
  local result=""
  local count=0
  ...
}

# ❌ WRONG — global pollution
ab::mymodule::process() {
  input="$1"    # global!
  result=""     # global!
  count=0       # global!
  ...
}
```

### 6. Use Compat Layer for Cross-Shell Code

```bash
# ✅ PORTABLE
ab::compat::upper "${name}"
ab::compat::declare_assoc my_map
ab::compat::assoc_set my_map "key" "value"

# ❌ BASH-ONLY
echo "${name^^}"         # Bash 4+ only, fails in Zsh
declare -A my_map        # may behave differently in Zsh
```

---

## Common Mistakes

| Mistake | Symptom | Fix |
|---|---|---|
| Missing `:-` in load guard | "unbound variable" on first import | Add `:-` suffix |
| Function not in `AB_MODULE_EXPORTS` | Function unavailable after `ab::import` | Add to exports array |
| `(( counter++ ))` with `set -e` | Script exits at counter=0 | Use `counter=$(( counter + 1 ))` |
| Global variables in functions | Other modules' variables overwritten | Add `local` to every variable |
| `printf "${var}"` | Injection / format string errors | Use `printf '%s' "${var}"` |
| `${var^^}` in cross-shell code | Fails on Zsh | Use `ab::compat::upper "${var}"` |
| Not running `ab generate` | "module not found" in fast/ultra mode | Run `bash bin/ab generate` |
| Importing at file top (not in function) | Circular deps / load order errors | Import inside public functions or in `on_activate` |
| Missing `set -euo pipefail` | Silent failures | Add at top of module file |

---

## Advanced Patterns

### Optional Dependency Pattern

```bash
ab::mymodule::process_json() {
  local data="$1"
  if ab::capability::has json; then
    # Use the capability's backend
    case "$(ab::capability::backend json)" in
      jq)      printf '%s' "${data}" | jq . ;;
      python3) printf '%s' "${data}" | python3 -mjson.tool ;;
    esac
  else
    # Pure-bash fallback
    printf '%s' "${data}"   # best effort
    ab::log::warn "ab::mymodule::process_json: no JSON capability; output unformatted"
  fi
}
```

### Module-Level Initialization

```bash
# Run once when module is first sourced (not on import — on first stub call)
_ab_mymodule_init() {
  # expensive initialization — runs once
  _AB_MYMODULE_CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/astrabash/mymodule"
  mkdir -p "${_AB_MYMODULE_CACHE_DIR}"
}

# Call init at module load time (after load guard)
_ab_mymodule_init
```

### Accepting Multiple Arg Styles

```bash
ab::mymodule::format() {
  # Accept both: format "NAME" "VALUE" and format --name NAME --value VALUE
  local name="" value=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --name)  name="$2";  shift 2 ;;
      --value) value="$2"; shift 2 ;;
      *)       name="$1";  value="${2:-}"; shift 2 ;;
    esac
  done

  printf '%s=%s\n' "${name}" "${value}"
}
```

### Cleanup on Process Exit

```bash
# Register cleanup with signal handler (not plain `trap`)
_ab_mymodule_cleanup() {
  rm -f "${_AB_MYMODULE_TEMP_FILE:-}" 2>/dev/null || true
}
ab::signal::on EXIT _ab_mymodule_cleanup
```
