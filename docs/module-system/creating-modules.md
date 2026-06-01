# Creating Modules

A step-by-step guide to building production-quality AstraBash modules.

---

## Before You Start

Ask these questions:
1. Does this belong in the standard library, or should it be a plugin?
2. Is there an existing module that covers this partially?
3. What is the minimal API surface that covers the use cases?
4. What are the Bash/Zsh compatibility requirements?

**Modules** = feature libraries (string ops, math, HTTP client)
**Plugins** = cross-cutting runtime extensions (hooks, integrations, custom boot behaviors)

If your feature subscribes to events or needs boot-time initialization, make it a plugin. If it's a collection of utility functions, make it a module.

---

## Step 1 — Create the Directory

```bash
mkdir -p modules/mymodule
```

---

## Step 2 — Write the Implementation

```bash
cat > modules/mymodule/mymodule.sh << 'EOF'
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: mymodule — Brief one-line description
# Version: 1.0.0
# =============================================================================

# ── Load guard (REQUIRED — must be first two executable lines) ───────────────
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMODULE_LOADED=1

# ── Module dependencies (sourced by ab::import via manifest) ─────────────────
# (do not source here; declare in manifest.sh AB_MODULE_DEPS)

# ── Internal state (use _AB_MYMODULE_ prefix) ────────────────────────────────
_AB_MYMODULE_DEFAULT_NAME="world"

# ── Public API ───────────────────────────────────────────────────────────────

# Greet a person by name.
#
# Usage: ab::mymodule::greet [NAME]
# Args:
#   NAME  (optional) Name to greet. Default: "world"
# Output: Greeting string on stdout
# Exit:   0 on success
#
ab::mymodule::greet() {
  local name="${1:-${_AB_MYMODULE_DEFAULT_NAME}}"
  printf 'Hello, %s!\n' "${name}"
}

# Add two integers.
#
# Usage: ab::mymodule::add NUM1 NUM2
# Args:
#   NUM1  First integer
#   NUM2  Second integer
# Output: Sum on stdout
# Exit:   0 on success, 1 if args missing
#
ab::mymodule::add() {
  local a="${1:?Usage: ab::mymodule::add NUM1 NUM2}"
  local b="${2:?Usage: ab::mymodule::add NUM1 NUM2}"
  printf '%d\n' "$(( a + b ))"
}
EOF
```

### Key Rules for Implementation Files

**Safe arithmetic** — always use assignment form, never `(( counter++ ))` when counter may be 0:
```bash
count=$(( count + 1 ))   # CORRECT
(( count++ ))            # WRONG under set -e when count=0
```

**`printf` with format strings** — never pass a variable as the format:
```bash
printf '%s\n' "${value}"   # CORRECT
printf "${value}\n"         # WRONG — format injection
printf '%d\n' -1            # CORRECT
printf '-1'                 # WRONG — treated as flag on some systems
```

**Cross-shell compatibility** — use compat layer for shell-specific syntax:
```bash
# Uppercase
ab::import str
upper="$(ab::str::upper "${var}")"   # CORRECT
upper="${var^^}"                      # BASH-ONLY — avoid in modules
```

**HTML escaping** — never use `&` in parameter expansion replacement:
```bash
result="$(printf '%s' "${input}" | sed 's/</\&lt;/g')"   # CORRECT
result="${input//</&lt;}"                                   # WRONG on Bash 5.2+
```

---

## Step 3 — Write the Manifest

```bash
cat > modules/mymodule/manifest.sh << 'EOF'
#!/usr/bin/env bash
# Manifest: mymodule — Brief one-line description

AB_MODULE_ID="mymodule"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Brief one-line description of what this module does"
AB_MODULE_AUTHOR="Your Name"
AB_MODULE_LAZY=1                             # 1=on demand, 0=eager at boot
AB_MODULE_DEPS=()                            # required modules (auto-imported)
AB_MODULE_OPTIONAL_DEPS=("json")             # nice-to-have (NOT auto-imported)
AB_MODULE_REQUIRES=()                        # external commands to check at import
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("utility")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::mymodule::greet"
  "ab::mymodule::add"
)
EOF
```

### Manifest Fields Reference

| Field | Required | Description |
|---|---|---|
| `AB_MODULE_ID` | ✅ | Unique identifier — matches directory name |
| `AB_MODULE_VERSION` | ✅ | SemVer string |
| `AB_MODULE_DESCRIPTION` | ✅ | One-line description |
| `AB_MODULE_AUTHOR` | ✅ | Author name |
| `AB_MODULE_LAZY` | ✅ | `1` = lazy (default), `0` = eager |
| `AB_MODULE_DEPS` | ✅ | Array of required module IDs |
| `AB_MODULE_OPTIONAL_DEPS` | ✅ | Array of optional module IDs |
| `AB_MODULE_REQUIRES` | ✅ | Array of required external commands |
| `AB_MODULE_COMPAT` | ✅ | Array: `bash4`, `bash5`, `zsh` |
| `AB_MODULE_TAGS` | ✅ | Array of category tags |
| `AB_MODULE_EXPORTS` | ✅ | Array of all public function names |

**The `AB_MODULE_EXPORTS` list must exactly match the function names defined in the module file.** This is how the autoload engine knows what stubs to install.

---

## Step 4 — Register the Module

```bash
bash bin/ab generate
```

This regenerates `generated/autoload.map` and `generated/manifests.cache`. Without this step, `ab::import mymodule` will fail in `fast` and `ultra` boot modes.

Verify registration:
```bash
ab::registry::list_modules | grep mymodule   # should print "mymodule"
```

---

## Step 5 — Write the Test

```bash
cat > tests/modules/test_mymodule.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import mymodule

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_false(){ local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "greet"
_t_eq "default name"     "Hello, world!"   "$(ab::mymodule::greet)"
_t_eq "custom name"      "Hello, Alice!"   "$(ab::mymodule::greet Alice)"
_t_eq "numeric name"     "Hello, 42!"      "$(ab::mymodule::greet 42)"

_t_hdr "add"
_t_eq "positive sum"     "30"     "$(ab::mymodule::add 10 20)"
_t_eq "negative result"  "-5"     "$(ab::mymodule::add 10 -15)"
_t_eq "zero"             "0"      "$(ab::mymodule::add 0 0)"
_t_eq "large numbers"    "1000"   "$(ab::mymodule::add 999 1)"

_t_hdr "error cases"
_t_false "add missing arg" ab::mymodule::add 10

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
EOF
```

Run the test:
```bash
bash tests/modules/test_mymodule.sh
```

---

## Step 6 — Full QA Pass

```bash
make qa
```

All four stages must pass:
1. `shfmt` format check
2. `shellcheck` static analysis
3. Full test suite (including your new test)
4. Health check (162 assertions)

---

## Step 7 — Document the API

Add your module to `docs/api/modules.md`:

```markdown
## mymodule — Brief description

```bash
ab::import mymodule
```

### `ab::mymodule::greet [NAME]`
Greets a person by name.

**Parameters:**
- `NAME` (optional) — name to greet. Default: `"world"`

**Output:** Greeting string on stdout

**Example:**
```bash
ab::mymodule::greet "Alice"   # → Hello, Alice!
ab::mymodule::greet            # → Hello, world!
```
```

---

## Checklist

```
[ ] modules/mymodule/mymodule.sh created
[ ] Load guard is first two executable lines
[ ] All functions follow ab::mymodule::* naming
[ ] No Bash-only syntax (use compat layer)
[ ] Safe arithmetic (counter=$(( counter + 1 )) not (( counter++ )) when counter may be 0)
[ ] printf always uses format strings
[ ] modules/mymodule/manifest.sh created
[ ] AB_MODULE_EXPORTS lists every public function exactly
[ ] AB_MODULE_DEPS lists all required modules
[ ] bash bin/ab generate run
[ ] tests/modules/test_mymodule.sh created with ≥ 10 assertions
[ ] make qa passes (all 4 stages)
[ ] docs/api/modules.md updated
[ ] CHANGELOG.md [Unreleased] section updated
```
