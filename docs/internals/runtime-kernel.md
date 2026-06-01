# Runtime Kernel Internals

Deep technical documentation of `runtime/kernel.sh` — the core of the AstraBash runtime.

---

## Overview

The kernel is the single file sourced by `astrabash.sh`. It is responsible for:

1. Bootstrapping all 14 runtime subsystems
2. Selecting and executing the appropriate boot strategy
3. Wiring the module loader (`ab::import`)
4. Running plugin discovery and activation
5. Emitting `BOOT_COMPLETE`

Everything in AstraBash flows through the kernel. A user-facing script calls `source astrabash.sh`, which calls `source runtime/kernel.sh`. That is the only source call in `astrabash.sh`.

---

## Boot Strategy Selection

The kernel reads `$AB_BOOT_MODE` (default: `fast`) and selects a strategy:

```
AB_BOOT_MODE=ultra    → _ab_boot_ultra()
AB_BOOT_MODE=minimal  → _ab_boot_minimal()
AB_BOOT_MODE=fast     → _ab_boot_fast()
AB_BOOT_MODE=scan     → _ab_boot_scan()
AB_BOOT_MODE=preload  → _ab_boot_preload()
```

Each strategy shares the same subsystem boot sequence (steps 1–3 below), then diverges in module discovery.

---

## Boot Phase 1 — Core Subsystems

The following subsystems are sourced in strict order. Each depends on the ones above it:

```
1. runtime/compat.sh     — MUST be first; provides assoc array shims for all others
2. runtime/registry.sh   — module metadata store; depends on compat assoc arrays
3. runtime/cache.sh      — L1 (memory) + L2 (file) cache; depends on registry
4. runtime/manifest.sh   — manifest parser; uses registry and cache
5. runtime/events.sh     — event bus (on/emit/off); standalone
6. runtime/lock.sh       — file-based mutex; standalone
7. runtime/signal.sh     — composable trap routing; depends on events
8. runtime/error.sh      — error handling, ab::error::throw; depends on events
9. runtime/capability.sh — capability detection (jq, hash, etc.); depends on registry
10. runtime/context.sh   — call-stack context tracking; depends on events
11. runtime/profiler.sh  — timing and instrumentation; depends on compat
12. runtime/resolver.sh  — dependency resolution, topo sort; depends on registry
13. runtime/plugin.sh    — plugin lifecycle; depends on events, registry
14. runtime/autoload.sh  — lazy-load trigger (installs __autoload function); depends on registry
```

**Why this order matters:**

- `compat.sh` provides `ab::compat::declare_assoc` — if any other file is sourced first and tries to declare an assoc array, it may use Bash-only syntax and fail on Zsh.
- `registry.sh` uses compat's assoc arrays immediately on load.
- `signal.sh` subscribes to events for composable trap routing — must come after `events.sh`.
- `autoload.sh` installs the `__autoload` function that intercepts undefined command lookups — must come last so all other subsystems are ready.

---

## Boot Phase 2 — Module Discovery

### Ultra Mode

```bash
_ab_boot_ultra() {
  # Step 1: Read manifests.cache (8-field format)
  #   Format: ID VERSION DESCRIPTION AUTHOR LAZY DEPS TAGS DIR EXPORTS
  # Step 2: Register each module without sourcing
  # Step 3: Read autoload.map (function→module index)
  # Step 4: Install autoload shims
  # Zero filesystem finds, zero manifest.sh executions
}
```

Ultra mode is the fastest because it reads two pre-built files (`generated/manifests.cache` and `generated/autoload.map`) and never runs `find`. Module source files are not loaded until `ab::import` is called.

### Fast Mode

```bash
_ab_boot_fast() {
  # Step 1: Read generated/autoload.map
  # Step 2: Install autoload shims from the map
  # Step 3: Scan manifest.sh files lazily (only on first import of each module)
  # Falls back to scan mode if autoload.map is missing
}
```

### Scan Mode

```bash
_ab_boot_scan() {
  # Step 1: find modules/ -name 'manifest.sh'
  # Step 2: Source each manifest.sh and register metadata
  # Step 3: Rebuild generated/autoload.map
  # Most expensive — runs find + sources 29+ manifest files
}
```

### Minimal Mode

```bash
_ab_boot_minimal() {
  # Only subsystems are loaded (steps 1–14 above)
  # No modules discovered, no plugins loaded
  # Fastest for scripts that only need lock/signal/events
}
```

### Preload Mode

```bash
_ab_boot_preload() {
  # Same as fast boot, then:
  # Step 4: ab::import all non-lazy modules eagerly
  # Pays boot cost once; subsequent imports are free
}
```

---

## The `ab::import` Function

`ab::import` is defined in the kernel. It is the primary public API for loading modules.

```bash
ab::import MODNAME [MODNAME...]
```

### Execution Path

```
ab::import "str"
│
├── 1. Check load guard: [[ -n "${_AB_MOD_STR_LOADED:-}" ]] → return early if loaded
│
├── 2. Check registry: ab::registry::is_registered "str"
│   └── If not registered → attempt lazy discovery
│
├── 3. Resolve dependencies: ab::resolver::resolve "str"
│   └── DFS walk of AB_MODULE_DEPS; import each dep first
│
├── 4. Emit MODULE_LOADING event: ab::events::emit "MODULE_LOADING" "str"
│
├── 5. Source the module: source "${AB_ROOT_DIR}/modules/str/str.sh"
│   └── Module sets its load guard: readonly _AB_MOD_STR_LOADED=1
│
├── 6. Emit MODULE_LOADED event: ab::events::emit "MODULE_LOADED" "str"
│
└── 7. Increment registry load counter: ab::registry::mark_loaded "str"
```

### Idempotency

The load guard (`_AB_MOD_<NAME>_LOADED`) is set by the module itself (not the kernel). This means:

1. The kernel checks the guard before even touching the registry
2. If the module was somehow sourced outside of `ab::import`, the guard still prevents double-loading
3. Parallel imports of the same module are safe (the second call hits the guard and returns)

---

## The Registry (`runtime/registry.sh`)

The registry stores module metadata using associative arrays:

```bash
_AB_REG_MODULES     — array of registered module IDs
_AB_REG_PATHS       — module ID → module directory
_AB_REG_DEPS        — module ID → space-separated dependency list
_AB_REG_LAZY        — module ID → "1" if lazy
_AB_REG_LOADED      — module ID → "1" if loaded
_AB_REG_EXPORTS     — module ID → space-separated export list
_AB_REG_LOADED_COUNT — integer count of loaded modules
```

All arrays are declared with `ab::compat::declare_assoc` for cross-shell safety.

### `mark_loaded`

```bash
ab::registry::mark_loaded "str"
# 1. Sets _AB_REG_LOADED["str"]="1"
# 2. Increments _AB_REG_LOADED_COUNT (using $(( count + 1 )) — safe with set -e)
# 3. Idempotent: does NOT double-count if called twice for the same module
```

---

## The Cache (`runtime/cache.sh`)

Two-level cache:

**L1 (in-memory):** Associative array `_AB_CACHE_L1_DATA`. Zero-latency reads. Lost on process exit.

**L2 (file-based):** Files in `${AB_CACHE_DIR:-$HOME/.cache/astrabash/}`. Survive process restarts. Used for manifest parsing results and generated artifacts.

```bash
# L1 write/read
ab::cache::l1::set "key" "value"
ab::cache::l1::get "key"

# L2 write/read (persists)
ab::cache::l2::set "key" "value"
ab::cache::l2::get "key"

# Auto-level (L1 first, then L2)
ab::cache::set "key" "value"
ab::cache::get "key"
```

Cache keys are namespaced: `ab::<module>:<key>`.

---

## Event Bus (`runtime/events.sh`)

The event bus is a pure-shell pub/sub system:

```bash
# Internal data structure:
_AB_EVENTS_HANDLERS — assoc array: event_name → space-separated handler list

# Public API:
ab::events::on    EVENT HANDLER    # subscribe
ab::events::off   EVENT HANDLER    # unsubscribe
ab::events::emit  EVENT [ARGS...]  # fire synchronously
ab::events::emit_async EVENT [ARGS...]  # fire without waiting
ab::events::wait_for EVENT [TIMEOUT]   # block until event fires
```

**Duplicate prevention:** When `on` is called, the kernel checks if the handler is already registered using a pure-shell `case` pattern (no subshell fork). Duplicate registrations are silently ignored.

**Middleware:** Handlers can be layered with `ab::events::use_middleware HANDLER` — called for every event before the target handler.

---

## Signal Routing (`runtime/signal.sh`)

Shell traps are global — only one handler per signal. The signal subsystem implements a composable router:

```bash
# Instead of:
trap 'my_handler' SIGTERM   # overwrites previous trap

# Use:
ab::signal::on SIGTERM my_handler      # adds to chain
ab::signal::on SIGTERM another_handler # also runs
ab::signal::off SIGTERM my_handler     # remove one
ab::signal::clear SIGTERM              # remove all
```

Internally, the router maintains a list of handlers per signal. When a signal fires, the router calls each handler in registration order.

---

## Capability Detection (`runtime/capability.sh`)

At boot, the kernel probes for optional system capabilities:

| Capability | Probe | Variable |
|---|---|---|
| `json` | `type jq >/dev/null 2>&1` | `AB_CAP_JSON=jq\|shell` |
| `http` | `type curl >/dev/null 2>&1` | `AB_CAP_HTTP=curl\|wget\|none` |
| `hash` | `type sha256sum >/dev/null 2>&1` | `AB_CAP_HASH=sha256sum\|shasum\|none` |
| `notify` | `type notify-send >/dev/null 2>&1` | `AB_CAP_NOTIFY=notify-send\|...` |
| `clipboard` | `type pbcopy >/dev/null 2>&1` | `AB_CAP_CLIPBOARD=pbcopy\|...` |

Modules use `$AB_CAP_*` to select the best available implementation.

Capability detection can be disabled: `AB_CAPS_ENABLED=0`.

---

## Plugin Lifecycle (`runtime/plugin.sh`)

After module discovery, the kernel activates plugins:

```
1. Discover: find plugins/ -name 'plugin.manifest'
2. For each plugin directory:
   a. Source plugin.manifest → read AB_PLUGIN_ID, AB_PLUGIN_DEPS, etc.
   b. Check AB_PLUGIN_<NAME>_ENABLED (default: 1)
   c. Source plugin.sh
   d. Import AB_PLUGIN_DEPS modules
   e. Call ab::plugin::<name>::on_activate()
   f. Emit PLUGIN_ACTIVATED event
3. Emit BOOT_COMPLETE
```

Plugins are skipped entirely when `AB_PLUGINS_ENABLED=0`.

---

## The Autoload Shim

`runtime/autoload.sh` installs a `command_not_found_handle` (bash) or `command_not_found_handler` (zsh) function. When a function is called that doesn't exist yet, the handler:

1. Looks up the function in `_AB_AUTOLOAD_MAP` (from `generated/autoload.map`)
2. If found, calls `ab::import <module>` to load it
3. Then calls the function with the original arguments

This is what makes lazy loading transparent: you can call `ab::str::trim` without ever explicitly calling `ab::import str`, as long as the autoload map exists.

---

## Profiler Integration (`runtime/profiler.sh`)

When `AB_PROFILER_ENABLED=1`, the profiler wraps `ab::import`:

```bash
# Profiler patches ab::import to record timing:
_original_import="$(declare -f ab::import)"
ab::import() {
  local _start; _start="$(ab::compat::hrtime_ms)"
  # Call original ab::import
  eval "${_original_import/ab::import/___ab_import_orig}"
  ___ab_import_orig "$@"
  local _elapsed=$(( $(ab::compat::hrtime_ms) - _start ))
  ab::profiler::_record_module_time "$1" "${_elapsed}"
}
```

Profiler data is available via `ab::profiler::summary` and `ab::profiler::top_n`.

---

## Error Handling (`runtime/error.sh`)

When `AB_RUNTIME_STRICT=1`, the kernel installs an ERR trap:

```bash
trap 'ab::error::_on_err $? "${BASH_COMMAND}" "${FUNCNAME[*]}" "${BASH_LINENO[*]}"' ERR
```

This calls `ab::events::emit "ERROR_THROWN"` with the error message, allowing plugins and modules to react to runtime errors.

Manual error throwing:

```bash
ab::error::throw "Something went wrong" 1
# → emits ERROR_THROWN event
# → exits with code 1 if not caught
```

---

## Context Tracking (`runtime/context.sh`)

Maintains a call stack of named execution contexts:

```bash
ab::context::push "database_migration"
ab::context::push "apply_patch_001"

ab::context::current   # → apply_patch_001
ab::context::stack     # → database_migration > apply_patch_001

ab::context::pop
ab::context::current   # → database_migration
```

Context is included in error messages and log output when `AB_RUNTIME_DEBUG=1`.

---

## Resolver (`runtime/resolver.sh`)

The dependency resolver performs a topological sort of module dependencies:

```bash
ab::resolver::resolve "task"
# Output: log proc task  (in dependency order)

ab::resolver::resolve_dep_order "a" "b" "c"
# Performs DFS with cycle detection
# Returns modules in safe load order
```

If a circular dependency is detected, the resolver emits an error and the import fails cleanly.

---

## Environment Variables (Kernel)

| Variable | Default | Description |
|---|---|---|
| `AB_BOOT_MODE` | `fast` | Boot strategy |
| `AB_PROFILER_ENABLED` | `0` | Enable profiling |
| `AB_RUNTIME_DEBUG` | `0` | Enable verbose debug output |
| `AB_RUNTIME_STRICT` | `0` | Install ERR trap |
| `AB_PLUGINS_ENABLED` | `1` | Load plugins at boot |
| `AB_CAPS_ENABLED` | `1` | Run capability detection |
| `AB_CACHE_DIR` | `~/.cache/astrabash` | Cache directory |
| `AB_LOCK_DIR` | `/tmp/astrabash.locks` | Lock directory |

---

## See Also

- [Boot Sequence](../runtime/boot-sequence.md) — step-by-step boot trace
- [Performance Guide](../performance/index.md) — choosing boot modes
- [Plugin System](../plugin-system/creating-plugins.md) — plugin lifecycle
- [Module Development](../module-system/creating-modules.md) — writing modules
