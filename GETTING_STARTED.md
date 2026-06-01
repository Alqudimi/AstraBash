# Getting Started with AstraBash

This guide walks you from complete beginner to confident AstraBash user. No prior shell framework experience needed — but basic Bash familiarity helps.

---

## Table of Contents

1. [What is AstraBash?](#what-is-astrabash)
2. [Core Concepts](#core-concepts)
3. [The Module System](#the-module-system)
4. [Namespaces and Naming](#namespaces-and-naming)
5. [Working with Modules](#working-with-modules)
6. [Logging](#logging)
7. [String Operations](#string-operations)
8. [Array Operations](#array-operations)
9. [Async Tasks](#async-tasks)
10. [The Lock Subsystem](#the-lock-subsystem)
11. [The Key-Value Store](#the-key-value-store)
12. [Environment Variables](#environment-variables)
13. [Boot Modes](#boot-modes)
14. [Best Practices](#best-practices)
15. [Learning Path](#learning-path)

---

## What is AstraBash?

AstraBash is a **runtime framework for Bash and Zsh**. Think of it like a standard library for shell scripts — it provides:

- **Modules** — self-contained, reusable units of functionality
- **A module loader** — imports modules on demand, tracks what's loaded
- **A namespace system** — all functions follow `ab::<module>::<verb>` to avoid collisions
- **An async engine** — run background tasks, wait for them, inspect results
- **A concurrency primitive** — file-based mutex using atomic `mkdir`
- **A key-value store** — persist data between script runs with optional TTL
- **A plugin system** — extend the runtime with boot-time hooks

AstraBash turns shell scripting from a fragile art into disciplined engineering.

---

## Core Concepts

### The Entry Point

All AstraBash scripts start with one line:

```bash
source astrabash.sh
```

This line boots the runtime, initializes all subsystems, and makes `ab::import` available.

### Modules

A module is a file of related shell functions. You import what you need:

```bash
ab::import log       # logging functions
ab::import str       # string manipulation
ab::import task      # async tasks
```

Importing is **idempotent** — importing the same module twice is always safe.

### Functions

Every public function follows the pattern `ab::<module>::<verb>`:

```bash
ab::log::info "message"     # log module, info verb
ab::str::trim "  hello  "   # str module, trim verb
ab::task::run_async CMD      # task module, run_async verb
```

This convention means there are **zero name collisions** between modules.

---

## The Module System

### Importing Modules

```bash
# Single import
ab::import log

# Multiple at once
ab::import log str math arr

# With dependency auto-resolution
ab::import task   # automatically imports its dependencies (log, str)
```

### How Imports Work

When you call `ab::import task`:

1. The kernel checks if `task` is already loaded (idempotency guard)
2. It reads `task`'s manifest to find its dependencies
3. It sources those dependencies first
4. It sources `modules/task/task.sh`
5. It marks the module as loaded

### Module Manifests

Every module declares itself with a `manifest.sh`:

```bash
AB_MODULE_ID="task"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Async task execution engine"
AB_MODULE_LAZY=1                    # load on demand (not at boot)
AB_MODULE_DEPS=("log" "str")        # auto-imported before this module
AB_MODULE_EXPORTS=(
  "ab::task::run_async"
  "ab::task::wait"
  "ab::task::status"
)
```

---

## Namespaces and Naming

AstraBash uses a strict naming convention:

| Type | Pattern | Example |
|---|---|---|
| Public function | `ab::<module>::<verb>` | `ab::str::trim` |
| Public env var | `AB_<NAME>` | `AB_BOOT_MODE` |
| Internal function | `_ab_<module>_<name>` | `_ab_str_expand` |
| Internal variable | `_AB_<MODULE>_<NAME>` | `_AB_LOG_LEVEL` |

**Never call internal functions** (prefixed with `_`). They are implementation details that may change.

---

## Working with Modules

### The log Module

```bash
ab::import log

ab::log::debug   "Verbose debug message"
ab::log::info    "Informational message"
ab::log::success "Operation succeeded"
ab::log::warn    "Warning — check this"
ab::log::error   "Error occurred (non-fatal)"
ab::log::fatal   "Fatal — exits the script"

# Write to a log file
AB_LOG_FILE="/var/log/myscript.log"
ab::log::info "This goes to file and stdout"
```

### The str Module

```bash
ab::import str

ab::str::trim     "  hello world  "     # → "hello world"
ab::str::upper    "hello"               # → "HELLO"
ab::str::lower    "HELLO"               # → "hello"
ab::str::length   "hello"               # → 5
ab::str::contains "hello world" "world" # → 0 (true)
ab::str::starts_with "foobar" "foo"     # → 0 (true)
ab::str::ends_with   "foobar" "bar"     # → 0 (true)
ab::str::replace  "hello world" "world" "earth" # → "hello earth"
ab::str::split    "a,b,c" ","           # prints each part on a line
ab::str::repeat   "ab" 3               # → "ababab"
ab::str::pad_left "42" 5 "0"           # → "00042"
```

### The arr Module

```bash
ab::import arr

# Push elements
ab::arr::push my_list "apple" "banana" "cherry"

# Get element by index
ab::arr::get my_list 0    # → apple

# Get length
ab::arr::length my_list   # → 3

# Iterate
ab::arr::each my_list printf '%s\n'

# Map
ab::arr::map my_list ab::str::upper    # prints APPLE BANANA CHERRY

# Filter
ab::arr::filter my_list "[[ \${#item} -gt 5 ]]"  # → banana cherry

# Pop
ab::arr::pop my_list    # removes and returns last element

# Check membership
ab::arr::contains my_list "banana"   # → 0 (true)
```

### The math Module

```bash
ab::import math

ab::math::add  10 20 30     # → 60
ab::math::sub  100 25       # → 75
ab::math::mul  7 8          # → 56
ab::math::div  100 4        # → 25
ab::math::mod  17 5         # → 2
ab::math::max  3 7 2 9 1    # → 9
ab::math::min  3 7 2 9 1    # → 1
ab::math::abs  -42          # → 42
ab::math::clamp 15 0 10     # → 10 (clamped to range)
```

---

## Logging

AstraBash logging is structured, colorized, and configurable:

```bash
ab::import log

# Log levels (from lowest to highest severity)
ab::log::debug   "message"   # only shown when AB_LOG_LEVEL=debug
ab::log::info    "message"   # default level
ab::log::success "message"   # green checkmark
ab::log::warn    "message"   # yellow warning
ab::log::error   "message"   # red error (non-fatal)
ab::log::fatal   "message"   # exits with code 1

# Configure via environment variables
export AB_LOG_LEVEL="debug"       # debug|info|warn|error|fatal
export AB_LOG_FILE="/tmp/out.log" # write to file (in addition to stdout)
export AB_LOG_NO_COLOR=1          # disable ANSI colors
export AB_LOG_TIMESTAMPS=1        # prepend timestamps
```

---

## Async Tasks

The task module is one of AstraBash's most powerful features:

```bash
ab::import task log

# Start a background task
ab::task::run_async curl -s https://api.example.com/data
TID="${_AB_TASK_LAST_ID}"   # ALWAYS read from here — never use $()

ab::log::info "Task ${TID} started"

# Check status without blocking
if ab::task::is_running "${TID}"; then
  ab::log::info "Still running..."
fi

# Wait for completion
ab::task::wait "${TID}"

# Check result
if ab::task::is_done "${TID}"; then
  output="$(ab::task::output "${TID}")"
  ab::log::success "Got: ${output}"
fi

# Run multiple in parallel
ab::task::run_async process_file "file1.csv"
T1="${_AB_TASK_LAST_ID}"

ab::task::run_async process_file "file2.csv"
T2="${_AB_TASK_LAST_ID}"

ab::task::wait "${T1}"
ab::task::wait "${T2}"
```

> ⚠️ **The `$()` anti-pattern:**
> ```bash
> # WRONG — blocks until task finishes (defeats async purpose)
> TID="$(ab::task::run_async sleep 60)"
>
> # CORRECT — direct call, read from global variable
> ab::task::run_async sleep 60
> TID="${_AB_TASK_LAST_ID}"
> ```

### Task Callbacks

```bash
on_success() { local tid="$1"; ab::log::success "Task ${tid} succeeded!"; }
on_failure() { local tid="$1"; ab::log::error   "Task ${tid} failed"; }

ab::task::run_async \
  --label "data-fetch" \
  --done  on_success \
  --fail  on_failure \
  curl -s https://api.example.com
TID="${_AB_TASK_LAST_ID}"
```

---

## The Lock Subsystem

Use locks whenever multiple processes might access a shared resource:

```bash
# Basic usage
ab::lock::acquire "database_write"      # wait forever
ab::lock::acquire "database_write" 10   # wait up to 10 seconds

# Critical section
echo "data" >> /shared/file

# Always release
ab::lock::release "database_write"

# RAII style (auto-release on exit)
ab::lock::with "database_write" bash -c '
  echo "data" >> /shared/file
'

# Check if locked by another process
if ab::lock::is_locked "database_write"; then
  echo "Resource is busy"
fi

# See who holds the lock
ab::lock::owner "database_write"   # prints PID
```

---

## The Key-Value Store

Persist data between script runs:

```bash
ab::import store

# Set a value
ab::store::set "last_deploy_time"  "$(date -Iseconds)"
ab::store::set "api_endpoint"      "https://api.example.com"

# Set with TTL (auto-expires after N seconds)
ab::store::set "session_token"     "abc123"  3600   # 1 hour

# Get a value
endpoint="$(ab::store::get "api_endpoint")"

# Check if key exists
if ab::store::has "last_deploy_time"; then
  echo "Deployed before"
fi

# Delete a key
ab::store::delete "session_token"

# List all keys
ab::store::list

# Get all as key=value pairs
ab::store::dump
```

---

## Environment Variables

Key environment variables that control AstraBash's behavior:

| Variable | Default | Description |
|---|---|---|
| `AB_ROOT_DIR` | (auto-detected) | Path to AstraBash installation |
| `AB_BOOT_MODE` | `fast` | Boot mode: `fast`, `minimal`, `scan`, `preload` |
| `AB_PLUGINS_ENABLED` | `1` | Enable/disable plugin loading |
| `AB_LOG_LEVEL` | `info` | Log level: `debug`, `info`, `warn`, `error`, `fatal` |
| `AB_LOG_FILE` | (none) | Path to log file |
| `AB_LOG_NO_COLOR` | `0` | Disable ANSI color output |
| `AB_LOCK_DIR` | `/tmp/astrabash.locks` | Directory for lock files |
| `AB_PROFILER_ENABLED` | `0` | Enable boot profiler |

---

## Boot Modes

```bash
# fast (default) — lazy loading via autoload.map
AB_BOOT_MODE=fast source astrabash.sh   # ~50ms on bare metal

# minimal — kernel only, no module discovery
AB_BOOT_MODE=minimal source astrabash.sh  # ~10ms

# scan — rebuild registry from manifests (use after adding modules)
AB_BOOT_MODE=scan source astrabash.sh

# preload — eager-load all modules at boot
AB_BOOT_MODE=preload source astrabash.sh
```

**Guideline:**
- Use `fast` for interactive sessions and general scripts
- Use `minimal` for utility scripts that need just 1–2 modules
- Use `scan` when you've just added or removed a module
- Use `preload` for long-running scripts that use many modules

---

## Best Practices

### ✅ Do This

```bash
# Always set strict mode in your scripts
set -euo pipefail

# Always disable plugins in tests
AB_PLUGINS_ENABLED=0 source astrabash.sh

# Import all needed modules at the top
ab::import log str math arr

# Use the compat layer for cross-shell operations
ab::compat::declare_assoc my_map

# Use safe arithmetic
counter=$(( counter + 1 ))   # not: (( counter++ ))
```

### ❌ Avoid This

```bash
# Never use $() with run_async
TID="$(ab::task::run_async sleep 60)"   # WRONG — blocks!

# Never call internal functions
_ab_task_new_id                          # WRONG — private API

# Never use $$ in shared lock paths
AB_LOCK_DIR="/tmp/locks.$$"             # WRONG — each process gets different path

# Never use printf without format string
printf '-1'                             # WRONG — treated as flag on some systems
printf '%s' '-1'                        # CORRECT
```

---

## Learning Path

Ready to go deeper? Follow this progression:

1. **Beginner** — You are here. Complete the [Tutorials](docs/tutorials/) section.
2. **Intermediate** — Read [Module Development Guide](docs/module-system/creating-modules.md). Write your first module.
3. **Advanced** — Read [Plugin Development Guide](docs/plugin-system/creating-plugins.md). Read [Runtime Internals](docs/internals/boot-sequence.md).
4. **Expert** — Read [Architecture Documentation](docs/architecture/overview.md). Study the [Async Engine Internals](docs/internals/task-engine.md).
5. **Contributor** — Read [CONTRIBUTING.md](CONTRIBUTING.md) and [Contributor Guide](docs/contributor-guide/).

---

*Continue to: [Module System Deep Dive](docs/module-system/overview.md)*
