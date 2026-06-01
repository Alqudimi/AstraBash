# Boot Sequence

> A complete step-by-step trace of what happens when you `source astrabash.sh`, including
> annotated source code, timing data, and the decision points for each boot mode.

---

## Table of Contents

- [Boot Overview](#boot-overview)
- [Step 1 — Entry Guard](#step-1--entry-guard)
- [Step 2 — Environment Setup](#step-2--environment-setup)
- [Step 3 — Kernel Source](#step-3--kernel-source)
- [Step 4 — 14 Subsystems](#step-4--14-subsystems)
- [Step 5 — Module Discovery (Mode-Dependent)](#step-5--module-discovery-mode-dependent)
- [Step 6 — Capability Detection](#step-6--capability-detection)
- [Step 7 — Plugin Activation](#step-7--plugin-activation)
- [Step 8 — Boot Complete](#step-8--boot-complete)
- [Boot Mode Comparison](#boot-mode-comparison)
- [Timing Analysis](#timing-analysis)
- [Profiling the Boot Sequence](#profiling-the-boot-sequence)
- [Regenerating Boot Artifacts](#regenerating-boot-artifacts)
- [Boot Failure Diagnostics](#boot-failure-diagnostics)

---

## Boot Overview

```
source astrabash.sh
   │
   ├── [1] Entry guard check: _AB_LOADED already set? → return 0
   ├── [2] Environment: AB_VERSION, AB_ROOT_DIR, AB_SHELL, AB_BOOT_MODE
   │
   └── [3] source runtime/kernel.sh
       │
       ├── [4] Load 14 subsystems unconditionally (always, every mode):
       │   compat → registry → error → cache → profiler → events →
       │   signal → lock → context → capability → manifest → resolver →
       │   autoload → plugin
       │
       ├── [5] Module discovery (mode-dependent):
       │   ultra:   read manifests.cache (zero subshells)
       │   minimal: skip (no discovery; modules loaded on-demand)
       │   fast:    read autoload.map (default)
       │   scan:    find + parse all manifest.sh files
       │   preload: fast + eagerly source non-lazy modules
       │
       ├── [6] Capability detection (probe for jq, curl, etc.)
       │
       └── [7] Plugin activation (if AB_PLUGINS_ENABLED=1):
           discover → version check → import deps → activate each plugin
           │
           └── [8] events::emit BOOT_COMPLETE
```

**Wall-clock time (bare metal):**

| Mode | Time |
|---|---|
| `ultra` | ~5ms |
| `minimal` | ~10ms |
| `fast` | ~50ms |
| `scan` | ~80ms |
| `preload` | ~200ms |

**Wall-clock time (cloud / CI / Docker):**

| Mode | Time |
|---|---|
| `ultra` | ~80ms |
| `minimal` | ~100ms |
| `fast` | ~2,400ms |
| `scan` | ~2,900ms |
| `preload` | ~3,500ms |

The enormous gap between bare metal and cloud is caused by subshell spawn overhead:
~1ms per `$()` on bare metal vs ~50ms per `$()` on cloud VMs (containerization overhead).
`ultra` and `minimal` modes eliminate subshells from the critical path.

---

## Step 1 — Entry Guard

**File:** `astrabash.sh`, first executable lines

```bash
# Guard against double-sourcing
[[ -n "${_AB_LOADED:-}" ]] && return 0
readonly _AB_LOADED=1
```

**What it does:** If `astrabash.sh` has already been sourced in this shell process, the
variable `_AB_LOADED` will be set to `1`. The guard detects this and returns immediately,
preserving all existing state (loaded modules, registered events, active plugins).

**Why `:-` matters:** `set -u` (nounset) would cause `${_AB_LOADED}` to error when unset.
The `:-` expansion provides an empty string default, making the check safe in strict mode.

**Why `return 0`, not `exit 0`:** `exit` would terminate the sourcing shell. `return` exits only
the sourced script, returning to the caller.

---

## Step 2 — Environment Setup

**File:** `astrabash.sh`

```bash
# Version (never override)
export AB_VERSION="2.3.0"

# Root directory: auto-detect from script location, or use pre-set value
if [[ -z "${AB_ROOT_DIR:-}" ]]; then
  # Bash: BASH_SOURCE[0] is the path to the sourced file
  # Zsh:  $0 when sourced
  if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  else
    AB_ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
  fi
  export AB_ROOT_DIR
fi

# Boot mode: user may pre-set AB_BOOT_MODE before sourcing
export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"

# Plugin system: on by default
export AB_PLUGINS_ENABLED="${AB_PLUGINS_ENABLED:-1}"

# Log level: INFO by default (DEBUG, INFO, WARN, ERROR, SILENT)
export AB_LOG_LEVEL="${AB_LOG_LEVEL:-INFO}"

# Shell detection
if [[ -n "${ZSH_VERSION:-}" ]]; then
  export AB_SHELL="zsh"
  export AB_SHELL_VERSION="${ZSH_VERSION}"
elif [[ -n "${BASH_VERSION:-}" ]]; then
  export AB_SHELL="bash"
  export AB_SHELL_VERSION="${BASH_VERSION}"
else
  export AB_SHELL="unknown"
  export AB_SHELL_VERSION="unknown"
fi
```

**`AB_ROOT_DIR` auto-detection:** This is what allows AstraBash to be installed anywhere —
`~/.local/share/astrabash/`, `/opt/astrabash/`, or a project-local `./vendor/astrabash/` — and
always find its own modules and runtime files. If you pre-set `AB_ROOT_DIR` before sourcing, that
value is used instead.

**`AB_BOOT_MODE` override pattern:**

```bash
# Use before sourcing to change boot behavior
export AB_BOOT_MODE=ultra   # fastest cold boot
source astrabash.sh
```

---

## Step 3 — Kernel Source

**File:** `astrabash.sh`

```bash
source "${AB_ROOT_DIR}/runtime/kernel.sh"
```

`kernel.sh` is responsible for everything from here forward. It never returns non-zero unless
something fundamentally broken with the installation is detected.

---

## Step 4 — 14 Subsystems

**File:** `runtime/kernel.sh`

All 14 subsystems are sourced unconditionally, in every boot mode. The boot mode only affects
Step 5 (module discovery). These subsystems are always available after Step 4 completes.

```bash
# ── Source order matters: each depends on those before it ─────────────────
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/compat.sh"     # 4.1
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/registry.sh"   # 4.2
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/error.sh"      # 4.3
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/cache.sh"      # 4.4
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/profiler.sh"   # 4.5
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/events.sh"     # 4.6
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/signal.sh"     # 4.7
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/lock.sh"       # 4.8
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/context.sh"    # 4.9
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/capability.sh" # 4.10
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/manifest.sh"   # 4.11
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/resolver.sh"   # 4.12
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/autoload.sh"   # 4.13
ab::_kernel::_source "${AB_ROOT_DIR}/runtime/plugin.sh"     # 4.14
```

`ab::_kernel::_source` wraps `source` with:
1. Profiler timing (if enabled)
2. Error detection and meaningful diagnostics
3. Load guard check (prevents double-sourcing kernel files)

**After this step, always available without any `ab::import`:**

```bash
ab::compat::*          # cross-shell abstractions
ab::registry::*        # module registry API
ab::error::*           # error handling
ab::cache::*           # L1/L2 cache
ab::profiler::*        # instrumentation
ab::events::*          # event bus
ab::signal::*          # signal traps
ab::lock::*            # file-based mutex
ab::context::*         # call-stack storage
ab::capability::*      # feature detection
ab::manifest::*        # manifest parser
ab::resolver::*        # dependency graph
ab::autoload::*        # lazy loader
ab::plugin::*          # plugin lifecycle
ab::import             # the module importer function
ab::require            # import or exit
```

---

## Step 5 — Module Discovery (Mode-Dependent)

**File:** `runtime/kernel.sh` — after subsystem loading

This is the step that differs between boot modes. Its purpose: populate the registry so that
`ab::import` knows which modules exist and what functions they export.

### `ultra` mode

```bash
# Read pre-built manifests.cache — zero subshells, zero find(1) calls
if [[ -f "${AB_ROOT_DIR}/generated/manifests.cache" ]]; then
  ab::manifest::load_cache "${AB_ROOT_DIR}/generated/manifests.cache"
else
  ab::_kernel::_warn "manifests.cache not found, falling back to fast mode"
  ab::autoload::load_map "${AB_ROOT_DIR}/generated/autoload.map"
fi
```

**`manifests.cache` format** (pipe-separated, 8 fields per line):
```
str|1.0.0|String manipulation|1||ab::str::trim ab::str::upper ...|bash4 bash5 zsh|modules/str/str.sh
log|1.0.0|Structured logging|1|str|ab::log::info ab::log::error ...|bash4 bash5 zsh|modules/log/log.sh
task|1.0.0|Async task engine|1|log str|ab::task::run_async ...|bash4 bash5 zsh|modules/task/task.sh
```

This single file read populates the entire registry. Zero subshells. Zero `find` calls. Zero
manifest parsing. Fastest possible cold boot.

### `minimal` mode

```bash
# No module discovery at all
# Modules are discovered on-demand when ab::import is first called
# Registry starts empty; falls back to scan mode per-module on ab::import
_AB_BOOT_MODE_MINIMAL=1
```

The kernel is fully booted (14 subsystems available), but no module is registered until you
explicitly `ab::import` it. At import time, AstraBash reads only that module's manifest.

Best for: scripts that use only 1-2 modules and need the fastest possible startup time.

### `fast` mode (default)

```bash
# Read pre-built autoload.map — O(1) lookup for any function
if [[ -f "${AB_ROOT_DIR}/generated/autoload.map" ]]; then
  ab::autoload::load_map "${AB_ROOT_DIR}/generated/autoload.map"
else
  ab::_kernel::_warn "autoload.map not found, falling back to scan mode"
  ab::manifest::scan_all
fi
```

**`autoload.map` format** (one entry per line):
```
ab::str::trim=modules/str/str.sh
ab::str::upper=modules/str/str.sh
ab::log::info=modules/log/log.sh
ab::task::run_async=modules/task/task.sh
```

Parsing this file is fast (read + split) but spawns subshells for each parsed line on older
systems. On cloud VMs this adds up to ~2.4s for ~200 entries at 50ms/subshell.

### `scan` mode

```bash
# Re-scan all module directories — always current, never stale
while IFS= read -r manifest_file; do
  ab::manifest::load "${manifest_file}"
done < <(find "${AB_ROOT_DIR}/modules" -name 'manifest.sh' -type f | sort)
```

Use in development when you are actively adding or modifying modules. Do not use in production
or CI — it is the slowest mode.

### `preload` mode

```bash
# fast mode + eagerly source all non-lazy modules
ab::autoload::load_map "${AB_ROOT_DIR}/generated/autoload.map"

while IFS= read -r mod_id; do
  if [[ "$(ab::manifest::get_lazy "${mod_id}")" == "0" ]]; then
    ab::import "${mod_id}"
  fi
done < <(ab::registry::list_modules)
```

Best for: long-running scripts that import many modules — pay the import cost once at startup
instead of on first use. Not recommended for short utility scripts.

---

## Step 6 — Capability Detection

**File:** `runtime/capability.sh`, called from `kernel.sh`

```bash
ab::capability::detect_all
```

Probes for optional external tools that modules may use. Each capability is detected once and
cached in `_AB_CAP_*` variables:

| Variable | What it stores |
|---|---|
| `_AB_CAP_JSON` | Backend: `jq`, `python3`, or `pure_bash` |
| `_AB_CAP_HTTP` | Backend: `curl` or `wget` |
| `_AB_CAP_HASH_SHA256` | Backend: `sha256sum`, `shasum`, or `openssl` |
| `_AB_CAP_HASH_MD5` | Backend: `md5sum`, `md5`, or `openssl` |
| `_AB_CAP_NOTIFY` | Backend: `notify-send`, `osascript`, `kdialog`, or `none` |
| `_AB_CAP_CLIPBOARD` | Backend: `pbcopy`, `wl-copy`, `xclip`, `xsel`, or `none` |
| `_AB_CAP_BASE64` | Backend: `base64` or `openssl` |

Detection uses `command -v tool 2>/dev/null` which is fast (built-in in Bash/Zsh) and does not
spawn external processes.

---

## Step 7 — Plugin Activation

**File:** `runtime/plugin.sh`, called from `kernel.sh`

Only runs when `AB_PLUGINS_ENABLED=1` (default). Plugins in `plugins/*/` are activated in
alphabetical order by directory name.

```
For each plugins/<name>/ directory:
  │
  ├── Skip if AB_PLUGINS_ENABLED=0
  ├── Skip if AB_PLUGIN_<NAME_UPPER>_ENABLED=0 (individual disable)
  │
  ├── source plugins/<name>/plugin.manifest
  ├── Validate required fields (AB_PLUGIN_ID, AB_PLUGIN_VERSION, etc.)
  ├── Check: AB_VERSION >= AB_PLUGIN_MIN_RUNTIME (semver comparison)
  │     └── if too old: log warning, skip plugin
  │
  ├── For each dep in AB_PLUGIN_DEPS[@]:
  │     ab::import "${dep}"
  │
  ├── source plugins/<name>/plugin.sh
  ├── call ab::plugin::<name>::on_activate
  └── ab::events::emit "PLUGIN_ACTIVATED" "<name>"
```

**Disabling plugins:**

```bash
# Disable all plugins
export AB_PLUGINS_ENABLED=0

# Disable one plugin (uppercase, hyphens → underscores)
export AB_PLUGIN_AUDIT_ENABLED=0         # disables "audit" plugin
export AB_PLUGIN_MY_PLUGIN_ENABLED=0     # disables "my-plugin" plugin
```

---

## Step 8 — Boot Complete

**File:** `runtime/kernel.sh`, final lines

```bash
ab::events::emit "BOOT_COMPLETE"
```

All `BOOT_COMPLETE` handlers are called synchronously before `source astrabash.sh` returns to
the user's script. After this point, the runtime is fully initialized.

**What is available after boot completes:**

- All 14 runtime subsystem APIs
- All module stubs (for the loaded boot mode)
- All registered capabilities
- All active plugins
- `ab::import` and `ab::require`
- All `AB_*` environment variables

---

## Boot Mode Comparison

| Feature | `ultra` | `minimal` | `fast` | `scan` | `preload` |
|---|---|---|---|---|---|
| Bare metal time | ~5ms | ~10ms | ~50ms | ~80ms | ~200ms |
| Cloud/CI time | ~80ms | ~100ms | ~2,400ms | ~2,900ms | ~3,500ms |
| Subshells at boot | 0 | 0 | ~200 | ~400+ | ~200 |
| Module discovery | From cache | None (on-demand) | From map | Filesystem scan | From map |
| Requires generated/ | Yes (both files) | No | Yes (autoload.map) | No | Yes (autoload.map) |
| Always current? | After `ab build` | Yes | After `ab generate` | Yes | After `ab generate` |
| Best for | Production | 1-2 module scripts | Default | Development | Long-running scripts |

### Decision Guide

```
Am I in development? (actively adding/changing modules)
└── Yes → AB_BOOT_MODE=scan

Am I in production or CI?
└── Yes → Do I use ≤ 2 modules?
    ├── Yes → AB_BOOT_MODE=minimal
    └── No → Is cloud/CI speed critical?
        ├── Yes → AB_BOOT_MODE=ultra (requires generated files)
        └── No → AB_BOOT_MODE=fast (default)
```

---

## Timing Analysis

### Where Does Boot Time Go?

For `fast` mode on cloud (total ~2,400ms):

| Phase | Time | What happens |
|---|---|---|
| 14 subsystem sources | ~40ms | Bash `source` for each of 14 small files |
| autoload.map parse | ~2,300ms | ~200 subshells × 50ms/subshell (reading each map line) |
| Capability detection | ~20ms | `command -v` for each tool |
| Plugin activation | ~0ms | No plugins by default |
| **Total** | **~2,360ms** | |

For `ultra` mode on cloud (total ~80ms):

| Phase | Time | What happens |
|---|---|---|
| 14 subsystem sources | ~40ms | Same as fast |
| manifests.cache read | ~5ms | Single `while read` loop, zero subshells |
| Capability detection | ~20ms | Same as fast |
| **Total** | **~65ms** | |

### Why the 50ms/subshell on Cloud?

Cloud VMs (AWS EC2, GCP Compute, GitHub Actions, Docker containers) have:
- Higher process spawn overhead due to containerization layers
- Slower `fork(2)` due to shared kernel and cgroup overhead
- Memory overcommit affecting CoW page setup

Each `$()` in bash calls `fork()` + `exec()` (or just `fork()` for built-ins). On cloud, this
pair costs ~50ms vs ~1ms on bare metal.

---

## Profiling the Boot Sequence

### Built-in Profiler

```bash
# Enable boot profiler before sourcing
AB_PROFILER_ENABLED=1 source astrabash.sh

# The profiler prints a timing report to stderr after boot completes:
# [profiler] Boot phases:
#   compat.sh:      3.2ms
#   registry.sh:    2.1ms
#   error.sh:       1.8ms
#   ...
#   autoload:       2340.5ms  ← the cloud bottleneck
#   capability:     18.2ms
#   plugins:        0.0ms
#   TOTAL:          2374.6ms
```

### Manual Timing

```bash
# Time each boot mode
time bash -c 'export AB_BOOT_MODE=ultra;   source ./astrabash.sh; echo ok' 2>/dev/null
time bash -c 'export AB_BOOT_MODE=minimal; source ./astrabash.sh; echo ok' 2>/dev/null
time bash -c 'export AB_BOOT_MODE=fast;    source ./astrabash.sh; echo ok' 2>/dev/null

# Time a specific module import
time bash -c 'source ./astrabash.sh; ab::import task; echo ok' 2>/dev/null
```

### CLI Profiler

```bash
# Profile a complete script
bash bin/ab profile my-script.sh

# Profile with extra verbosity
AB_PROFILER_ENABLED=1 bash bin/ab profile my-script.sh 2>&1 | grep -E '^\[profiler\]'
```

---

## Regenerating Boot Artifacts

After any change to module manifests or adding new modules:

```bash
# Fast regeneration (no validation)
bash bin/ab generate

# Full regeneration with validation
bash bin/ab build

# Verify the generated files
wc -l generated/autoload.map        # should be ≥ 200 lines for 29+ modules
wc -l generated/manifests.cache     # should be ≥ 29 lines (one per module)
head -5 generated/autoload.map      # spot-check format: func=path
head -3 generated/manifests.cache   # spot-check format: 8 pipe-separated fields
```

---

## Boot Failure Diagnostics

If AstraBash fails to boot, the error will indicate which step failed.

### Missing `astrabash.sh`

```
bash: source: ./astrabash.sh: file not found
```
**Fix:** Verify `AB_ROOT_DIR` points to the correct directory.

### Missing Runtime Files

```
[AstraBash] FATAL: Cannot find runtime/compat.sh
```
**Fix:** The installation is incomplete. Re-run `bash install.sh`.

### Version Mismatch (Plugin)

```
[plugin:myplugin] WARNING: requires AstraBash >= 3.0.0, current 2.3.0 — skipped
```
**Fix:** Update AstraBash or downgrade the plugin.

### Missing Generated Files (fast/ultra mode)

```
[AstraBash] WARNING: autoload.map not found — falling back to scan mode
```
**Fix:** Run `bash bin/ab generate` to rebuild the map.

### Full Diagnostic Check

```bash
bash bin/ab doctor      # 160+ checks covering installation, runtime, generated files
bash bin/ab health      # quick health check with pass/fail summary
```
