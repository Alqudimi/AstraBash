# AstraBash — Complete Overview

> **AstraBash** is a production-grade modular runtime framework for Bash 4.4+ and Zsh 5.0+.  
> It brings the engineering discipline of modern software development — modules, namespaces,  
> dependency management, async execution, typed stores, and a plugin ecosystem — to the shell,  
> without replacing it.

---

## Table of Contents

- [What Problem Does AstraBash Solve?](#what-problem-does-astrabash-solve)
- [Core Philosophy](#core-philosophy)
- [Architecture at a Glance](#architecture-at-a-glance)
- [The Four Layers](#the-four-layers)
- [The 14 Runtime Subsystems](#the-14-runtime-subsystems)
- [The Module System](#the-module-system)
- [Boot Modes](#boot-modes)
- [The Plugin System](#the-plugin-system)
- [Cross-Shell Compatibility](#cross-shell-compatibility)
- [Performance Model](#performance-model)
- [The Developer Toolchain](#the-developer-toolchain)
- [Who Is AstraBash For?](#who-is-astrabash-for)
- [Where to Go Next](#where-to-go-next)

---

## What Problem Does AstraBash Solve?

Shell scripting is the lingua franca of systems programming. DevOps pipelines, deployment scripts,
server management, CI/CD orchestration, build systems — all of this lives in the shell. Bash and
Zsh are everywhere, and they are not going away.

But as shell scripts grow, they fall apart. Not because the shell is weak — it is remarkably
powerful — but because there is no established engineering infrastructure for large-scale shell
programs.

| Problem | Without AstraBash | With AstraBash |
|---|---|---|
| **Code reuse** | Copy-paste functions across 30 repos | `ab::import str` — one source of truth |
| **Name collisions** | `process_file()` in 12 different scripts | `ab::file::process` — namespaced always |
| **Async execution** | Fragile `&`/`wait` patterns that lose output | `ab::task::run_async` with state tracking |
| **Concurrency safety** | `flock` varies by OS; `lockfile` not portable | Atomic `mkdir(2)` mutex — POSIX, everywhere |
| **State persistence** | One-off files in `/tmp`, lost on reboot | `ab::store::set` with TTL and type safety |
| **Error handling** | `set -e` kills on innocuous failures | Structured error API with stack traces |
| **Dependency management** | Manual sourcing, wrong order, double-sources | Manifest-declared deps, topological sort |
| **Testability** | Shell functions are hard to test in isolation | Standard test infrastructure, 1517+ assertions |
| **Performance** | Load everything at startup every time | Lazy loading — pay only for what you use |
| **Logging** | `echo "DEBUG: ..."` scattered everywhere | Structured log levels with timestamps |
| **Cross-shell** | Bash 4 vs Bash 5 vs Zsh subtle differences | `compat.sh` abstracts every difference |
| **Documentation** | Non-existent or a stale README | Self-describing manifests + this ecosystem |

AstraBash is the answer to: *"What if shell scripting had the infrastructure of a modern language ecosystem?"*

---

## Core Philosophy

### 1. Shell Scripts Are Real Software

Complex shell programs deserve the same engineering discipline as any other software. The assumption
that "if it gets complex, rewrite it in Python" is wrong for a large class of problems. Deployment
scripts, build systems, and CI/CD pipelines *belong* in the shell. They should be *well-engineered*
shell programs, not abandoned ones.

### 2. Explicit Over Implicit

Every import is declared. Every dependency is listed in the manifest. Every function's module is
visible in its name. Nothing happens by magic.

```bash
# You always know exactly what you are using
ab::import log str task store
```

### 3. Idempotent by Default

Every module has a load guard. `ab::import` called 100 times on the same module is identical to
calling it once. Scripts can safely import the same module from multiple places with no performance
or correctness penalty.

### 4. Zero Global Leaks

Internal variables use `_AB_<MODULE>_` prefixes. Public functions use `ab::<module>::<verb>`
prefixes. There are no implicit side effects across module boundaries. A module that is not imported
leaves no trace in the environment.

### 5. Production-Quality Error Handling

`set -euo pipefail` everywhere. Safe arithmetic that cannot overflow silently. Proper quoting on
every variable. Meaningful error messages that tell you *what* failed and *where*.

### 6. Pay Only for What You Use

Lazy loading is the default. A script that imports `log` and `str` never loads the async task
engine, the HTTP client, the Docker module, or any of the 27 other modules it does not need.

---

## Architecture at a Glance

```
┌─────────────────────────────────────────────────────────────────────────┐
│                           astrabash.sh                                   │
│                   (Entry Point / Double-Source Guard)                    │
└────────────────────────────────┬────────────────────────────────────────┘
                                 │  source
                  ┌──────────────▼─────────────────┐
                  │       runtime/kernel.sh          │
                  │  Boot Orchestrator               │
                  │  Loads 14 subsystems in order    │
                  └─┬──────────┬───────────┬────────┘
                    │          │           │
         ┌──────────▼───┐ ┌───▼─────┐ ┌──▼──────────┐
         │  compat.sh   │ │event.sh │ │  lock.sh     │
         │  Bash/Zsh    │ │Pub/Sub  │ │  Atomic      │
         │  Abstraction │ │Event Bus│ │  mkdir(2)    │
         └──────────────┘ └─────────┘ └─────────────┘
                    │          │           │
         ┌──────────▼──────────▼───────────▼──────────┐
         │              registry.sh                     │
         │  Central module / function metadata store    │
         │  _AB_REG_FUNC_MAP · _AB_REG_MOD_STATE        │
         └──────────────────┬──────────────────────────┘
                            │  ab::import <name>
              ┌─────────────▼──────────────────┐
              │          autoload.sh             │
              │  Lazy loading via function stubs │
              │  autoload.map → O(1) lookup      │
              └─────────────┬──────────────────-┘
                            │  stub → real on first call
       ┌────────────────────▼────────────────────────┐
       │                modules/ (29+)                 │
       │  log · str · arr · task · store · math · fmt  │
       │  http · json · git · docker · crypto · ...    │
       └────────────────────┬────────────────────────-┘
                            │  opt-in at boot
       ┌────────────────────▼────────────────────────┐
       │               plugins/ (opt-in)               │
       │  Lifecycle hooks · Event subscriptions        │
       │  Activated when AB_PLUGINS_ENABLED=1          │
       └─────────────────────────────────────────────-┘
```

---

## The Four Layers

### Layer 1 — Entry Point (`astrabash.sh`)

The only file users ever source. It:
- Checks the double-source guard (safe to source from multiple files in one process)
- Sets `AB_VERSION`, `AB_ROOT_DIR`, `AB_SHELL`, `AB_BOOT_MODE`
- Sources `runtime/kernel.sh`
- Does NOT define any user-facing functions itself

```bash
source astrabash.sh    # this is all users ever need
```

### Layer 2 — Runtime Kernel (`runtime/kernel.sh` + 14 subsystems)

The brain of AstraBash. Loaded automatically, never manually. Contains:
- The boot orchestrator
- All 14 runtime subsystems (registry, cache, events, locks, autoloader, etc.)
- The `ab::import` and `ab::require` functions
- The capability detection system

Users never source these files directly. They interact with the subsystems through the public
API (`ab::lock::*`, `ab::events::*`, `ab::registry::*`, etc.).

### Layer 3 — Module Library (`modules/` — 29+ modules)

The feature library. Each module is independently loadable, self-describing, and idempotent.
Modules are loaded on demand via `ab::import`.

```bash
ab::import log str task   # only these three are loaded; others are never touched
```

### Layer 4 — Plugin System (`plugins/` — opt-in)

Runtime extensions activated at boot. Plugins have full access to lifecycle hooks and the event
bus. They are opt-in (`AB_PLUGINS_ENABLED=1`) and disabled by default in test environments.

---

## The 14 Runtime Subsystems

Boot order is strict — each subsystem depends on those before it:

| # | Subsystem | Responsibility |
|---|---|---|
| 1 | `compat.sh` | Bash/Zsh abstraction layer. Must load first — all other subsystems use it. |
| 2 | `registry.sh` | Central metadata store for modules, functions, load state, and exports. |
| 3 | `error.sh` | Structured error handling, stack traces, and strict mode traps. |
| 4 | `cache.sh` | Two-tier cache: L1 in-memory associative array, L2 filesystem with TTL. |
| 5 | `profiler.sh` | Instrumentation hooks for timing boot, imports, and function calls. |
| 6 | `events.sh` | Pub/sub event bus (`on`, `off`, `emit`, `emit_async`, `once`, `wait_for`). |
| 7 | `signal.sh` | Composable signal trap routing (multiple handlers per signal, no overwriting). |
| 8 | `lock.sh` | File-based mutex using atomic `mkdir(2)`. POSIX-portable, no `flock` needed. |
| 9 | `context.sh` | Call-stack scoped key-value storage for function isolation. |
| 10 | `capability.sh` | Detects available external tools (`jq`, `openssl`, `curl`, `notify-send`, etc.). |
| 11 | `manifest.sh` | Parses module and plugin manifest files into registry entries. |
| 12 | `resolver.sh` | Dependency graph resolution via Kahn's topological sort algorithm. |
| 13 | `autoload.sh` | Lazy loading engine — installs lightweight function stubs, sources on first call. |
| 14 | `plugin.sh` | Plugin discovery, version checking, registration, and lifecycle management. |

All 14 subsystem functions are available after boot without any `ab::import`. For example,
`ab::lock::acquire`, `ab::events::emit`, and `ab::registry::list_modules` are always available.

---

## The Module System

### Import Syntax

```bash
ab::import str              # single module
ab::import log str math     # multiple in one call
ab::import task             # auto-imports task's deps: log, str
ab::require http            # same as import, but exits with error if module not found
```

### Lazy Loading Flow

When you call `ab::import task`:

1. The **manifest** for `task` is read: `AB_MODULE_DEPS=("log" "str")`
2. The **resolver** builds the full dependency graph and topologically sorts it: `[log, str, task]`
3. For each module in sorted order, the **autoloader** installs lightweight stubs for every
   exported function
4. The registry marks the module as "loaded"

When you first call `ab::task::run_async`:

1. The stub executes
2. The stub sources `modules/task/task.sh` (the real implementation)
3. The real `ab::task::run_async` function replaces the stub
4. The call completes normally

All subsequent calls go directly to the real function — zero stub overhead after first call.

### Module Anatomy

```
modules/<name>/
├── <name>.sh          ← implementation + public API
└── manifest.sh        ← metadata, deps, exports, compat info
```

Every module starts with the load guard:

```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1
```

> **The `:-` is critical.** `set -u` (nounset mode) would throw an error on an unset variable.
> The `:-` provides an empty default, making the guard safe in all strict-mode environments.

---

## Boot Modes

Choose the right boot mode for your use case:

| Mode | Bare metal | CI / cloud | How it works |
|---|---|---|---|
| `ultra` | ~5ms | ~80ms | Reads `generated/manifests.cache` — zero subshells, zero I/O beyond one file read |
| `minimal` | ~10ms | ~100ms | Kernel only — no module discovery, no autoload map |
| `fast` | ~50ms | ~2,400ms | Reads `generated/autoload.map` for O(1) lookups (default) |
| `scan` | ~80ms | ~2,900ms | Scans all `modules/*/manifest.sh` files every time |
| `preload` | ~200ms | ~3,500ms | `fast` + eagerly sources all non-lazy modules |

```bash
# Set before sourcing astrabash.sh
export AB_BOOT_MODE=ultra    # fastest — use in production scripts
export AB_BOOT_MODE=minimal  # kernel only — fastest possible startup
export AB_BOOT_MODE=fast     # balanced — default
export AB_BOOT_MODE=scan     # development — always reflects latest module changes
```

**The cloud/CI gap** is caused by subshell spawn overhead (~50ms per `$()` on cloud VMs vs ~1ms on
bare metal). `ultra` and `minimal` modes avoid this by reading pre-built artifacts with zero
subshells.

After changing or adding modules, regenerate the boot artifacts:

```bash
bash bin/ab generate    # fast: rebuild autoload.map + manifests.cache
bash bin/ab build       # full: validate + generate + syntax check
```

---

## The Plugin System

Plugins are runtime extensions that activate at boot and hook into lifecycle events. They differ
from modules in a fundamental way:

| | Module | Plugin |
|---|---|---|
| **Trigger** | Explicit `ab::import` call | Auto-activated at boot |
| **Purpose** | Feature library | Cross-cutting runtime behavior |
| **Directory** | `modules/<name>/` | `plugins/<name>/` |
| **Key files** | `<name>.sh` + `manifest.sh` | `plugin.sh` + `plugin.manifest` |
| **Enable/disable** | Boot mode or just not importing | `AB_PLUGINS_ENABLED=0/1` |
| **Test isolation** | Normal test boot | Set `AB_PLUGINS_ENABLED=0` |

Use plugins for: telemetry, audit logging, error reporting, feature flags, rate limiters, and any
behavior that should activate automatically without the user explicitly importing it.

```bash
# plugins/audit/plugin.sh
ab::plugin::audit::on_activate() {
  ab::events::on "MODULE_LOADED" ab::plugin::audit::_on_import
  ab::events::on "ERROR_THROWN"  ab::plugin::audit::_on_error
}

ab::plugin::audit::_on_import() {
  local module="$1"
  ab::log::debug "[audit] Loaded module: ${module}"
}
```

---

## Cross-Shell Compatibility

AstraBash runs on **Bash 4.4+** and **Zsh 5.0+** using the compatibility abstraction in
`runtime/compat.sh`. The compat layer provides a single API that works on both shells:

| Feature | Bash syntax | Zsh syntax | Compat API |
|---|---|---|---|
| Associative arrays | `declare -A map` | `typeset -A map` | `ab::compat::declare_assoc NAME` |
| Array set | `map[key]=val` | `map[key]=val` | `ab::compat::assoc_set NAME KEY VAL` |
| Array get | `${map[key]}` | `${map[key]}` | `ab::compat::assoc_get NAME KEY` |
| Array count | `${#map[@]}` | `${#map[@]}` | `ab::compat::assoc_count NAME [VAR]` |
| String uppercase | `${str^^}` | `${(U)str}` | `ab::compat::upper STR` |
| Function exists | `declare -F fn` | `whence -f fn` | `ab::compat::fn_exists NAME` |
| High-res time (ms) | `$EPOCHREALTIME` | `$EPOCHREALTIME` | `ab::compat::hrtime_ms` |

Any code that uses only the compat API runs identically on both shells. Code that bypasses it and
uses Bash-specific syntax will fail on Zsh.

---

## Performance Model

AstraBash's design is guided by a single key insight: **subshell spawn cost is the dominant
performance factor in shell scripts**, especially in CI and cloud environments where each `$()`
invocation costs ~50ms.

### Why Cloud Is Much Slower

```
Bare metal: 1 subshell spawn ≈ 1ms
Cloud VM:   1 subshell spawn ≈ 50ms

Classic pattern:
  result="$(cmd1 "$(cmd2 "$(cmd3)")")"  ← 3 subshells

Bare metal: ~3ms      (acceptable)
Cloud VM:   ~150ms    (painful, especially in loops)
```

### AstraBash's Internal Optimizations

| Optimization | Where Used | Benefit |
|---|---|---|
| Output parameters | `_AB_TASK_LAST_ID`, `assoc_count NAME VAR` | Zero subshells for return values |
| Pre-built autoload.map | `fast` boot mode | No filesystem scan at startup |
| `manifests.cache` | `ultra` boot mode | Zero subshells, single file read |
| `${var^^}` / `${(U)var}` | `compat.sh` | String ops without `tr` subshell |
| Load guards | Every module | Zero cost on repeat imports |
| Atomic `mkdir(2)` | `lock.sh` | No `flock` subprocess |

### Profiling Any Script

```bash
# Enable the built-in profiler
AB_PROFILER_ENABLED=1 bash my-script.sh

# Time a specific boot mode
time AB_BOOT_MODE=ultra   bash -c 'source astrabash.sh; echo done'
time AB_BOOT_MODE=minimal bash -c 'source astrabash.sh; echo done'

# Use the CLI profiler
bash bin/ab profile my-script.sh
```

---

## The Developer Toolchain

The `bin/ab` CLI provides a complete developer experience:

| Command | Purpose |
|---|---|
| `ab build` | Validate manifests, regenerate autoload.map and manifests.cache, syntax-check all modules |
| `ab generate` | Fast: regenerate maps without full validation |
| `ab bundle` | Create a single-file optimized production bundle |
| `ab doctor` | Run 160+ diagnostic checks on the environment |
| `ab health [--verbose]` | Quick health check: modules, runtime, generated assets |
| `ab info` | Show version, module count, registry stats |
| `ab list [modules\|plugins\|caps]` | List modules, plugins, or capabilities |
| `ab inspect <module>` | Show detailed module info, exports, deps |
| `ab deps <module>` | Show full dependency tree for a module |
| `ab new module` | Scaffold a new module with boilerplate |
| `ab new plugin` | Scaffold a new plugin with boilerplate |
| `ab test` | Run the full test suite |
| `ab bench` | Run the benchmark suite |
| `ab profile <script>` | Run a script with profiling enabled |
| `ab repl` | Start an interactive AstraBash shell |
| `ab validate` | Validate all manifests for correctness |
| `ab watch-mode` | Watch source files and rebuild on change |
| `ab version` | Print version information |

---

## Who Is AstraBash For?

### Shell Scripters
You write Bash/Zsh daily. You are tired of copy-pasting utility functions, dealing with global
variable collisions, and debugging scripts that work locally but fail in CI. AstraBash gives you
a module system, proper error handling, and a standard library — without abandoning the shell.

### DevOps Engineers
You manage deployment scripts, CI/CD pipelines, and infrastructure automation. You need scripts
that are reliable, observable, and maintainable by a team. AstraBash gives you structured logging,
async task management, a retry system, and a test infrastructure.

### System Administrators
You manage fleets of servers. You write scripts that run in cron, that process logs, that manage
packages. AstraBash gives you safe concurrency (atomic file-based mutexes), reliable retry logic,
and cross-shell compatibility so scripts work on every server regardless of installed shell version.

### Plugin Developers
You want to build reusable runtime extensions — audit logging, telemetry, feature flags, error
reporting. AstraBash's plugin system gives you a full lifecycle API and event bus integration.

### Framework Contributors
You want to understand or extend AstraBash itself. The runtime is deeply documented with
architecture guides, internal design decisions, and a complete test suite with 1517+ assertions.

---

## Where to Go Next

| Goal | Resource |
|---|---|
| Install AstraBash | [Installation Guide](../installation/index.md) |
| Write your first script in 5 minutes | [Quick Start](../quickstart/index.md) |
| Learn step by step | [Tutorials](../tutorials/01-hello-astrabash.md) |
| Understand the internals | [Runtime Architecture](../architecture/overview.md) |
| Boot sequence deep dive | [Boot Sequence](../runtime/boot-sequence.md) |
| See all available functions | [API Reference](../api/index.md) |
| Create your own module | [Module Development](../module-system/creating-modules.md) |
| Create your own plugin | [Plugin Development](../plugin-system/creating-plugins.md) |
| Optimize for performance | [Performance Guide](../performance/index.md) |
| Debug a problem | [Troubleshooting](../../TROUBLESHOOTING.md) |
| Contribute code or docs | [Contributing Guide](../../CONTRIBUTING.md) |

---

*AstraBash is developed and maintained by [Abdulaziz Alqudimi](https://github.com/Alqudimi).*  
*Repository: [github.com/Alqudimi/AstraBash](https://github.com/Alqudimi/AstraBash)*  
*License: MIT*
