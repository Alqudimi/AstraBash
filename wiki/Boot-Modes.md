# Boot Modes

> Complete guide to AstraBash's five boot modes — what each does internally, when to use it,
> how to configure it, and how to measure the performance difference.

---

## Table of Contents

- [Overview](#overview)
- [Mode Comparison Table](#mode-comparison-table)
- [Why Cloud Is Much Slower](#why-cloud-is-much-slower)
- [Mode Details](#mode-details)
  - [fast (default)](#fast-mode-default)
  - [ultra](#ultra-mode)
  - [minimal](#minimal-mode)
  - [scan](#scan-mode)
  - [preload](#preload-mode)
- [Decision Guide](#decision-guide)
- [Setting Boot Mode](#setting-boot-mode)
- [Profiling and Measuring](#profiling-and-measuring)
- [Generated Files Reference](#generated-files-reference)
- [Fallback Behavior](#fallback-behavior)

---

## Overview

The boot mode controls how AstraBash discovers modules during startup (Step 5 of the boot
sequence). The 14 runtime subsystems are always loaded regardless of mode — the mode only affects
module discovery (which modules are registered and how they are loaded).

All modes provide:
- All 14 runtime subsystem APIs (`ab::lock::*`, `ab::events::*`, `ab::cache::*`, etc.)
- `ab::import` function
- All `AB_*` environment variables
- Plugin activation (if `AB_PLUGINS_ENABLED=1`)

The modes differ in:
- Startup time
- Whether `ab::import` works immediately or requires per-module discovery
- Whether generated files are required

---

## Mode Comparison Table

| Mode | Bare Metal | GitHub Actions | AWS EC2 | Docker |
|---|---|---|---|---|
| `ultra` | ~5ms | ~80ms | ~120ms | ~60ms |
| `minimal` | ~10ms | ~100ms | ~150ms | ~80ms |
| `fast` | ~50ms | ~2,400ms | ~2,800ms | ~1,800ms |
| `scan` | ~80ms | ~2,900ms | ~3,200ms | ~2,200ms |
| `preload` | ~200ms | ~3,500ms | ~4,000ms | ~2,800ms |

| Mode | Subshells at boot | Requires generated/ | Always current? | Best for |
|---|---|---|---|---|
| `ultra` | 0 | Both files | After `ab build` | Production + CI (performance-critical) |
| `minimal` | 0 | Neither | Yes | 1-2 module scripts |
| `fast` | ~200–250 | `autoload.map` | After `ab generate` | Development (default) |
| `scan` | ~400+ | Neither | Always | Active module development |
| `preload` | ~250 + eager | `autoload.map` | After `ab generate` | Long-running services |

---

## Why Cloud Is Much Slower

The massive gap between bare metal (~50ms `fast`) and cloud (~2,400ms `fast`) is caused entirely
by **subshell spawn overhead**:

```
Bare metal:
  fork() + exec() overhead = ~1ms per $()
  200 subshells × 1ms = 200ms → measured ~50ms (many are no-ops)

Cloud VM (GitHub Actions, AWS EC2):
  fork() + exec() overhead = ~50ms per $()
  200 subshells × 50ms = 10,000ms (theoretical max)
  → measured ~2,400ms (many subshells optimized away)
```

Cloud VMs are slower for `fork()` because:
- Containerization layers (cgroup, namespace accounting) add overhead per fork
- Memory Copy-on-Write pages must be tracked per cgroup
- Shared-kernel hypervisors add scheduling overhead
- Memory overcommit means CoW page setup is slower

**Solution:** Use `ultra` or `minimal` mode in CI/cloud — they perform zero subshell spawns.

---

## Mode Details

### `fast` Mode (Default)

```bash
export AB_BOOT_MODE=fast   # or just omit — fast is the default
source astrabash.sh
```

**What it does:**

1. Reads `generated/autoload.map` — a pre-built file mapping each function to its module file:
   ```
   ab::str::trim=modules/str/str.sh
   ab::str::upper=modules/str/str.sh
   ab::log::info=modules/log/log.sh
   ab::task::run_async=modules/task/task.sh
   ```
2. Parses this file and builds the in-memory function→path lookup table
3. `ab::import` uses this table to find module files without filesystem scanning

**Performance bottleneck:** Parsing `autoload.map` requires ~200-250 line-reads, each involving
a subshell in some implementations. On cloud, this adds up to ~2,400ms.

**Requirements:** `generated/autoload.map` must exist. Run `bash bin/ab generate` after any
module changes.

**Fallback:** If `autoload.map` is missing, silently falls back to `scan` mode with a warning.

---

### `ultra` Mode

```bash
export AB_BOOT_MODE=ultra
source astrabash.sh
```

**What it does:**

1. Reads `generated/manifests.cache` in a single `while read` loop — zero subshells
2. Each line is parsed with bash parameter expansion (no external commands)
3. All module metadata (ID, version, deps, exports, path) is loaded from this one file
4. `ab::import` has full metadata immediately

**`manifests.cache` format** (8 pipe-separated fields per line):
```
str|1.0.0|String manipulation|1||ab::str::trim ab::str::upper|bash4 bash5 zsh|modules/str/str.sh
log|1.0.0|Structured logging|1|str|ab::log::info ab::log::debug ...|bash4 bash5 zsh|modules/log/log.sh
```

**Why zero subshells:** The parser uses only bash built-ins:
```bash
while IFS='|' read -r id version desc lazy deps exports compat path; do
  ab::registry::set_path "${id}" "${path}"
  # ... register all fields using compat assoc_set (no subshells)
done < "${CACHE_FILE}"
```

**Performance:** ~5ms on bare metal, ~80ms on cloud. The difference is 14 subsystem source
calls (~40ms each) and capability detection — not module discovery.

**Requirements:** Both `generated/autoload.map` AND `generated/manifests.cache`.
Run `bash bin/ab build` (or `bash bin/ab generate`) to produce both.

**Fallback:** If `manifests.cache` is missing, logs a warning and falls back to `fast` mode.
If `autoload.map` is also missing, falls back to `scan`.

---

### `minimal` Mode

```bash
export AB_BOOT_MODE=minimal
source astrabash.sh
```

**What it does:**

1. Loads only the 14 runtime subsystems — no module discovery at all
2. Sets `_AB_BOOT_MODE_MINIMAL=1`
3. Module registry starts empty

**When `ab::import` is called in minimal mode:**

```bash
ab::import str    # triggers on-demand discovery
  ↓
reads modules/str/manifest.sh (one file)
parses it
registers str in the registry
installs stubs for str exports
```

This is faster per-module than `scan` (reads one file not all), but adds latency per import.

**Best for:** Scripts that use only 1-2 modules. The on-demand manifest read per module
is negligible when you only import a few.

```bash
# Example: minimal mode ideal case
AB_BOOT_MODE=minimal bash -c '
  source astrabash.sh   # ~10ms bare metal, ~100ms cloud
  ab::import log        # ~5ms (read one manifest)
  ab::log::info "Hello, world!"
'
# Total: ~15ms bare metal, ~105ms cloud
# vs fast mode: ~50ms / ~2,400ms
```

**Requirements:** None. No generated files needed.

---

### `scan` Mode

```bash
export AB_BOOT_MODE=scan
source astrabash.sh
```

**What it does:**

1. Runs `find modules/ -name 'manifest.sh' -type f | sort`
2. Sources each `manifest.sh` file found
3. Registers all modules

**Why use it:** In `scan` mode, you never need to run `bash bin/ab generate`. Any new module
you add is immediately discoverable. Use this during active module development.

**Performance:** ~80ms bare metal, ~2,900ms cloud. Slower than `fast` because `find` spawns a
process and each manifest source adds overhead.

**Requirements:** None. No generated files needed.

**WARNING:** Do not use in production or CI where boot time matters. Use only during local
development when you are actively adding/modifying modules.

---

### `preload` Mode

```bash
export AB_BOOT_MODE=preload
source astrabash.sh
```

**What it does:**

1. Same as `fast` mode — reads `autoload.map`
2. After building the registry, iterates over all registered modules
3. For each module with `AB_MODULE_LAZY=0` (or if `AB_PRELOAD_ALL=1`): calls `ab::import`
   immediately during boot

**Why use it:** Long-running services that import many modules pay the import cost once at
startup instead of on first use (scattered latency spikes). Useful for daemon-style scripts.

```bash
# Preload mode: pay once at startup
AB_BOOT_MODE=preload source astrabash.sh   # ~200ms (loads all non-lazy modules)
# All subsequent ab::module::function() calls are instant (already loaded)
```

**vs `fast` mode:**
```bash
# fast mode: pay per first-call
AB_BOOT_MODE=fast source astrabash.sh     # ~50ms
ab::log::info "Starting"                  # first call: +5ms (sources log.sh)
ab::str::trim "${val}"                    # first call: +5ms (sources str.sh)
ab::task::run_async work                  # first call: +8ms (sources task.sh)
```

**Requirements:** `generated/autoload.map` (same as `fast` mode).

**`AB_PRELOAD_ALL=1`:** Forces preloading even of lazy (`AB_MODULE_LAZY=1`) modules.

---

## Decision Guide

```
Is this a production or CI environment?
  └── YES
      ├── Do I use only 1-2 modules?
      │   └── YES → AB_BOOT_MODE=minimal
      │
      └── Do I use 3+ modules?
          ├── Is it a long-running service (>60s execution)?
          │   └── YES → AB_BOOT_MODE=preload
          └── NO (short-lived script / CI job)
              ├── Are generated files committed/cached?
              │   ├── YES → AB_BOOT_MODE=ultra  ← fastest in CI
              │   └── NO  → AB_BOOT_MODE=fast   (will rebuild)

Is this development (actively changing modules)?
  └── YES → AB_BOOT_MODE=scan  (always current, no cache invalidation)

Default / interactive development?
  └── AB_BOOT_MODE=fast  (good balance)
```

---

## Setting Boot Mode

### Method 1: Environment Variable (Before Sourcing)

```bash
export AB_BOOT_MODE=ultra
source astrabash.sh
```

### Method 2: Inline

```bash
AB_BOOT_MODE=minimal source astrabash.sh
```

### Method 3: In Script Header

```bash
#!/usr/bin/env bash
set -euo pipefail

# Allow override from environment, default to ultra in production
AB_BOOT_MODE="${AB_BOOT_MODE:-ultra}"
export AB_BOOT_MODE

source "${AB_ROOT_DIR}/astrabash.sh"
```

### Method 4: CI Environment

```yaml
# GitHub Actions
env:
  AB_BOOT_MODE: ultra

# Or per-step:
- name: Run script
  run: bash scripts/my-script.sh
  env:
    AB_BOOT_MODE: ultra
```

---

## Profiling and Measuring

### Time Each Mode

```bash
# Time all modes side by side
for mode in ultra minimal fast scan preload; do
  elapsed=$(bash -c "
    START=\${EPOCHREALTIME}
    AB_BOOT_MODE=${mode} source ./astrabash.sh
    END=\${EPOCHREALTIME}
    echo \"\$(awk \"BEGIN{printf '%.0f', (\${END} - \${START}) * 1000}\")\"
  " 2>/dev/null)
  printf '%-10s %s ms\n' "${mode}" "${elapsed}"
done
```

### Built-in Profiler

```bash
# Enable profiler to see breakdown
AB_PROFILER_ENABLED=1 AB_BOOT_MODE=fast bash -c '
  source ./astrabash.sh
' 2>&1 | grep '\[profiler\]'
```

### Profile a Specific Script

```bash
bash bin/ab profile my-script.sh
```

---

## Generated Files Reference

### `generated/autoload.map`

Format: one `function=path` entry per line.

```
ab::str::trim=modules/str/str.sh
ab::str::upper=modules/str/str.sh
ab::log::info=modules/log/log.sh
ab::log::debug=modules/log/log.sh
ab::task::run_async=modules/task/task.sh
```

**Required by:** `fast`, `preload`, and `ultra` (as fallback)

**Regenerate:** `bash bin/ab generate`

### `generated/manifests.cache`

Format: 8 pipe-separated fields per line, one module per line.

```
str|1.0.0|String manipulation|1||ab::str::trim ab::str::upper ...|bash4 bash5 zsh|modules/str/str.sh
```

Fields: `id | version | description | lazy | deps | exports | compat | path`

**Required by:** `ultra` mode

**Regenerate:** `bash bin/ab generate` (generates both files)

### Committing Generated Files

```bash
# Commit for CI use (ultra mode in CI requires committed files)
git add generated/
git commit -m "build: regenerate autoload map and manifests cache"
```

---

## Fallback Behavior

| Mode | If file missing | Fallback |
|---|---|---|
| `ultra` | `manifests.cache` missing | Falls back to `fast` (with warning) |
| `ultra` | Both files missing | Falls back to `scan` (with warning) |
| `fast` | `autoload.map` missing | Falls back to `scan` (with warning) |
| `preload` | `autoload.map` missing | Falls back to `scan` (with warning) |
| `minimal` | — | No fallback needed |
| `scan` | — | No fallback needed |

Fallback warnings are printed to stderr:
```
[AstraBash] WARNING: autoload.map not found — falling back to scan mode
```

To suppress fallback warnings, set `AB_LOG_LEVEL=ERROR` before sourcing.
