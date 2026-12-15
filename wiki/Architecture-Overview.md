# Architecture Overview

> Deep-dive into AstraBash's four-layer architecture, 14 runtime subsystems, and key design
> decisions. For the boot sequence trace, see [Boot Sequence](Boot-Sequence).

---

## Table of Contents

- [Four-Layer Architecture](#four-layer-architecture)
- [Layer 1 — Entry Point](#layer-1--entry-point)
- [Layer 2 — Runtime Kernel](#layer-2--runtime-kernel)
- [Layer 3 — Module Library](#layer-3--module-library)
- [Layer 4 — Plugin System](#layer-4--plugin-system)
- [Data Flow: ab::import](#data-flow-abimport)
- [Data Flow: Async Task](#data-flow-async-task)
- [Generated Artifacts](#generated-artifacts)
- [Key Design Decisions](#key-design-decisions)
- [Extending the Architecture](#extending-the-architecture)

---

## Four-Layer Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│  LAYER 4: Plugin System                                                      │
│  plugins/<name>/plugin.sh + plugin.manifest                                  │
│  Auto-activated at boot · Full event bus access · Lifecycle hooks            │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 3: Module Library (29+ modules)                                       │
│  modules/<name>/<name>.sh + manifest.sh                                      │
│  Loaded on demand · Lazy stubs · Idempotent · Self-describing               │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 2: Runtime Kernel (14 subsystems)                                     │
│  runtime/kernel.sh → compat → registry → error → cache → profiler →         │
│  events → signal → lock → context → capability → manifest → resolver →      │
│  autoload → plugin                                                           │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 1: Entry Point                                                        │
│  astrabash.sh — source this file                                             │
│  Double-source guard · Environment setup · Boot mode selection               │
└─────────────────────────────────────────────────────────────────────────────┘
```

The layers have a strict dependency hierarchy: each layer only depends on layers below it.
Modules never directly access plugin internals. Plugins never modify the kernel. The kernel
never imports user modules.

---

## Layer 1 — Entry Point

**File:** `astrabash.sh`

This is the only file users ever source. Its responsibilities are deliberately minimal:

```bash
# 1. Double-source guard
[[ -n "${_AB_LOADED:-}" ]] && return 0
readonly _AB_LOADED=1

# 2. Environment
export AB_VERSION="2.3.0"
export AB_ROOT_DIR="${AB_ROOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)}"
export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"
export AB_PLUGINS_ENABLED="${AB_PLUGINS_ENABLED:-1}"

# 3. Shell detection
if [[ -n "${ZSH_VERSION:-}" ]]; then
  export AB_SHELL="zsh"
else
  export AB_SHELL="bash"
fi

# 4. Hand off to kernel
source "${AB_ROOT_DIR}/runtime/kernel.sh"
```

**Design choice:** `astrabash.sh` defines NO user-facing functions. This means users can never
accidentally bypass the module system by sourcing the entry point twice.

**`AB_ROOT_DIR` auto-detection:** Uses `${BASH_SOURCE[0]}` (Bash) or `$0` (Zsh) to find the
directory containing `astrabash.sh`. This allows the framework to work from any install path
without configuration — both `~/.local/share/astrabash/astrabash.sh` and
`/opt/astrabash/astrabash.sh` work identically.

---

## Layer 2 — Runtime Kernel

**Files:** `runtime/kernel.sh` and the 14 subsystems

The kernel loads all 14 subsystems unconditionally — they are always available after boot,
regardless of boot mode. The boot mode only affects module discovery (Layer 3).

### Boot Order and Dependency Graph

```
compat.sh          ← loaded first; zero dependencies
    │
    ├── registry.sh     depends on: compat
    │   │
    │   ├── error.sh        depends on: compat, registry
    │   │
    │   ├── cache.sh        depends on: compat, registry
    │   │   │
    │   │   ├── profiler.sh     depends on: compat, cache
    │   │   │
    │   │   └── events.sh       depends on: compat, registry
    │   │       │
    │   │       ├── signal.sh       depends on: events
    │   │       │
    │   │       └── lock.sh         depends on: compat (uses mkdir)
    │   │           │
    │   │           └── context.sh      depends on: registry
    │   │               │
    │   │               └── capability.sh   depends on: registry, events
    │   │                   │
    │   │                   ├── manifest.sh     depends on: registry, cache
    │   │                   │   │
    │   │                   │   └── resolver.sh     depends on: manifest, registry
    │   │                   │       │
    │   │                   │       └── autoload.sh     depends on: resolver, registry
    │   │                   │           │
    │   │                   │           └── plugin.sh       depends on: autoload, events
```

### The 14 Subsystems — Deep Reference

#### 1. `runtime/compat.sh` — Cross-Shell Abstraction

The foundation. Every other subsystem uses it. Provides a unified API for:

- **Associative arrays** — `declare -A` (Bash) vs `typeset -A` (Zsh) semantics differ subtly
- **Array count** — `${#assoc[@]}` with `set -u` triggers a nounset error on empty arrays in
  Bash 4.x; the compat layer handles this with `set +u` guard and immediate restore
- **String case** — `${str^^}` (Bash 4+) vs `${(U)str}` (Zsh parameter expansion)
- **Function existence** — `declare -F fn` (Bash) vs `whence -f fn` (Zsh)
- **High-resolution time** — `$EPOCHREALTIME` on both, but must be massaged to milliseconds

```bash
# Public API
ab::compat::declare_assoc    NAME
ab::compat::assoc_set        NAME KEY VALUE
ab::compat::assoc_get        NAME KEY           # prints value
ab::compat::assoc_keys       NAME               # prints keys, one per line
ab::compat::assoc_has        NAME KEY           # exit 0/1
ab::compat::assoc_unset      NAME KEY
ab::compat::assoc_count      NAME [OUTPUT_VAR]  # fork-free: prints or stores count
ab::compat::fn_exists        FNAME              # exit 0/1
ab::compat::upper            STRING             # prints uppercased string
ab::compat::lower            STRING             # prints lowercased string
ab::compat::hrtime_ms                           # prints ms since epoch (no subshell)
```

#### 2. `runtime/registry.sh` — Module Metadata Store

Central in-memory database. Uses associative arrays backed by the compat layer.

Internal data structures:
- `_AB_REG_LOADED` — assoc: `module_id → 1` (loaded modules)
- `_AB_REG_EXPORTS` — assoc: `module_id → space-separated export list`
- `_AB_REG_DEPS` — assoc: `module_id → space-separated dep list`
- `_AB_REG_VERSIONS` — assoc: `module_id → version string`
- `_AB_REG_PATHS` — assoc: `module_id → path to module file`
- `_AB_REG_LOADED_COUNT` — integer, incremented by `mark_loaded` (never double-counts)

```bash
ab::registry::mark_loaded  MODULE_ID
ab::registry::is_loaded    MODULE_ID       # exit 0/1
ab::registry::list_modules                 # print all module IDs
ab::registry::set_exports  MODULE_ID EXPORTS
ab::registry::get_exports  MODULE_ID       # print exports
ab::registry::set_deps     MODULE_ID DEPS
ab::registry::get_deps     MODULE_ID
ab::registry::stats                        # fork-free: count, loaded_count
```

#### 3. `runtime/error.sh` — Error Handling

Wraps `set -euo pipefail` behavior with useful diagnostics:

- Installs an `ERR` trap that captures the failing command and line number
- Captures a simulated call stack using `FUNCNAME[@]` and `BASH_LINENO[@]`
- Fires the `ERROR_THROWN` event before exiting
- Stores last error in `_AB_LAST_ERROR` for plugin handlers

```bash
ab::error::throw  MESSAGE [EXIT_CODE]   # log + emit + exit
ab::error::context KEY VALUE            # add context to next error
ab::error::last_message                 # print last error message
ab::error::last_trace                   # print last stack trace
ab::error::suppress COMMAND [args]      # run cmd, suppress error exit
```

#### 4. `runtime/cache.sh` — Two-Tier Cache

**L1 (memory):** In-process associative array. Instantaneous. Lost when the process exits.

**L2 (filesystem):** Files in `~/.cache/astrabash/`. Survives process exits.
Format: `<key_hash>.cache` containing `<value>\n<expiry_epoch>`.

```bash
ab::cache::l1::set KEY VALUE [TTL_SECS]
ab::cache::l1::get KEY                  # print value or empty; exit 0/1
ab::cache::l1::has KEY                  # exit 0/1
ab::cache::l1::delete KEY
ab::cache::l2::set KEY VALUE [TTL_SECS]
ab::cache::l2::get KEY
ab::cache::l2::has KEY
ab::cache::l2::delete KEY
ab::cache::flush                        # clear L1 only
ab::cache::flush_all                    # clear L1 + L2
ab::cache::stats                        # L1 count, L2 entry count
```

#### 5. `runtime/profiler.sh` — Instrumentation

Wraps function calls and source operations with timing hooks. Only active when
`AB_PROFILER_ENABLED=1` — zero overhead when disabled.

```bash
ab::profiler::start  LABEL         # start a named timer
ab::profiler::stop   LABEL         # stop timer and record
ab::profiler::checkpoint NAME      # record a named timestamp
ab::profiler::top_n  [N]           # print top N slowest operations
ab::profiler::summary              # print full timing report to stderr
```

#### 6. `runtime/events.sh` — Event Bus

Pub/sub system for internal and plugin communication.

Internal storage: `_AB_EVENTS` associative array mapping `event_name → handler_list`.

```bash
ab::events::on       EVENT_NAME HANDLER_FN
ab::events::off      EVENT_NAME HANDLER_FN
ab::events::once     EVENT_NAME HANDLER_FN   # auto-unsubscribes after first fire
ab::events::emit     EVENT_NAME [args...]    # synchronous dispatch
ab::events::emit_async EVENT_NAME [args...]  # async dispatch via background job
ab::events::wait_for EVENT_NAME [TIMEOUT]    # block until event fires
ab::events::list_handlers EVENT_NAME        # print registered handlers
```

Built-in events emitted by the runtime:

| Event | Args | When |
|---|---|---|
| `BOOT_START` | — | First line of `kernel.sh` |
| `BOOT_COMPLETE` | — | After all subsystems + plugins loaded |
| `MODULE_LOADED` | `module_id` | After each successful `ab::import` |
| `ERROR_THROWN` | `message exit_code` | On `ab::error::throw` |
| `PLUGIN_ACTIVATED` | `plugin_id` | After each plugin's `on_activate` |
| `PLUGIN_DEACTIVATED` | `plugin_id` | After each plugin's `on_deactivate` |

#### 7. `runtime/signal.sh` — Composable Traps

Normal `trap` overwrites any existing handler. `signal.sh` maintains a handler chain per signal,
so multiple components can each register their own handler without conflict.

```bash
ab::signal::on   SIGNAME HANDLER_FN   # add handler (does not overwrite)
ab::signal::off  SIGNAME HANDLER_FN   # remove handler
ab::signal::list SIGNAME              # list registered handlers
```

#### 8. `runtime/lock.sh` — File-Based Mutex

Uses `mkdir(2)` which is atomic on all POSIX filesystems (POSIX guarantees O_EXCL on `open(2)`
which `mkdir` uses internally). This works correctly across NFS, local filesystems, and Docker
volumes — unlike `flock` which requires Linux kernel support.

Lock directory: `${AB_LOCK_DIR:-/tmp/astrabash.locks.$$}/`

Stale lock detection: stores holder PID in `lock_name.lock/pid`. On acquisition failure, checks
if the PID is still alive (`kill -0 PID`). If not, removes the stale lock and retries.

```bash
ab::lock::acquire NAME [TIMEOUT_SECS]     # acquire or wait (default 10s; 0 = one attempt)
ab::lock::release NAME                    # release
ab::lock::try NAME CMD [ARGS...]          # timeout-0 acquire, run CMD, release
ab::lock::is_locked NAME                  # exit 0 if a lock dir exists, 1 if free
ab::lock::with NAME CMD [ARGS...]         # acquire (default timeout), run, release
ab::lock::with_timeout TIMEOUT NAME CMD [ARGS...]  # like with, explicit timeout
ab::lock::owner NAME                      # print holder PID (empty if free)
ab::lock::list                            # list all active locks
ab::lock::cleanup                         # release every lock this process owns
```

#### 9. `runtime/context.sh` — Call-Stack Scoped Storage

Provides scoped key-value storage that follows the function call stack. Values set deeper in the
stack shadow outer values. Used for passing context without global pollution.

```bash
ab::context::set  KEY VALUE    # set in current scope
ab::context::get  KEY          # print value from current or nearest outer scope
ab::context::push KEY VALUE    # push new scope
ab::context::pop  KEY          # pop innermost scope for KEY
ab::context::has  KEY          # exit 0/1
ab::context::clear             # clear all context (use in cleanup traps)
```

#### 10. `runtime/capability.sh` — Feature Detection

Probes for optional external tools and stores results in `_AB_CAP_*` variables. Modules use these
to select their implementation (e.g., `json` module uses `jq` if available, falls back to
`python3`, falls back to pure-bash).

```bash
ab::capability::has     NAME    # exit 0 if available
ab::capability::require NAME    # exit 0 or fatal error
ab::capability::backend NAME    # print selected backend name
ab::capability::detect_all      # re-probe all capabilities
ab::capability::list            # print all detected capabilities
```

Capabilities detected at boot:

| Name | Backends (tried in order) |
|---|---|
| `json` | `jq` → `python3 -mjson.tool` → pure-bash |
| `http` | `curl` → `wget` |
| `hash_sha256` | `sha256sum` → `shasum -a 256` → `openssl dgst -sha256` |
| `hash_md5` | `md5sum` → `md5 -r` → `openssl dgst -md5` |
| `notify` | `notify-send` → `osascript` → `kdialog` |
| `clipboard` | `pbcopy/pbpaste` → `wl-copy/wl-paste` → `xclip` → `xsel` |
| `base64` | `base64` → `openssl base64` |

#### 11. `runtime/manifest.sh` — Manifest Parser

Parses module and plugin manifest files (bash-syntax key-value files) into registry entries.

```bash
ab::manifest::load     MODULE_PATH    # read + register one manifest
ab::manifest::scan_all               # scan all modules/*/manifest.sh
ab::manifest::load_cache CACHE_FILE  # load from manifests.cache (ultra boot)
ab::manifest::get_lazy MODULE_ID     # print 0/1
ab::manifest::validate MODULE_ID     # check required fields, exit non-zero on error
```

**manifests.cache format** (pipe-separated, 8 fields):
```
module_id|version|description|lazy|deps|exports|compat|file_path
```

#### 12. `runtime/resolver.sh` — Dependency Graph

Implements Kahn's algorithm for topological sort. Given a module ID, returns all its transitive
dependencies in load order (dependencies before dependents).

```bash
ab::resolver::resolve  MODULE_ID        # print sorted dep list including self
ab::resolver::dep_order "A B C"         # sort arbitrary module list
ab::resolver::check_circular MODULE_ID  # exit non-zero if cycle detected
ab::resolver::dep_tree MODULE_ID        # print dependency tree (visual)
```

Circular dependency example:
```
Module A depends on B
Module B depends on C
Module C depends on A
→ ab::resolver::check_circular A → exits 1, prints cycle: A → B → C → A
```

#### 13. `runtime/autoload.sh` — Lazy Loading Engine

The mechanism that makes `ab::import` lazy. Two-phase process:

**Phase 1 (at import time):** For each module export, install a stub function:

```bash
# Simplified stub template
ab::task::run_async() {
  # This stub is replaced on first call
  unset -f ab::task::run_async       # remove stub
  source "${AB_ROOT_DIR}/modules/task/task.sh"   # source real implementation
  ab::task::run_async "$@"           # call real function
}
```

**Phase 2 (at first call):** The stub executes, sources the real file, and calls the real function.
All subsequent calls go directly to the real function with zero stub overhead.

```bash
ab::autoload::install_stubs  MODULE_ID    # install stubs for all exports
ab::autoload::load_map       MAP_FILE     # parse autoload.map
ab::autoload::lookup_module  FUNC_NAME    # print module path for a function
```

#### 14. `runtime/plugin.sh` — Plugin Lifecycle

Manages plugin discovery, version checking, activation, and deactivation.

```bash
ab::plugin::register    PLUGIN_ID       # register without activating
ab::plugin::activate    PLUGIN_ID       # call on_activate
ab::plugin::deactivate  PLUGIN_ID       # call on_deactivate
ab::plugin::is_active   PLUGIN_ID       # exit 0/1
ab::plugin::list                        # print all registered plugins
ab::plugin::list_active                 # print active plugins
```

---

## Layer 3 — Module Library

29+ modules organized by functional area. Each module has exactly two files:

```
modules/<name>/
├── <name>.sh       ← implementation (functions + load guard)
└── manifest.sh     ← metadata (id, version, deps, exports, compat)
```

### Module File Template

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: <name> — <short description>
# Author: <name>  Version: <semver>
# =============================================================================

# ── Load guard (MUST be lines 1-2 of executable code) ────────────────────────
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1

# ── Internal state (_AB_<NAME>_ prefix) ──────────────────────────────────────
_AB_<NAME>_VERSION="1.0.0"

# ── Private helpers (_ab_<name>_ prefix) ─────────────────────────────────────
_ab_<name>_internal_helper() { ... }

# ── Public API (ab::<name>::) ────────────────────────────────────────────────
ab::<name>::function_one() {
  local arg1="${1:?ab::<name>::function_one: arg1 required}"
  ...
}
```

---

## Layer 4 — Plugin System

Plugins extend the runtime with cross-cutting behavior. Unlike modules, they activate
automatically at boot and can modify runtime behavior globally.

```
plugins/<name>/
├── plugin.sh          ← implementation + lifecycle hooks
└── plugin.manifest    ← metadata (id, version, deps, hooks)
```

### Plugin Lifecycle at Boot

```
Boot sequence reaches Step 7:
  for each plugins/<name>/ in alphabetical order:
    1. source plugin.manifest
    2. check AB_PLUGIN_MIN_RUNTIME ≤ AB_VERSION
    3. ab::import each dep in AB_PLUGIN_DEPS[@]
    4. source plugin.sh
    5. call ab::plugin::<name>::on_activate
    6. emit PLUGIN_ACTIVATED <name>

At process exit (SIGTERM / EXIT):
  for each active plugin in reverse activation order:
    1. call ab::plugin::<name>::on_deactivate
    2. emit PLUGIN_DEACTIVATED <name>
```

---

## Data Flow: `ab::import`

Complete call trace for `ab::import task`:

```
ab::import "task"
    │
    ├── registry.is_loaded("task") → false
    │
    ├── resolver.resolve("task")
    │   ├── read modules/task/manifest.sh → deps: ["log", "str"]
    │   ├── read modules/log/manifest.sh  → deps: []
    │   ├── read modules/str/manifest.sh  → deps: []
    │   └── topological sort → ["log", "str", "task"]
    │
    ├── For "log":
    │   ├── registry.is_loaded("log") → false
    │   ├── autoload.install_stubs("log")
    │   │   └── reads autoload.map: ab::log::info=modules/log/log.sh, ...
    │   │   └── installs stub for each ab::log::* export
    │   ├── registry.mark_loaded("log") → _AB_REG_LOADED_COUNT++
    │   └── events.emit("MODULE_LOADED", "log")
    │
    ├── For "str": (same as log)
    │
    ├── For "task":
    │   ├── registry.is_loaded("task") → false
    │   ├── autoload.install_stubs("task")
    │   │   └── installs stubs for ab::task::run_async, ab::task::wait, ...
    │   ├── registry.mark_loaded("task")
    │   └── events.emit("MODULE_LOADED", "task")
    │
    └── return 0

                ↓ later ↓

ab::task::run_async sleep 5
    │
    ├── calls stub: ab::task::run_async
    │   ├── unset -f ab::task::run_async     ← remove stub
    │   ├── source modules/task/task.sh       ← source real impl
    │   │   ├── load guard: _AB_MOD_TASK_LOADED not set → continue
    │   │   ├── defines ab::task::run_async, ab::task::wait, ...
    │   │   └── readonly _AB_MOD_TASK_LOADED=1
    │   └── ab::task::run_async sleep 5       ← call real function
    │
    └── real ab::task::run_async runs:
        ├── generates task ID (e.g., "task_3")
        ├── stores _AB_TASK_LAST_ID="task_3"
        ├── starts background job: { sleep 5; write_status; } &
        ├── disown PID
        └── return 0
```

---

## Data Flow: Async Task

```
ab::task::run_async my_function arg1
    │
    ├── generate ID: _AB_TASK_LAST_ID="task_N"
    │
    ├── create task state dir: /tmp/astrabash.tasks.$$/
    │   └── write task_N.label, task_N.status=running
    │
    ├── start background job:
    │   { my_function arg1 > task_N.out 2>task_N.err
    │     echo $? > task_N.rc
    │     echo done > task_N.status; } &
    │   local pid=$!
    │   disown "${pid}"    ← critical: removes from job table
    │   echo "${pid}" > task_N.pid
    │
    └── return 0 immediately (non-blocking)

TID="${_AB_TASK_LAST_ID}"    ← capture BEFORE next run_async call

ab::task::wait "${TID}"
    ├── poll task_N.status every 100ms
    ├── when status ≠ "running": return exit code from task_N.rc
    └── on timeout: kill PID, set status=cancelled

ab::task::output "${TID}"
    └── cat task_N.out
```

---

## Generated Artifacts

Do not edit these files manually. They are always regenerated by `bash bin/ab generate`:

| File | Format | Content | Purpose |
|---|---|---|---|
| `generated/autoload.map` | `func=path` | `ab::task::run_async=modules/task/task.sh` | Fast O(1) function→file lookup |
| `generated/manifests.cache` | 8-field pipe-separated | `id\|ver\|desc\|lazy\|deps\|exports\|compat\|path` | Zero-subshell ultra-boot |

---

## Key Design Decisions

| Decision | Rationale | Alternative Considered |
|---|---|---|
| `mkdir(2)` for mutex | Atomic on all POSIX filesystems; works on macOS, Linux, NFS, Docker | `flock` (Linux-only), `lockfile` (requires procmail), `dotlockfile` |
| Output params (`_AB_TASK_LAST_ID`) | `$()` subshell kills background jobs and costs 50ms on cloud | Returning strings normally |
| `:-` in load guard | `set -u` errors on `${_AB_MOD_X_LOADED}` if unset; `:-` gives safe empty default | Separate `declare` at top |
| Manifests as bash files | Zero external parsers; `source manifest.sh` is the parser | YAML (needs yq), TOML (no standard parser), JSON (needs jq) |
| Kahn's algorithm for deps | Guarantees correct load order; detects cycles | Simple recursive DFS (misses some cycles; harder to track order) |
| 2-space indentation | Shell nests deeply; 4-space moves code off-screen | 4-space, tabs |
| No external test framework | Zero runtime deps; the built-in runner works on any Bash 4.4+ | bats, shunit2, bash_unit |
| `disown` after background jobs | Prevents shell job table wait; allows true detachment | Not using `disown` (breaks async) |

---

## Extending the Architecture

### Adding a New Runtime Subsystem

Only do this if you are extending the core runtime (not adding a module or plugin):

1. Create `runtime/<name>.sh` following the kernel subsystem pattern (load guard, `_AB_<NAME>_`
   prefix for state, `ab::<name>::` prefix for public API)
2. Add the source call to `runtime/kernel.sh` in the correct boot order (after all its deps)
3. Rebuild generated artifacts: `bash bin/ab generate`
4. Add tests: `tests/runtime/test_<name>.sh`
5. Document: `docs/runtime/<name>.md`
6. Update `docs/architecture/overview.md` and this wiki page

### Adding a New Module

Much simpler — see [Creating Modules](Creating-Modules).

### Adding a New Plugin

See [Creating Plugins](Creating-Plugins).

---

*For the detailed boot sequence trace, see [Boot Sequence](Boot-Sequence).*  
*For official architecture docs, see [docs/architecture/overview.md](../docs/architecture/overview.md).*
