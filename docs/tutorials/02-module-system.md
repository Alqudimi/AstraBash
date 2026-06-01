# Tutorial 2: The Module System

Deep dive into how AstraBash modules work — importing, dependencies, lazy loading, and building your own module.

---

## How Modules Work

Every AstraBash module is two files:

```
modules/str/
  str.sh        ← implementation (functions)
  manifest.sh   ← metadata (ID, version, deps, exports)
```

When you call `ab::import str`, the loader:
1. Checks if `str` is already loaded (load guard — instant return)
2. Resolves `str`'s dependencies and imports them first
3. Sources `modules/str/str.sh`
4. Marks `str` as loaded

---

## Importing Modules

### Single import

```bash
source astrabash.sh

ab::import str
ab::str::trim "  hello  "    # → hello
```

### Multiple at once

```bash
ab::import log str math arr file
```

### Import at any point

```bash
source astrabash.sh
ab::import log

ab::log::info "Starting up"

# Import later — only when needed
if [[ "${USE_DOCKER}" == "1" ]]; then
  ab::import docker
  ab::docker::run myapp:latest
fi
```

---

## Understanding Lazy Loading

With `AB_BOOT_MODE=fast` (default), modules are **lazy** — they don't load until first import.

```bash
# At this point: 0 modules loaded
source astrabash.sh

# Now: str module loaded
ab::import str

# The autoload shim makes this work too:
ab::math::add 1 2    # math loaded automatically on first call
                     # (requires autoload.map)
```

### When to use `ab::import` explicitly

Always call `ab::import` at the top of your script:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

# ✅ Best practice: batch all imports at the top
ab::import log str math arr

# ... rest of script
```

This makes dependencies visible and avoids subtle timing issues.

---

## Module Dependencies

Modules can declare dependencies. The loader handles them automatically:

```bash
# If task.sh depends on log.sh, this single import loads both:
ab::import task
# → log loaded first (dependency)
# → task loaded second
```

You never need to manually import a module's dependencies.

### Checking dependencies

```bash
# See what a module depends on
ab::registry::get_deps "task"
# → log proc

# See the load order for a module
ab::resolver::resolve "task"
# → log proc task
```

---

## Module Metadata

Every module has a manifest:

```bash
# modules/str/manifest.sh
AB_MODULE_ID="str"
AB_MODULE_VERSION="1.2.0"
AB_MODULE_DESCRIPTION="String manipulation utilities"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1             # lazy-load (1) or eager-load (0)
AB_MODULE_DEPS=()            # dependencies (space-separated IDs)
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_EXPORTS=(
  "ab::str::trim"
  "ab::str::upper"
  "ab::str::lower"
  # ...
)
```

### Querying metadata

```bash
source astrabash.sh

# List all available modules
ab::registry::list_modules

# Get module info
ab::registry::get_version "str"
ab::registry::get_description "str"
ab::registry::is_loaded "str"   # exit 0 if loaded

# Count loaded modules
ab::registry::loaded_count
```

---

## Building Your First Module

Let's build a `colors` module (color name → hex).

### 1. Create the directory

```bash
mkdir -p modules/colors
```

### 2. Write the manifest

```bash
cat > modules/colors/manifest.sh << 'EOF'
#!/usr/bin/env bash
AB_MODULE_ID="colors"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Color name to hex conversion"
AB_MODULE_AUTHOR="YourName"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=("str")  # depends on str module
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_EXPORTS=(
  "ab::colors::to_hex"
  "ab::colors::is_valid"
  "ab::colors::list"
)
EOF
```

### 3. Write the implementation

```bash
cat > modules/colors/colors.sh << 'EOF'
#!/usr/bin/env bash
# AstraBash Module: colors — Color name to hex conversion

[[ -n "${_AB_MOD_COLORS_LOADED:-}" ]] && return 0
readonly _AB_MOD_COLORS_LOADED=1

# Internal color map
declare -A _AB_COLORS_MAP=(
  [red]="#FF0000"     [green]="#00FF00"  [blue]="#0000FF"
  [white]="#FFFFFF"   [black]="#000000"  [yellow]="#FFFF00"
  [cyan]="#00FFFF"    [magenta]="#FF00FF" [orange]="#FF8C00"
  [purple]="#800080"  [pink]="#FFC0CB"   [brown]="#A52A2A"
)

# Convert color name to hex
# Usage: ab::colors::to_hex NAME
ab::colors::to_hex() {
  local name
  name="$(ab::str::lower "${1}")"

  if [[ -n "${_AB_COLORS_MAP[${name}]+_}" ]]; then
    printf '%s' "${_AB_COLORS_MAP[${name}]}"
    return 0
  fi

  # Unknown color
  printf 'unknown' >&2
  return 1
}

# Check if a color name is valid
# Usage: ab::colors::is_valid NAME
ab::colors::is_valid() {
  local name
  name="$(ab::str::lower "${1}")"
  [[ -n "${_AB_COLORS_MAP[${name}]+_}" ]]
}

# List all available color names
ab::colors::list() {
  printf '%s\n' "${!_AB_COLORS_MAP[@]}" | sort
}
EOF
```

### 4. Write a test

```bash
cat > tests/modules/test_colors.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import colors

PASSED=0; FAILED=0
_t_ok()   { PASSED=$(( PASSED + 1 )); printf '  ✔ %s\n' "$1"; }
_t_fail() { FAILED=$(( FAILED + 1 )); printf '  ✖ %s (exp=%s got=%s)\n' "$1" "${2}" "${3}"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }

_t_eq "red hex"   "#FF0000" "$(ab::colors::to_hex red)"
_t_eq "BLUE hex"  "#0000FF" "$(ab::colors::to_hex BLUE)"  # case-insensitive
ab::colors::is_valid "green" && _t_ok "green is valid" || _t_fail "green validity"
! ab::colors::is_valid "neon" && _t_ok "neon is invalid" || _t_fail "neon validity"

LISTED="$(ab::colors::list | wc -l | tr -d ' ')"
[[ "${LISTED}" -ge 12 ]] && _t_ok "list has 12+ colors" || _t_fail "list count" "12+" "${LISTED}"

printf '\n── Results ──\n  Passed: %d  Failed: %d\n\n' "${PASSED}" "${FAILED}"
[[ "${FAILED}" -eq 0 ]] || exit 1
EOF
bash tests/modules/test_colors.sh
```

### 5. Regenerate the autoload map

```bash
bash bin/ab generate
```

### 6. Use your module

```bash
source astrabash.sh
ab::import colors

HEX="$(ab::colors::to_hex "blue")"
ab::log::info "Blue hex: ${HEX}"

ab::colors::is_valid "orange" && ab::log::info "Orange is valid"

ab::log::info "Available colors:"
ab::colors::list | while IFS= read -r color; do
  printf '  %-12s → %s\n' "${color}" "$(ab::colors::to_hex "${color}")"
done
```

---

## Module Best Practices

### 1. Always use the load guard

```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1
```

### 2. Namespace everything

```bash
# Public functions: ab::<module>::<verb>
ab::colors::to_hex

# Private functions: _ab_<module>_<name>
_ab_colors_normalize_name

# Internal variables: _AB_<MODULE>_<VAR>
_AB_COLORS_MAP
```

### 3. Use the compat layer for cross-shell code

```bash
# ❌ Bash-only
declare -A MY_MAP
MY_MAP["key"]="value"

# ✅ Cross-shell
ab::compat::declare_assoc MY_MAP
ab::compat::assoc_set MY_MAP "key" "value"
```

### 4. Keep module scope clean

```bash
# ✅ local for all function variables
ab::colors::to_hex() {
  local name   # ← always local in functions
  name="$(ab::str::lower "${1}")"
  # ...
}

# ❌ Never use globals for function temps
ab::colors::to_hex() {
  name="${1}"  # pollutes global scope!
}
```

---

## The Load Guard Pattern (Why It Works)

```bash
# This is idempotent — safe to call 100 times
ab::import str    # first call: loads str.sh
ab::import str    # second call: hits guard, returns immediately
ab::import str    # third call: same — instant return
```

The guard (`_AB_MOD_STR_LOADED`) is set inside `str.sh` itself. This means:
- The loader doesn't have to track state separately
- Even if the file is sourced outside of `ab::import`, the guard works
- Multiple scripts can safely import the same module

---

## Next Steps

- [Tutorial 3: Async Tasks](03-async-tasks.md) — background jobs and callbacks
- [Creating Modules](../module-system/creating-modules.md) — complete module authoring guide
- [API Reference](../api/index.md) — explore all 29+ available modules
