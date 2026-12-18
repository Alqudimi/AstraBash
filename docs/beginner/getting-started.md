# Getting Started with AstraBash

> A beginner-friendly introduction to AstraBash — what it is, why it exists,
> and how to write your first real scripts.

---

## What Is AstraBash?

AstraBash is a **Bash/Zsh framework** that makes shell scripting feel like a proper programming
language. It provides:

- **29+ modules** with clean APIs (strings, arrays, HTTP, async tasks, locks, logging, and more)
- **Lazy loading** — only load the code you actually use
- **Async task engine** — run multiple operations in parallel
- **Safe error handling** — fail loud and early, with context
- **Cross-shell compatibility** — works on Bash 4.4+ and Zsh 5.0+

If you've ever written a Bash script and thought "there should be a better way to do this",
AstraBash is that better way.

---

## The Core Idea

Plain Bash has two big problems:

1. **Everything is global.** Functions, variables — they all collide when you source multiple files.
2. **Everything is manual.** Want to retry an HTTP request? Write the retry loop yourself.
   Want parallel execution? Manage PIDs manually.

AstraBash solves both:

```bash
# Plain Bash
trim() {
  local s="${1#"${1%%[![:space:]]*}"}"
  echo "${s%"${s##*[![:space:]]}"}"  # copy-paste this everywhere
}
result="$(trim "  hello  ")"

# AstraBash
ab::import str
result="$(ab::str::trim "  hello  ")"   # clean, namespaced, tested
```

---

## Installation

```bash
# One-line installer
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)

# Verify
ab version    # → AstraBash 2.3.0
ab doctor     # → All checks passed
```

After installation, add this to your scripts:

```bash
source astrabash.sh
# or if installed to a custom location:
source "${AB_ROOT_DIR}/astrabash.sh"
```

---

## Your First Script

```bash
#!/usr/bin/env bash
set -euo pipefail              # strict mode — fail fast

source astrabash.sh            # load AstraBash

ab::import log str             # import the modules you need

# String operations
name="  alice smith  "
clean="$(ab::str::trim "${name}")"      # "alice smith"
upper="$(ab::str::upper "${clean}")"    # "ALICE SMITH"

# Logging with levels
ab::log::info    "Processing: ${clean}"
ab::log::success "Result: ${upper}"
ab::log::warn    "This is just a warning"
```

Run it: `bash my-script.sh`

---

## The Module System

Modules are libraries. You import them before using them:

```bash
ab::import str           # string operations
ab::import arr           # array operations
ab::import log           # structured logging
ab::import math          # arithmetic
ab::import task          # async/parallel execution
ab::import http          # HTTP requests
ab::import store         # persistent key-value storage
ab::import json          # JSON parsing
```

You can import multiple at once:

```bash
ab::import log str arr math
```

### Finding Modules

```bash
ab list modules          # all 29+ modules with descriptions
ab list text             # modules tagged "text"
ab inspect str           # full API for the str module
ab inspect task          # full API for the task module
```

---

## Logging

The `log` module provides structured, leveled logging:

```bash
ab::import log

ab::log::debug   "Verbose debug info"          # only shown if AB_LOG_LEVEL=DEBUG
ab::log::info    "Normal operation"
ab::log::success "Something completed OK"
ab::log::warn    "Something might be wrong"
ab::log::error   "An error occurred (script continues)"
ab::log::fatal   "Unrecoverable error"   # this exits the script
ab::log::section "Starting Phase 2"     # visual separator

# Log to a file as well as stdout
ab::log::set_file "/var/log/my-app.log"

# Control log level
export AB_LOG_LEVEL=DEBUG    # show DEBUG messages
export AB_LOG_LEVEL=ERROR    # only show errors
```

---

## String Operations

```bash
ab::import str

# Trim whitespace
ab::str::trim "  hello  "           # → "hello"

# Case conversion
ab::str::upper "hello"              # → "HELLO"
ab::str::lower "HELLO"              # → "hello"

# Check content
ab::str::contains "hello world" "world"    # exit 0 (true)
ab::str::starts_with "hello" "hel"         # exit 0 (true)
ab::str::ends_with "hello.sh" ".sh"        # exit 0 (true)

# Manipulation
ab::str::replace "hello world" "world" "bash"    # → "hello bash"
ab::str::repeat "-" 40                            # → "----------------------------------------"

# Length
ab::str::length "hello"             # → 5

# Split into array
ab::str::split "a,b,c" "," parts    # parts=( "a" "b" "c" )
echo "${parts[1]}"                   # → b
```

---

## Array Operations

```bash
ab::import arr

# Build an array
declare -a fruits=()
ab::arr::push fruits "apple" "banana" "cherry"

# Access
echo "${fruits[0]}"             # → apple
echo "${#fruits[@]}"            # → 3

# Check membership
ab::arr::contains fruits "banana"  && echo "yes" || echo "no"   # → yes

# Iterate
ab::arr::each fruits ab::log::info    # logs each item

# Transform
ab::arr::sort fruits                  # sorts in-place
ab::arr::unique fruits                # removes duplicates in-place

# Filter
ab::arr::filter fruits '_filter() { [[ "${1}" == a* ]]; }' '_filter'
# keeps only elements starting with "a"
```

---

## Math Operations

```bash
ab::import math

ab::math::add   10 20 30        # → 60
ab::math::sub   100 30          # → 70
ab::math::mul   6 7             # → 42
ab::math::div   22 7            # → 3 (integer division)
ab::math::mod   10 3            # → 1
ab::math::max   5 10 3          # → 10
ab::math::min   5 10 3          # → 3
ab::math::abs  -42              # → 42
ab::math::clamp 150 0 100       # → 100 (clamps to range 0-100)
ab::math::rand  1 100           # → random number 1-100
```

---

## Parallel Execution

The most impactful feature for performance. Instead of running tasks one after another:

```bash
ab::import task log

# ❌ Sequential: takes sum of all durations
download "file1"   # 3 seconds
download "file2"   # 2 seconds
download "file3"   # 4 seconds
# Total: 9 seconds

# ✅ Parallel: takes max of all durations
ab::task::run_async download "file1"; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async download "file2"; T2="${_AB_TASK_LAST_ID}"
ab::task::run_async download "file3"; T3="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}" 30
ab::task::wait "${T2}" 30
ab::task::wait "${T3}" 30
# Total: 4 seconds (the longest one)
```

**The golden rule:** Always capture the task ID immediately after `run_async`:

```bash
ab::task::run_async my_function arg1
TID="${_AB_TASK_LAST_ID}"   # ← capture IMMEDIATELY (next line)
```

Never use `$()` to capture the return value — it blocks execution.

---

## Error Handling

AstraBash scripts run with `set -euo pipefail`, meaning:
- **`-e`:** Script exits immediately on any command failure
- **`-u`:** Script exits if you reference an unset variable
- **`-o pipefail`:** Pipe fails if any command in it fails

```bash
# Fail immediately with a message
[[ -n "${API_KEY:-}" ]] || ab::log::fatal "API_KEY is required"

# Throw a structured error (with event dispatch)
[[ -f "${config}" ]] || ab::error::throw "Config not found: ${config}"

# Retry transient failures
ab::import retry
ab::retry::run \
  --attempts 3 \
  --delay 5 \
  --exponential \
  curl -sf "https://api.example.com/health"

# Always clean up on exit
TMPDIR="$(mktemp -d)"
ab::signal::on EXIT "rm -rf '${TMPDIR}'"
```

---

## Locking (Preventing Race Conditions)

When multiple script instances might run at the same time:

```bash
# Prevent two instances from running simultaneously
ab::lock::with_timeout 30 "my_script" bash -c '
  echo "Only one instance can run this at a time"
  do_critical_work
'

# Or with explicit acquire/release:
if ab::lock::acquire "database_update" 10; then
  update_database
  ab::lock::release "database_update"
else
  echo "Another update is running"
  exit 1
fi
```

---

## The Boot Mode

When you `source astrabash.sh`, it runs a **boot sequence** that sets up the framework.
The speed depends on the boot mode:

| Mode | Speed | Use when |
|---|---|---|
| `fast` | ~50ms local | Default for development |
| `ultra` | ~5ms local | Production, CI — fastest |
| `minimal` | ~10ms local | Only need 1-2 modules |
| `scan` | ~80ms local | After adding new modules |
| `preload` | ~200ms local | Long-running service with many modules |

```bash
# Set boot mode before sourcing
export AB_BOOT_MODE=ultra
source astrabash.sh
```

---

## Shell Completions

The installer ships tab-completion for the `ab` CLI. Enable it once and every
command, flag, and target completes as you type:

```bash
# bash — add to ~/.bashrc, then restart your shell
echo 'source ~/.local/share/astrabash/completions/bash/ab.bash' >> ~/.bashrc

# zsh — add to ~/.zshrc (the fpath line must come BEFORE compinit)
echo 'fpath=(~/.local/share/astrabash/completions/zsh $fpath)' >> ~/.zshrc
echo 'autoload -Uz compinit && compinit' >> ~/.zshrc
```

What completes where:

| You type | You get |
|---|---|
| `ab <TAB>` | the full command set (build, doctor, outdated, …) |
| `ab inspect <TAB>` | real module ids read from `modules/*/manifest.sh` |
| `ab deps <TAB>` | the same module ids |
| `ab new <TAB>` | `module` / `plugin` |
| `ab list <TAB>` | `modules` / `plugins` / `caps` |
| `ab doctor <TAB>` | `--fix` |
| `ab outdated <TAB>` | `--json` |

The completion reads module ids out of the manifests without sourcing them,
and degrades silently to plain commands when no `modules/` tree is found — it
never prints errors into your interactive shell.

---

## Stay Updated and Healthy

Two CLI commands keep an installation current and clean:

```bash
ab outdated          # compare the local version against the latest release tag
ab doctor --fix      # diagnose the environment, then repair what is repairable
```

`ab outdated` prints the verdict (`up_to_date`, `update_available`, or
`ahead` — the normal state on a development checkout) and exits 0 whenever
the comparison was determined. If it cannot determine the remote state
(no git checkout, offline, no release tags), it exits 1 with the reason —
it never silently claims "up to date". Add `--json` for scripts and CI.

`ab doctor --fix` repairs what can be repaired safely: missing directories,
missing `generated/` assets (one `ab build`), missing executable bits, and
stale lock tombstones older than the runtime's own TTL. Anything it could
not fix is reported as an issue, and the exit code equals the number of
remaining issues (0 = healthy).

---

## What to Learn Next

Now that you know the basics:

1. **Tutorials** — [`docs/tutorials/`](../tutorials/) — step-by-step guides for real tasks
2. **Module catalog** — [`wiki/Module-System.md`](../../wiki/Module-System.md) — all 29+ modules
3. **Async tasks** — [`wiki/Task-Engine-Internals.md`](../../wiki/Task-Engine-Internals.md) — parallel execution in depth
4. **Cookbook** — [`wiki/Cookbook-DevOps.md`](../../wiki/Cookbook-DevOps.md) — production-ready recipes
5. **Performance** — [`wiki/Performance-Guide.md`](../../wiki/Performance-Guide.md) — making scripts fast
