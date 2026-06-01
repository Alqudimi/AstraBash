# Module System

> Complete reference for AstraBash's module system — how modules are loaded, organized,
> managed, and extended. For building your own module, see [Creating Modules](Creating-Modules).

---

## Table of Contents

- [Core Concepts](#core-concepts)
- [Import API](#import-api)
- [Lazy Loading Deep Dive](#lazy-loading-deep-dive)
- [Dependency Resolution](#dependency-resolution)
- [Module Anatomy](#module-anatomy)
- [Manifest Fields Reference](#manifest-fields-reference)
- [Load Guard — Why and How](#load-guard--why-and-how)
- [Naming Conventions](#naming-conventions)
- [Module Catalog by Category](#module-catalog-by-category)
- [Module Discovery and Registration](#module-discovery-and-registration)
- [Registry API](#registry-api)
- [After Adding a Module](#after-adding-a-module)
- [Module Compatibility](#module-compatibility)

---

## Core Concepts

### 1. Explicit Imports

Nothing is automatically available. Every module must be explicitly imported before its
functions can be called:

```bash
ab::import str           # explicit — you know exactly what you are using
ab::import log str math  # multiple in one call
```

### 2. Idempotent

Importing the same module multiple times is identical to importing it once:

```bash
ab::import str
ab::import str   # no-op — load guard prevents any work
ab::import str   # no-op — safe from any number of files or modules
```

This property is guaranteed by the **load guard** pattern in every module file.

### 3. Lazy Loading (Default)

Most modules (`AB_MODULE_LAZY=1`) are NOT sourced when you call `ab::import`. Instead,
lightweight **stub functions** are installed. The real implementation is sourced only on the
first call to any function:

```bash
ab::import task             # installs stub for ab::task::run_async etc. (~0.1ms each)
ab::task::run_async sleep 1 # FIRST CALL: sources task.sh (~5ms), then runs
ab::task::run_async sleep 1 # SUBSEQUENT: goes directly to real function (~0ms)
```

### 4. Automatic Dependency Resolution

When you import a module, all its dependencies are automatically imported in correct order:

```bash
# task depends on: log, str
# str depends on: nothing
# log depends on: str
ab::import task    # imports: str, log, task (in correct order)
```

### 5. Zero Global Leaks

Public functions use `ab::<module>::<verb>` prefix. Internal functions use `_ab_<module>_`.
Internal variables use `_AB_<MODULE>_`. Nothing leaks into the global namespace silently.

---

## Import API

```bash
# Basic import
ab::import str                   # one module
ab::import log str task          # multiple modules in one call

# Require (fatal if not found)
ab::require http                 # same as import, but exits 1 if module not found

# Check if loaded
ab::registry::is_loaded str      # exit 0 if loaded; exit 1 if not

# After boot, always available (no ab::import needed):
ab::registry::*
ab::lock::*
ab::events::*
ab::cache::*
# ... all other runtime subsystem functions
```

### Import Error Messages

| Error | Cause | Fix |
|---|---|---|
| `module not found: mymodule` | Module not in registry | Run `bash bin/ab generate` |
| `circular dependency: A → B → A` | Module dependency cycle | Remove circular dep |
| `requires: curl not found` | Missing external command | Install the command |
| `incompatible: requires bash5` | Shell too old | Upgrade shell or use compatible module |

---

## Lazy Loading Deep Dive

### Phase 1: `ab::import task` (import time)

```
1. resolver: build dep order → [str, log, task]
2. For each dep (str, log, task):
   a. registry: mark_loaded(dep)
   b. autoload: for each export in dep's manifest:
      install stub function:

        ab::task::run_async() {
          unset -f ab::task::run_async         # remove stub
          source "${AB_ROOT_DIR}/modules/task/task.sh"  # source real
          ab::task::run_async "$@"             # call real
        }
```

### Phase 2: First call to `ab::task::run_async`

```
1. Stub executes
2. unset -f ab::task::run_async     ← remove self
3. source modules/task/task.sh       ← source real implementation
   ├── load guard: _AB_MOD_TASK_LOADED not set → continue
   ├── define ab::task::run_async (real)
   ├── define ab::task::wait (real)
   ├── define ab::task::status (real)
   └── readonly _AB_MOD_TASK_LOADED=1
4. ab::task::run_async "$@"          ← call real function with original args
5. function completes normally
```

### Phase 3: All subsequent calls

```
Direct call to real ab::task::run_async — no stub overhead.
```

### Checking if a Function is Still a Stub

```bash
# Check stub status
ab::autoload::is_stub ab::task::run_async   # exit 0 if still a stub

# Inspect the function body
declare -f ab::task::run_async   # shows "unset -f" if stub
```

---

## Dependency Resolution

The resolver uses **Kahn's algorithm** for topological sorting:

```
Given: task → [log, str], log → [str], str → []

1. Build adjacency list:
   task: [log, str]
   log:  [str]
   str:  []

2. Compute in-degrees:
   task: 0 (nothing depends on task)
   log:  1 (task depends on log)
   str:  2 (log and task both depend on str)

3. Start queue with in-degree 0: [task]
   Wait — but user requested task. Force-add task to resolve order.
   Actually: find all of task's deps recursively, then sort.

4. Kahn's sort result: [str, log, task]
   (dependencies come before dependents)
```

**Circular dependency detection:**

If after processing all nodes, any node still has in-degree > 0, a cycle exists.
AstraBash throws a fatal error and names the cycle.

```bash
# Visualize dependency tree
bash bin/ab deps task
# Output:
# task
# ├── log
# │   └── str
# └── str (already shown)
```

---

## Module Anatomy

```
modules/<name>/
├── <name>.sh       ← implementation
└── manifest.sh     ← metadata
```

### `<name>.sh` Structure

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: <name> — <short description>
# =============================================================================

# ── Load guard ─────────────────────────────────────────────────────────────
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1

# ── Strict mode ─────────────────────────────────────────────────────────────
set -euo pipefail

# ── Internal state (_AB_<NAME>_ prefix) ─────────────────────────────────────
_AB_<NAME>_VERSION="1.0.0"

# ── Private helpers (_ab_<name>_ prefix) ────────────────────────────────────
_ab_<name>_internal() { ... }

# ── Public API (ab::<name>::) ────────────────────────────────────────────────
ab::<name>::function() { ... }
```

### `manifest.sh` Structure

```bash
#!/usr/bin/env bash
AB_MODULE_ID="<name>"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="One-line description"
AB_MODULE_AUTHOR="Author"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("category")
AB_MODULE_EXPORTS=(
  "ab::<name>::function1"
  "ab::<name>::function2"
)
```

---

## Manifest Fields Reference

| Field | Type | Required | Description |
|---|---|---|---|
| `AB_MODULE_ID` | String | ✅ | Unique ID; must match directory name |
| `AB_MODULE_VERSION` | SemVer | ✅ | e.g., `1.0.0` |
| `AB_MODULE_DESCRIPTION` | String | ✅ | One-line description |
| `AB_MODULE_AUTHOR` | String | ✅ | Author name |
| `AB_MODULE_LAZY` | 0 or 1 | ✅ | 1 = lazy (default), 0 = eager |
| `AB_MODULE_DEPS` | Array | ✅ | Auto-imported before this module |
| `AB_MODULE_OPTIONAL_DEPS` | Array | ✅ | Checked but NOT auto-imported |
| `AB_MODULE_REQUIRES` | Array | ✅ | External commands; import fails if missing |
| `AB_MODULE_COMPAT` | Array | ✅ | Supported shells: bash4, bash5, zsh |
| `AB_MODULE_TAGS` | Array | ✅ | Classification tags for `ab list <tag>` |
| `AB_MODULE_EXPORTS` | Array | ✅ | ALL public function names (must be complete) |

---

## Load Guard — Why and How

The load guard is the mechanism that makes imports idempotent:

```bash
# Load guard — MUST be the first two executable lines
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMODULE_LOADED=1
```

### Why `:-` is Critical

Under `set -u` (nounset mode, which AstraBash uses everywhere), referencing an unset variable
is a fatal error:

```bash
set -u
echo "${UNDEFINED_VAR}"   # → bash: UNDEFINED_VAR: unbound variable

# Without :-: first import fails (variable not set yet)
[[ -n "${_AB_MOD_STR_LOADED}" ]] && return 0   # ERROR on first import

# With :-: empty default, never errors
[[ -n "${_AB_MOD_STR_LOADED:-}" ]] && return 0  # safe always
```

### Why `readonly`

`readonly` prevents any code from accidentally setting `_AB_MOD_STR_LOADED=0` and bypassing
the guard. Once set, it can never be changed.

### What Happens on Second Import

```
Second call: ab::import str
  ↓
autoload stub for ab::str::trim fires
  ↓
stub sources modules/str/str.sh
  ↓
load guard: _AB_MOD_STR_LOADED is "1" → return 0 immediately
  ↓
stub continues: calls real ab::str::trim
```

Wait — does the stub re-source the file on every call?

Actually: after the FIRST call to `ab::str::trim`, the stub replaces itself with the real
function. The stub only exists until the first call. After that, the real function is called
directly, and the load guard is never hit again.

---

## Naming Conventions

| Item | Pattern | Example |
|---|---|---|
| Module ID | `lowercase` | `str`, `task`, `http` |
| Public function | `ab::<module>::<verb>` | `ab::str::trim` |
| Private function | `_ab_<module>_<name>` | `_ab_str_expand` |
| Load guard var | `_AB_MOD_<MODULE>_LOADED` | `_AB_MOD_STR_LOADED` |
| Internal state | `_AB_<MODULE>_<VAR>` | `_AB_STR_DEFAULT_ENCODING` |
| Module directory | `modules/<name>/` | `modules/str/` |
| Implementation file | `<name>.sh` | `str.sh` |
| Manifest file | `manifest.sh` | `manifest.sh` |

**The convention is not optional.** The autoloader, registry, and test infrastructure all
rely on these patterns. Deviating will break functionality.

---

## Module Catalog by Category

### Text & Formatting

| Module | Key Functions | Common Use |
|---|---|---|
| `str` | `trim`, `upper`, `lower`, `replace`, `split`, `contains`, `starts_with`, `pad_left`, `pad_right`, `repeat` | String manipulation |
| `fmt` | `align_left`, `align_right`, `center`, `table_row`, `banner`, `hr`, `box` | Terminal formatting |
| `format` | `bytes`, `duration_s`, `number`, `percent`, `truncate`, `plural` | Human-readable output |
| `template` | `render`, `escape_html`, `slug`, `strip_ansi` | Template rendering |
| `color` | `red`, `green`, `blue`, `yellow`, `cyan`, `bold`, `dim`, `reset`, `rgb` | ANSI colors |
| `ansi` | `cursor_up`, `cursor_down`, `erase_line`, `erase_screen`, `style` | Raw ANSI sequences |

### Data

| Module | Key Functions | Common Use |
|---|---|---|
| `arr` | `push`, `pop`, `shift`, `unshift`, `each`, `map`, `filter`, `sort`, `unique`, `contains`, `join` | Array operations |
| `math` | `add`, `sub`, `mul`, `div`, `mod`, `max`, `min`, `abs`, `pow`, `clamp`, `rand` | Integer arithmetic |
| `json` | `get`, `set`, `array`, `object`, `parse`, `pretty`, `compact`, `keys`, `values` | JSON processing |
| `store` | `set`, `get`, `has`, `delete`, `list`, `dump`, `load`, `flush` | Persistent KV storage |
| `schema` | `validate`, `require`, `type_check`, `pattern` | Data validation |
| `ini` | `parse`, `get`, `set`, `sections`, `write` | INI file processing |
| `dotenv` | `load`, `export_all`, `get`, `list` | .env file processing |

### I/O & System

| Module | Key Functions | Common Use |
|---|---|---|
| `log` | `debug`, `info`, `success`, `warn`, `error`, `fatal`, `raw` | Structured logging |
| `file` | `read`, `write`, `append`, `exists`, `size`, `copy`, `move`, `delete`, `watch` | File operations |
| `path` | `join`, `dirname`, `basename`, `expand`, `relative`, `normalize`, `extension` | Path manipulation |
| `env` | `require`, `default`, `get`, `set`, `export_all`, `load_file`, `list` | Environment vars |
| `os` | `is_linux`, `is_macos`, `is_ci`, `distro`, `arch`, `kernel`, `user` | OS detection |
| `proc` | `is_running`, `signal`, `wait`, `children`, `tree` | Process management |
| `net` | `is_port_open`, `resolve`, `ping`, `interface_ip` | Network utilities |

### Async & Concurrency

| Module | Key Functions | Common Use |
|---|---|---|
| `task` | `run_async`, `wait`, `status`, `output`, `run_parallel`, `run_pool`, `cancel` | Async execution |
| `mutex` | `acquire`, `release`, `with`, `try_acquire`, `is_held` | Named mutexes |
| `retry` | `run`, `exponential`, `with_timeout`, `on_error` | Retry with backoff |
| `queue` | `push`, `pop`, `peek`, `size`, `is_empty` | FIFO queue |
| `pipeline` | `pipe`, `chain`, `split`, `merge` | Pipeline processing |

### DevOps

| Module | Key Functions | Common Use |
|---|---|---|
| `http` | `get`, `post`, `put`, `delete`, `download`, `with_auth`, `with_retry` | HTTP client |
| `git` | `status`, `branch`, `commit`, `tag`, `log`, `diff`, `push`, `clone` | Git operations |
| `docker` | `build`, `run`, `exec`, `push`, `pull`, `images`, `containers`, `logs` | Docker client |

### UI & Interaction

| Module | Key Functions | Common Use |
|---|---|---|
| `spinner` | `start`, `stop`, `update`, `with_spinner` | Terminal spinners |
| `progress` | `bar`, `percent`, `step`, `finish`, `update` | Progress bars |
| `prompt` | `ask`, `confirm`, `choose`, `password`, `multi_select` | Interactive prompts |
| `table` | `render`, `add_row`, `set_header`, `column_widths` | Tabular output |
| `ui` | `header`, `success`, `warning`, `error`, `separator` | UI components |

### Utilities

| Module | Key Functions | Common Use |
|---|---|---|
| `time` | `now`, `format`, `elapsed`, `sleep_until`, `timestamp`, `diff` | Time operations |
| `crypto` | `sha256`, `md5`, `base64_encode`, `base64_decode`, `random_hex`, `hmac` | Hashing/encoding |
| `notify` | `send`, `info`, `warn`, `error`, `success` | Desktop notifications |
| `clipboard` | `copy`, `paste`, `clear`, `copy_file` | Clipboard access |
| `uuid` | `v4`, `v5`, `is_valid`, `parse` | UUID generation |
| `semver` | `compare`, `gte`, `lte`, `increment`, `parse`, `valid` | Version comparison |

### Runtime

| Module | Key Functions | Common Use |
|---|---|---|
| `cli` | `parse`, `flag`, `option`, `positional`, `usage`, `complete` | CLI argument parsing |
| `assert` | `equals`, `not_equals`, `contains`, `matches`, `exits_0`, `file_exists` | Assertions |
| `validate` | `not_empty`, `is_integer`, `is_url`, `is_email`, `max_length` | Input validation |
| `bench` | `start`, `stop`, `report`, `compare` | Benchmarking |

---

## Module Discovery and Registration

### Boot-Time Discovery

How modules enter the registry depends on `AB_BOOT_MODE`:

| Mode | Discovery Method | Always Current? |
|---|---|---|
| `ultra` | Read `generated/manifests.cache` | After `ab build` |
| `minimal` | None (per-module on-demand) | Yes (lazy) |
| `fast` | Read `generated/autoload.map` | After `ab generate` |
| `scan` | Filesystem scan of `modules/*/manifest.sh` | Always |
| `preload` | Read map + eager-source non-lazy modules | After `ab generate` |

### On-Demand Discovery (`minimal` mode)

In `minimal` mode, modules are discovered when first imported:

```bash
AB_BOOT_MODE=minimal
source astrabash.sh

# Registry is empty here
ab::registry::list_modules   # prints nothing

ab::import str   # triggers on-demand manifest read for str
ab::registry::list_modules   # prints: str
```

---

## Registry API

Inspect and query the module registry:

```bash
# After boot
ab::registry::list_modules            # print all registered module IDs
ab::registry::is_loaded str           # exit 0 if loaded
ab::registry::get_exports str         # print space-separated export list
ab::registry::get_deps str            # print dependencies
ab::registry::get_version str         # print version
ab::registry::get_path str            # print path to .sh file
ab::registry::stats                   # print count and loaded_count (fork-free)

# From CLI
bash bin/ab list modules              # all modules with descriptions
bash bin/ab inspect str               # full detail for one module
bash bin/ab deps task                 # dependency tree
```

---

## After Adding a Module

```bash
# 1. Create the module files
mkdir -p modules/mymodule
# ... write manifest.sh and mymodule.sh ...

# 2. Regenerate boot artifacts
bash bin/ab generate              # fast: just maps
bash bin/ab build                 # full: validate + generate + syntax check

# 3. Verify
bash bin/ab inspect mymodule      # shows module info
bash -c '
  source astrabash.sh
  ab::import mymodule
  echo "Import OK"
'

# 4. Run tests
bash tests/modules/test_mymodule.sh
make qa
```

---

## Module Compatibility

### Declaring Shell Compatibility

```bash
# In manifest.sh:
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")    # all shells
AB_MODULE_COMPAT=("bash5" "zsh")            # requires Bash 5+ for ${var@U}
AB_MODULE_COMPAT=("bash4" "bash5")          # Bash-only (uses Bash-specific syntax)
```

### Using the Compat Layer for Cross-Shell Code

```bash
# String case (Bash: ${var^^}, Zsh: ${(U)var})
ab::compat::upper "${str}"     # portable
ab::compat::lower "${str}"     # portable

# Associative arrays
ab::compat::declare_assoc my_map          # portable
ab::compat::assoc_set my_map "key" "val"  # portable
ab::compat::assoc_get my_map "key"        # portable

# Function existence
ab::compat::fn_exists my_func             # portable

# High-res time
ab::compat::hrtime_ms                     # portable, zero subshells
```
