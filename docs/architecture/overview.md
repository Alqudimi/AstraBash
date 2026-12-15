# Architecture Overview

> Complete technical architecture reference for AstraBash 2.3.0.  
> For a conceptual introduction, see [Introduction](../introduction/overview.md).  
> For the boot sequence trace, see [Boot Sequence](../runtime/boot-sequence.md).

---

## Table of Contents

- [Four-Layer Architecture](#four-layer-architecture)
- [Layer 1 — Entry Point](#layer-1--entry-point)
- [Layer 2 — Runtime Kernel (14 Subsystems)](#layer-2--runtime-kernel)
- [Layer 3 — Module Library](#layer-3--module-library)
- [Layer 4 — Plugin System](#layer-4--plugin-system)
- [Data Flow: ab::import](#data-flow-abimport)
- [Data Flow: Async Task Execution](#data-flow-async-task-execution)
- [Generated Artifacts](#generated-artifacts)
- [Directory Structure Reference](#directory-structure-reference)
- [Key Design Decisions](#key-design-decisions)
- [Extending the Architecture](#extending-the-architecture)

---

## Four-Layer Architecture

AstraBash is organized into four strictly hierarchical layers. Each layer only depends on layers
below it. Modules never import plugins. Plugins never modify kernel internals. The kernel never
imports user modules.

```
┌─────────────────────────────────────────────────────────────────────────────┐
│  LAYER 4: Plugin System                                                      │
│                                                                              │
│  plugins/<name>/plugin.sh + plugin.manifest                                  │
│                                                                              │
│  • Auto-activated at boot (AB_PLUGINS_ENABLED=1)                             │
│  • Full event bus access (on/emit/off/once/wait_for)                         │
│  • Lifecycle hooks: on_activate / on_deactivate                              │
│  • Can call any module API after on_activate imports deps                    │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 3: Module Library                                                     │
│                                                                              │
│  modules/<name>/<name>.sh + manifest.sh                   (29+ modules)     │
│                                                                              │
│  • Loaded on demand via ab::import                                           │
│  • Lazy stubs installed at import time, real code at first call              │
│  • Idempotent: load guard prevents double-sourcing                           │
│  • Self-describing: manifest declares version, deps, exports                 │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 2: Runtime Kernel                                                     │
│                                                                              │
│  runtime/kernel.sh orchestrates 14 subsystems:                              │
│                                                                              │
│  compat → registry → error → cache → profiler → events → signal             │
│  → lock → context → capability → manifest → resolver → autoload → plugin    │
│                                                                              │
│  • Always loaded, every boot mode                                            │
│  • Provides ab::import, ab::lock::*, ab::events::*, ab::registry::*, etc.   │
├─────────────────────────────────────────────────────────────────────────────┤
│  LAYER 1: Entry Point                                                        │
│                                                                              │
│  astrabash.sh                                                                │
│                                                                              │
│  • Double-source guard                                                       │
│  • Sets AB_VERSION, AB_ROOT_DIR, AB_SHELL, AB_BOOT_MODE                     │
│  • Sources runtime/kernel.sh                                                 │
│  • Defines NO user-facing functions                                          │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Layer 1 — Entry Point

**File:** `astrabash.sh`

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Entry Point
# Source this file from user scripts: source astrabash.sh
# =============================================================================

# Double-source guard — safe to source from multiple files in one process
[[ -n "${_AB_LOADED:-}" ]] && return 0
readonly _AB_LOADED=1

# Version — never set by user
export AB_VERSION="2.3.0"

# Root directory — auto-detect from script location, or use pre-set
if [[ -z "${AB_ROOT_DIR:-}" ]]; then
  if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  else
    AB_ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
  fi
  export AB_ROOT_DIR
fi

# Boot mode (user-configurable): ultra|minimal|fast|scan|preload
export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"

# Plugin system on by default; disable with AB_PLUGINS_ENABLED=0
export AB_PLUGINS_ENABLED="${AB_PLUGINS_ENABLED:-1}"

# Shell detection
if [[ -n "${ZSH_VERSION:-}" ]]; then
  export AB_SHELL="zsh"
  export AB_SHELL_VERSION="${ZSH_VERSION}"
else
  export AB_SHELL="bash"
  export AB_SHELL_VERSION="${BASH_VERSION}"
fi

# Hand off to kernel
source "${AB_ROOT_DIR}/runtime/kernel.sh"
```

**Key properties:**
- `AB_ROOT_DIR` auto-detects from the sourced file's path — works from any install location
- `AB_BOOT_MODE` can be pre-set before sourcing to change boot behavior
- No user-facing functions defined here — all functionality comes from modules and subsystems

---

## Layer 2 — Runtime Kernel

**Files:** `runtime/kernel.sh` (orchestrator) + `runtime/*.sh` (14 subsystems)

### 2.1 — `runtime/compat.sh` — Cross-Shell Abstraction Layer

**Purpose:** Abstract every Bash/Zsh difference into a single portable API.

**Critical differences handled:**

| Feature | Bash 4.4+ | Zsh 5.0+ | Compat Solution |
|---|---|---|---|
| Associative array declare | `declare -A name` | `typeset -A name` | `ab::compat::declare_assoc` |
| String uppercase | `${str^^}` | `${(U)str}` | `ab::compat::upper` |
| Function introspection | `declare -F fname` | `whence -f fname` | `ab::compat::fn_exists` |
| Array count with `set -u` | Errors on empty | Different behavior | `ab::compat::assoc_count` |
| Script path | `${BASH_SOURCE[0]}` | `$0` (when sourced) | handled in astrabash.sh |

**Public API:**

```bash
ab::compat::declare_assoc NAME               # declare -A or typeset -A
ab::compat::assoc_set     NAME KEY VALUE     # NAME[KEY]=VALUE
ab::compat::assoc_get     NAME KEY           # print ${NAME[KEY]}
ab::compat::assoc_keys    NAME               # print keys, one per line
ab::compat::assoc_has     NAME KEY           # exit 0 if key exists
ab::compat::assoc_unset   NAME KEY           # unset NAME[KEY]
ab::compat::assoc_count   NAME [OUTPUT_VAR]  # print or store count (zero subshells)
ab::compat::fn_exists     FNAME              # exit 0 if function defined
ab::compat::upper         STRING             # print uppercased (no tr/subshell)
ab::compat::lower         STRING             # print lowercased (no tr/subshell)
ab::compat::hrtime_ms                        # print ms since epoch (zero subshells)
```

**`assoc_count` internals:** Uses `set +u; count=${#NAME[@]}; set -u` guard to prevent nounset
from erroring on empty arrays in Bash 4.x. Stores result in `OUTPUT_VAR` when provided —
eliminating the need for a `$()` subshell.

### 2.2 — `runtime/registry.sh` — Module Metadata Store

**Purpose:** Central in-memory database tracking all module metadata and load state.

**Internal storage** (associative arrays via compat layer):

```
_AB_REG_LOADED[module_id]    = "1"              (loaded modules)
_AB_REG_EXPORTS[module_id]   = "fn1 fn2 fn3"   (space-separated exports)
_AB_REG_DEPS[module_id]      = "log str"        (space-separated deps)
_AB_REG_VERSIONS[module_id]  = "1.2.0"
_AB_REG_PATHS[module_id]     = "modules/str/str.sh"
_AB_REG_LOADED_COUNT         = 7               (integer, fork-free)
```

**Public API:**

```bash
ab::registry::mark_loaded   MODULE_ID            # set LOADED[id]=1; increment counter
ab::registry::is_loaded     MODULE_ID            # exit 0 if loaded
ab::registry::list_modules                       # print all module IDs
ab::registry::set_exports   MODULE_ID EXPORTS
ab::registry::get_exports   MODULE_ID
ab::registry::set_deps      MODULE_ID DEPS
ab::registry::get_deps      MODULE_ID
ab::registry::set_version   MODULE_ID VERSION
ab::registry::get_version   MODULE_ID
ab::registry::set_path      MODULE_ID PATH
ab::registry::get_path      MODULE_ID
ab::registry::stats                              # fork-free: module_count loaded_count
```

### 2.3 — `runtime/error.sh` — Structured Error Handling

**Purpose:** Replace the shell's silent error behavior with structured, actionable diagnostics.

**Behavior:**
1. Installs an `ERR` trap on every sourced file
2. On error: captures `LINENO`, `BASH_COMMAND`, and the function call stack
3. Logs the error with line number and context
4. Fires `ERROR_THROWN` event (plugins can react)
5. Stores last error in `_AB_LAST_ERROR` for inspection

**Public API:**

```bash
ab::error::throw  MESSAGE [EXIT_CODE]    # log + emit EVENT + exit (default code: 1)
ab::error::context KEY VALUE             # add context key-value to next error report
ab::error::last_message                  # print last error message
ab::error::last_trace                    # print last call stack trace
ab::error::last_code                     # print last exit code
ab::error::suppress COMMAND [ARGS...]    # run command, ignore non-zero exit
ab::error::assert   CONDITION MESSAGE    # exit if condition is false
```

### 2.4 — `runtime/cache.sh` — Two-Tier Cache

**Purpose:** Persistent caching for expensive operations — L1 in-memory, L2 on-disk.

**L1 (memory cache):**
- Stored in associative array `_AB_CACHE_L1` in the current process
- Instantaneous access
- Lost when process exits
- Optional TTL via `_AB_CACHE_L1_TTL[KEY]=expiry_epoch`

**L2 (filesystem cache):**
- Stored in `${XDG_CACHE_HOME:-~/.cache}/astrabash/` as individual files
- File naming: `sha256(key).cache` — collision-free
- File content: `value\nexpiry_epoch` (two lines)
- Survives process exits, reboots

**Public API:**

```bash
ab::cache::l1::set    KEY VALUE [TTL_SECS]
ab::cache::l1::get    KEY                   # print value; exit 1 if miss/expired
ab::cache::l1::has    KEY                   # exit 0 if present and not expired
ab::cache::l1::delete KEY
ab::cache::l2::set    KEY VALUE [TTL_SECS]
ab::cache::l2::get    KEY
ab::cache::l2::has    KEY
ab::cache::l2::delete KEY
ab::cache::flush                            # clear L1
ab::cache::flush_all                        # clear L1 + L2 (all files in cache dir)
ab::cache::stats                            # print l1_count l2_count
```

### 2.5 — `runtime/profiler.sh` — Instrumentation

**Purpose:** Measure performance without modifying user code.

**Activation:** Only active when `AB_PROFILER_ENABLED=1`. Zero overhead otherwise — all profiler
functions are stubs that return immediately.

**Public API:**

```bash
ab::profiler::start      LABEL            # begin timing a labeled section
ab::profiler::stop       LABEL            # end timing, record in _AB_PROF_TIMINGS
ab::profiler::checkpoint NAME             # record a named point in time
ab::profiler::top_n      [N]             # print top N slowest operations
ab::profiler::summary                    # print full timing report to stderr
ab::profiler::export     FILE            # write timing data as TSV to FILE
ab::profiler::reset                      # clear all recorded timings
```

### 2.6 — `runtime/events.sh` — Pub/Sub Event Bus

**Purpose:** Decouple components through a lightweight publish-subscribe system.

**Internal storage:** `_AB_EVENTS[event_name]` = space-separated handler function list.

**Built-in events:**

| Event | Args | Fired by |
|---|---|---|
| `BOOT_START` | — | `kernel.sh` start |
| `BOOT_COMPLETE` | — | `kernel.sh` end |
| `MODULE_LOADED` | `module_id` | `ab::import` after loading |
| `ERROR_THROWN` | `message exit_code` | `ab::error::throw` |
| `PLUGIN_ACTIVATED` | `plugin_id` | `plugin.sh` after `on_activate` |
| `PLUGIN_DEACTIVATED` | `plugin_id` | `plugin.sh` after `on_deactivate` |

**Public API:**

```bash
ab::events::on         EVENT HANDLER          # subscribe (persistent)
ab::events::off        EVENT HANDLER          # unsubscribe
ab::events::once       EVENT HANDLER          # subscribe, auto-remove after first fire
ab::events::emit       EVENT [args...]        # synchronous dispatch to all handlers
ab::events::emit_async EVENT [args...]        # async dispatch (background job)
ab::events::wait_for   EVENT [TIMEOUT_SECS]   # block until event fires
ab::events::list       EVENT                  # print registered handlers
ab::events::clear      EVENT                  # remove all handlers for event
```

### 2.7 — `runtime/signal.sh` — Composable Signal Traps

**Purpose:** Allow multiple components to each register signal handlers without overwriting.

**Normal `trap` problem:**
```bash
trap 'cleanup_a' EXIT    # registers cleanup_a
trap 'cleanup_b' EXIT    # OVERWRITES cleanup_a — cleanup_a never runs
```

**AstraBash solution:**
```bash
ab::signal::on EXIT cleanup_a    # adds to handler list
ab::signal::on EXIT cleanup_b    # adds to handler list — cleanup_a still runs
# On EXIT: cleanup_a runs, then cleanup_b runs
```

**Public API:**

```bash
ab::signal::on   SIGNAME HANDLER    # add handler (does not overwrite existing)
ab::signal::off  SIGNAME HANDLER    # remove specific handler
ab::signal::list SIGNAME            # print registered handlers
ab::signal::clear SIGNAME           # remove all handlers for signal
```

### 2.8 — `runtime/lock.sh` — File-Based Mutex

**Purpose:** Safe mutual exclusion using atomic `mkdir(2)` — POSIX-portable, no `flock`.

**Why `mkdir(2)` for locking:**
- `mkdir` is guaranteed atomic by POSIX on all compliant filesystems
- Works on macOS, Linux, BSDs, NFS (with caveats), Docker volumes
- No dependency on `flock` (Linux-only), `lockfile` (requires procmail), or `dotlockfile`
- The lock directory serves as the lock token — removing it releases the lock

**Lock directory layout:**
```
${AB_LOCK_DIR}/resource_name.lock/
├── pid          ← holder's PID
├── timestamp    ← acquisition time (for debugging)
└── timeout      ← expiry time (for stale lock detection)
```

**Stale lock detection:**
1. `mkdir` fails (lock exists)
2. Read `pid` file from lock dir
3. `kill -0 "${pid}"` — if fails: process is dead
4. Remove stale lock dir + retry acquisition

**Public API:**

```bash
ab::lock::acquire    NAME [TIMEOUT_SECS]     # acquire; wait up to TIMEOUT (default 10s; 0 = one attempt)
ab::lock::release    NAME                    # release lock
ab::lock::try        NAME CMD [ARGS...]      # timeout-0 acquire, run CMD, release
ab::lock::is_locked  NAME                    # exit 0 if a lock dir exists, 1 if free
ab::lock::with       NAME CMD [ARGS...]      # acquire (default timeout), run CMD, release
ab::lock::with_timeout TIMEOUT NAME CMD [ARGS...]  # like with, explicit timeout
ab::lock::owner      NAME                    # print holder PID (empty if free)
ab::lock::list                               # print all active lock names
ab::lock::cleanup                            # release every lock this process owns
```

### 2.9 — `runtime/context.sh` — Call-Stack Scoped Storage

**Purpose:** Pass data down the call stack without polluting the global environment.

```bash
ab::context::push "request_id" "req-12345"
  # Inside nested function:
  ab::context::get "request_id"    # → "req-12345"
ab::context::pop "request_id"
```

**Public API:**

```bash
ab::context::set   KEY VALUE    # set in current scope (overrides outer)
ab::context::get   KEY          # get from current or nearest outer scope
ab::context::has   KEY          # exit 0/1
ab::context::push  KEY VALUE    # enter new scope
ab::context::pop   KEY          # exit innermost scope
ab::context::clear              # clear all contexts (use in EXIT trap)
ab::context::dump               # print all context key-value pairs
```

### 2.10 — `runtime/capability.sh` — Feature Detection

**Purpose:** Probe for optional external tools and cache results, allowing modules to select
their implementation strategy.

**Detection happens once at boot.** Results are stored in `_AB_CAP_*` variables and never
re-detected (unless `ab::capability::detect_all` is called explicitly).

**Public API:**

```bash
ab::capability::has      NAME        # exit 0 if capability available
ab::capability::require  NAME        # exit 0 or fatal error
ab::capability::backend  NAME        # print backend name (e.g., "jq", "python3")
ab::capability::detect   NAME        # re-probe single capability
ab::capability::detect_all           # re-probe all capabilities
ab::capability::list                 # print all capabilities with backends
```

**Module usage example:**

```bash
# In modules/json/json.sh
ab::json::get() {
  local json="$1" key="$2"
  case "$(ab::capability::backend json)" in
    jq)      printf '%s' "${json}" | jq -r ".${key}" ;;
    python3) printf '%s' "${json}" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['${key}'])" ;;
    *)       _ab_json_pure_bash_get "${json}" "${key}" ;;
  esac
}
```

### 2.11 — `runtime/manifest.sh` — Manifest Parser

**Purpose:** Parse module and plugin manifest files into registry entries.

**Manifest file format** (a bash-syntax file that sets variables):

```bash
#!/usr/bin/env bash
AB_MODULE_ID="str"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="String manipulation utilities"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_EXPORTS=(
  "ab::str::trim"
  "ab::str::upper"
  "ab::str::lower"
)
```

**`manifests.cache` format** (8-field pipe-separated, one module per line):
```
str|1.0.0|String manipulation|1||ab::str::trim ab::str::upper|bash4 bash5 zsh|modules/str/str.sh
```
Fields: `id | version | description | lazy | deps | exports | compat | file_path`

**Public API:**

```bash
ab::manifest::load       MODULE_PATH        # parse + register one manifest
ab::manifest::scan_all                      # scan all modules/*/manifest.sh
ab::manifest::load_cache CACHE_FILE         # parse manifests.cache (ultra boot)
ab::manifest::get_lazy   MODULE_ID          # print "0" or "1"
ab::manifest::validate   MODULE_ID          # check required fields; exit non-zero if invalid
ab::manifest::dump       MODULE_ID          # print all manifest fields
```

### 2.12 — `runtime/resolver.sh` — Dependency Graph

**Purpose:** Resolve the full transitive dependency set for a module, in correct load order.

**Algorithm:** Kahn's algorithm for topological sort.

```
resolve("task"):
  1. Build adjacency: task → [log, str]
  2. Compute in-degrees: task=2, log=0, str=0
  3. Start queue with in-degree-0 nodes: [log, str]
  4. Process log: in-degree[task]-- → task=1
  5. Process str: in-degree[task]-- → task=0 → add to queue
  6. Process task
  Result: [log, str, task]
```

Circular dependency detection: if any node remains with in-degree > 0 after processing,
a cycle exists. Error message names the cycle.

**Public API:**

```bash
ab::resolver::resolve      MODULE_ID         # print sorted dep list including self
ab::resolver::dep_order    "MOD1 MOD2..."    # sort an arbitrary space-separated list
ab::resolver::check_circular MODULE_ID       # exit non-zero if cycle detected
ab::resolver::dep_tree     MODULE_ID         # print visual dependency tree
ab::resolver::transitive   MODULE_ID         # print ALL transitive deps (no self)
```

### 2.13 — `runtime/autoload.sh` — Lazy Loading Engine

**Purpose:** Install lightweight function stubs that source the real implementation on first call.

**Stub template:**

```bash
# Generated stub for ab::task::run_async
ab::task::run_async() {
  # Triggered on first call only
  unset -f ab::task::run_async                              # remove this stub
  source "${AB_ROOT_DIR}/modules/task/task.sh"              # source real impl
  ab::task::run_async "$@"                                  # call real function
}
```

**After first call:** The stub is removed. The real function takes its place. All subsequent
calls go directly to the real function — zero stub overhead.

**autoload.map format:**
```
ab::str::trim=modules/str/str.sh
ab::str::upper=modules/str/str.sh
ab::log::info=modules/log/log.sh
ab::task::run_async=modules/task/task.sh
```

**Public API:**

```bash
ab::autoload::install_stubs MODULE_ID    # install stubs for all module exports
ab::autoload::load_map      MAP_FILE     # parse and load autoload.map
ab::autoload::lookup_module FUNC_NAME    # print module path for a function
ab::autoload::is_stub       FUNC_NAME    # exit 0 if function is still a stub
```

### 2.14 — `runtime/plugin.sh` — Plugin Lifecycle Manager

**Purpose:** Discover, validate, activate, and deactivate plugins.

**Public API:**

```bash
ab::plugin::register    PLUGIN_ID          # register without activating
ab::plugin::activate    PLUGIN_ID          # call on_activate
ab::plugin::deactivate  PLUGIN_ID          # call on_deactivate
ab::plugin::is_active   PLUGIN_ID          # exit 0/1
ab::plugin::list                           # print all registered plugin IDs
ab::plugin::list_active                    # print only active plugin IDs
ab::plugin::info        PLUGIN_ID          # print plugin metadata
```

---

## Layer 3 — Module Library

29+ modules, each in `modules/<name>/` with two files:

```
modules/<name>/
├── <name>.sh       ← implementation (load guard, private state, public API)
└── manifest.sh     ← metadata (id, version, lazy flag, deps, exports, compat)
```

### Module Categories

| Category | Modules |
|---|---|
| **Text** | `str`, `fmt`, `template`, `format` |
| **Data** | `arr`, `math`, `json`, `store`, `ini`, `dotenv`, `schema` |
| **I/O** | `log`, `file`, `path`, `env`, `config` |
| **System** | `os`, `proc`, `net`, `time`, `semver` |
| **Async** | `task`, `retry`, `queue`, `mutex`, `pipeline` |
| **DevOps** | `docker`, `git`, `http` |
| **UI** | `color`, `ansi`, `spinner`, `progress`, `prompt`, `table`, `ui` |
| **Utility** | `crypto`, `notify`, `clipboard`, `uuid`, `bench` |
| **Runtime** | `cli`, `assert`, `validate` |

---

## Layer 4 — Plugin System

```
plugins/<name>/
├── plugin.sh          ← implementation + lifecycle hooks
└── plugin.manifest    ← metadata (id, version, deps, hooks, exports)
```

### Plugin Activation Sequence

```
runtime/kernel.sh → ab::plugin::activate_all
    │
    └── for each plugins/<name>/ (alphabetical):
        ├── source plugin.manifest
        ├── validate fields
        ├── semver check: AB_VERSION >= AB_PLUGIN_MIN_RUNTIME
        ├── ab::import each dep in AB_PLUGIN_DEPS[@]
        ├── source plugin.sh
        ├── call ab::plugin::<name>::on_activate
        └── ab::events::emit "PLUGIN_ACTIVATED" "<name>"
```

### Plugin Deactivation (at EXIT)

```
ab::signal::on EXIT ab::plugin::_deactivate_all
    │
    └── for each active plugin (reverse activation order):
        ├── call ab::plugin::<name>::on_deactivate
        └── ab::events::emit "PLUGIN_DEACTIVATED" "<name>"
```

---

## Data Flow: `ab::import`

```
User: ab::import task
         │
         ├── registry: is_loaded("task") = false → continue
         │
         ├── resolver: resolve("task")
         │   ├── task manifest: deps = ["log", "str"]
         │   ├── log manifest: deps = []
         │   ├── str manifest: deps = []
         │   └── Kahn's sort → ["log", "str", "task"]
         │
         ├── for "log" (not loaded):
         │   ├── autoload: install_stubs("log")
         │   │   └── read autoload.map entries for "log"
         │   │   └── define stub for ab::log::info, ab::log::error, ...
         │   ├── registry: mark_loaded("log")
         │   └── events: emit("MODULE_LOADED", "log")
         │
         ├── for "str" (not loaded):
         │   └── [same as log]
         │
         ├── for "task" (not loaded):
         │   ├── autoload: install_stubs("task")
         │   ├── registry: mark_loaded("task")
         │   └── events: emit("MODULE_LOADED", "task")
         │
         └── return 0

User: ab::task::run_async sleep 5
         │
         ├── stub is called
         │   ├── unset -f ab::task::run_async    (remove stub)
         │   ├── source modules/task/task.sh      (source real impl)
         │   │   ├── load guard: _AB_MOD_TASK_LOADED not set → continue
         │   │   ├── define ab::task::run_async, ab::task::wait, ...
         │   │   └── readonly _AB_MOD_TASK_LOADED=1
         │   └── call real ab::task::run_async sleep 5
         │
         └── all future ab::task::* calls go directly to real functions
```

---

## Data Flow: Async Task Execution

```
ab::task::run_async my_function arg1 arg2
    │
    ├── _AB_TASK_COUNTER++ → N
    ├── _AB_TASK_LAST_ID="task_N"          ← output param (no $() subshell)
    │
    ├── state dir: /tmp/astrabash.tasks.$$/
    ├── write: task_N.label="my_function arg1 arg2"
    ├── write: task_N.status="running"
    │
    ├── background job:
    │   {
    │     my_function arg1 arg2 \
    │       1>"${state_dir}/task_N.out" \
    │       2>"${state_dir}/task_N.err"
    │     echo "$?" > "${state_dir}/task_N.rc"
    │     echo "done" > "${state_dir}/task_N.status"
    │     [[ -f "${state_dir}/task_N.on_done" ]] && \
    │       "$(cat "${state_dir}/task_N.on_done")"
    │   } &
    │   local pid=$!
    │   echo "${pid}" > "${state_dir}/task_N.pid"
    │   disown "${pid}" 2>/dev/null || true     ← critical: detach from job table
    │
    └── return 0   (immediately, non-blocking)

TID="${_AB_TASK_LAST_ID}"  ← MUST capture before next run_async call

ab::task::wait "${TID}"
    ├── while true; do
    │   read status from task_N.status
    │   if status != "running": break
    │   sleep 0.1
    ├── done
    └── return $(cat task_N.rc)
```

---

## Generated Artifacts

| File | Generated by | Format | Size (typical) | Purpose |
|---|---|---|---|---|
| `generated/autoload.map` | `ab build` / `ab generate` | `func=path` | ~250 lines | Fast O(1) function lookup |
| `generated/manifests.cache` | `ab build` / `ab generate` | 8-field pipe-separated | ~35 lines | Zero-subshell ultra-boot |

**Never edit manually.** Always regenerate with `bash bin/ab generate`.

---

## Directory Structure Reference

```
AstraBash/
├── astrabash.sh              ← entry point (source this)
├── install.sh                ← installer script
├── Makefile                  ← build/test/lint targets
├── mkdocs.yml                ← documentation site config
│
├── runtime/                  ← Layer 2: kernel subsystems
│   ├── kernel.sh             ← boot orchestrator
│   ├── compat.sh
│   ├── registry.sh
│   ├── error.sh
│   ├── cache.sh
│   ├── profiler.sh
│   ├── events.sh
│   ├── signal.sh
│   ├── lock.sh
│   ├── context.sh
│   ├── capability.sh
│   ├── manifest.sh
│   ├── resolver.sh
│   ├── autoload.sh
│   └── plugin.sh
│
├── modules/                  ← Layer 3: feature modules (29+)
│   ├── log/                  ← each module: <name>.sh + manifest.sh
│   ├── str/
│   ├── task/
│   └── ... (26+ more)
│
├── plugins/                  ← Layer 4: opt-in runtime extensions
│   └── example/
│
├── generated/                ← auto-generated, do not edit
│   ├── autoload.map
│   └── manifests.cache
│
├── bin/
│   └── ab                    ← CLI toolchain
│
├── tests/                    ← test suite (1517+ assertions)
│   ├── runtime/
│   ├── modules/
│   └── helpers/
│
├── docs/                     ← official documentation
├── wiki/                     ← community wiki
├── man/                      ← Unix man pages
└── .github/                  ← CI/CD workflows + community files
```

---

## Key Design Decisions

| Decision | Rationale |
|---|---|
| `mkdir(2)` for mutex | POSIX atomic; works on macOS, Linux, NFS, Docker. `flock` is Linux-only. |
| Output params (`_AB_TASK_LAST_ID`) | `$()` subshell kills background jobs; costs 50ms/call on cloud. |
| `:-` in load guard | `set -u` errors on unset vars. `${_AB_MOD_X:-}` safely returns empty string. |
| Manifests as bash files | Zero external parser deps; `source manifest.sh` IS the parser. |
| Kahn's algorithm | Guaranteed correct order; cycle detection included. |
| 2-space indentation | Shell nests deeply; 4-space regularly pushes code off 120-char terminals. |
| No external test framework | Zero runtime deps; built-in runner works on any Bash 4.4+. |
| `disown` in async tasks | Removes jobs from the shell's job table, enabling true detachment. |

---

## Extending the Architecture

### Adding a New Module (common)

```bash
# 1. Scaffold
bash bin/ab new module mymodule

# 2. Implement modules/mymodule/mymodule.sh
# 3. Fill modules/mymodule/manifest.sh
# 4. Register
bash bin/ab generate

# 5. Test
bash bin/ab test
```

See [Module Development Guide](../module-system/creating-modules.md).

### Adding a New Plugin (common)

```bash
bash bin/ab new plugin myplugin
# Implement + test
```

See [Plugin Development Guide](../plugin-system/creating-plugins.md).

### Adding a New Runtime Subsystem (rare)

Only if you are extending the core runtime, not adding user-facing features:

1. Create `runtime/<name>.sh` with the kernel subsystem pattern
2. Add `ab::_kernel::_source "${AB_ROOT_DIR}/runtime/<name>.sh"` to `kernel.sh` in correct order
3. `bash bin/ab generate`
4. Write tests in `tests/runtime/test_<name>.sh`
5. Document in `docs/runtime/<name>.md` and update `docs/architecture/overview.md`
