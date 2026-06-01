# Tutorial 1: Hello, AstraBash!

Welcome! This tutorial introduces the fundamental concepts of AstraBash through a series of hands-on examples. By the end, you'll understand modules, namespaces, and the import system.

**Prerequisites:** AstraBash installed, basic Bash familiarity. See [INSTALL.md](../../INSTALL.md) if needed.

**Time required:** ~20 minutes

---

## 1.1 — Your First AstraBash Script

Create a file called `hello.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail
source ~/.local/share/astrabash/astrabash.sh

ab::import log

ab::log::info    "Hello from AstraBash!"
ab::log::success "Script started successfully"
ab::log::warn    "This is a warning (for demonstration)"
ab::log::error   "This is a non-fatal error"
```

Run it:
```bash
bash hello.sh
```

You should see colorized output with log levels.

**What happened?**
- `source astrabash.sh` boots the runtime (loads ~14 subsystems)
- `ab::import log` loads the logging module
- `ab::log::*` functions are now available

---

## 1.2 — The Import System

Every AstraBash module must be explicitly imported. Let's explore:

```bash
#!/usr/bin/env bash
set -euo pipefail
source ~/.local/share/astrabash/astrabash.sh

ab::import log str math

# String operations
name="  hello, world  "
trimmed="$(ab::str::trim "${name}")"
upper="$(ab::str::upper "${trimmed}")"

ab::log::info "Original: '${name}'"
ab::log::info "Trimmed:  '${trimmed}'"
ab::log::info "Upper:    '${upper}'"

# Math
a=10
b=25
sum="$(ab::math::add "${a}" "${b}")"
ab::log::info "${a} + ${b} = ${sum}"
```

**Key insight:** Importing is idempotent. Calling `ab::import str` 10 times is identical to calling it once — the second through tenth calls are no-ops.

---

## 1.3 — Namespaces

All AstraBash functions follow the `ab::<module>::<verb>` pattern. This is not just convention — it is the core design:

```bash
ab::log::info     # "info" verb from the "log" module
ab::str::trim     # "trim" verb from the "str" module
ab::math::add     # "add" verb from the "math" module
ab::task::run_async  # "run_async" verb from the "task" module
```

This means **no name collisions** between modules, ever. A project that uses 15 modules can safely use `upper` in two different modules (`ab::str::upper` and `ab::math::upper` are completely distinct).

---

## 1.4 — Available Modules

See all available modules:

```bash
ab::registry::list_modules
```

Get information about a specific module:

```bash
ab info   # runtime info + all loaded modules
```

---

## 1.5 — Multiple Imports

```bash
#!/usr/bin/env bash
set -euo pipefail
source ~/.local/share/astrabash/astrabash.sh

# Import everything you need at the top
ab::import log str math arr

ab::log::section "String Operations"
words=("hello" "world" "from" "astrabash")
ab::arr::push my_words "${words[@]}"
ab::arr::each my_words ab::str::upper

ab::log::section "Math Operations"
numbers=(1 2 3 4 5 6 7 8 9 10)
ab::arr::push my_nums "${numbers[@]}"
total=0
for n in "${numbers[@]}"; do
  total="$(ab::math::add "${total}" "${n}")"
done
ab::log::info "Sum of 1-10: ${total}"
ab::log::info "Max of 1-10: $(ab::math::max "${numbers[@]}")"
```

---

## 1.6 — Configuring Logging

The log module is highly configurable:

```bash
#!/usr/bin/env bash
set -euo pipefail

# Configure before sourcing
export AB_LOG_LEVEL="debug"          # show all messages including debug
export AB_LOG_TIMESTAMPS=1           # prepend ISO timestamps
export AB_LOG_FILE="/tmp/myapp.log"  # also write to file

source ~/.local/share/astrabash/astrabash.sh
ab::import log

ab::log::debug "This debug message is now visible"
ab::log::info  "Timestamped messages in the log file too"

# Change level at runtime
ab::log::set_level warn
ab::log::debug "This won't show (below warn level)"
ab::log::warn  "This will show"
```

---

## 1.7 — Boot Modes

Control startup behavior:

```bash
# Fast boot (default) — lazy loading, uses autoload.map
AB_BOOT_MODE=fast source astrabash.sh

# Minimal boot — kernel only, manually import what you need
AB_BOOT_MODE=minimal source astrabash.sh
ab::import str   # only load str, nothing else

# Profile the boot to see where time is spent
AB_PROFILER_ENABLED=1 source astrabash.sh
```

---

## Summary

You've learned:

| Concept | How |
|---|---|
| Source the runtime | `source astrabash.sh` |
| Import a module | `ab::import <name>` |
| Call a function | `ab::<module>::<verb> [args]` |
| Configure logging | `AB_LOG_LEVEL`, `AB_LOG_FILE`, etc. |
| Change boot mode | `AB_BOOT_MODE=minimal\|fast\|scan` |

## Next Tutorial

[Tutorial 2: Arrays, Math, and Data Structures →](02-data-structures.md)
