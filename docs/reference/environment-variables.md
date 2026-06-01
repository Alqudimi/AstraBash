# Environment Variables Reference

Complete reference for all AstraBash environment variables.

---

## Core Runtime Variables

### `AB_VERSION`

**Type:** String (read-only after boot)  
**Set by:** `astrabash.sh` at boot  
**Example:** `2.3.0`

The current AstraBash version. Read-only — do not set.

```bash
echo "AstraBash version: ${AB_VERSION}"
```

---

### `AB_ROOT_DIR`

**Type:** Path  
**Default:** Auto-detected from `astrabash.sh` location  
**Configurable:** Yes — set before sourcing

The path to the AstraBash installation directory. Contains `runtime/`, `modules/`, `plugins/`, `generated/`.

```bash
# In scripts, always set explicitly
export AB_ROOT_DIR="/opt/astrabash"
source "${AB_ROOT_DIR}/astrabash.sh"
```

If not set, AstraBash auto-detects from the location of `astrabash.sh`. Auto-detection works for sourced scripts but may fail in some edge cases (function-based sourcing, eval contexts).

---

### `AB_SHELL`

**Type:** String (read-only after boot)  
**Values:** `bash` or `zsh`  
**Set by:** `astrabash.sh` at boot

The detected shell type. Used by the compat layer to select shell-specific code paths.

```bash
if [[ "${AB_SHELL}" == "zsh" ]]; then
  # Zsh-specific code
fi
```

---

### `AB_BOOT_MODE`

**Type:** String  
**Default:** `fast`  
**Values:** `fast`, `minimal`, `scan`, `preload`, `ultra`  
**Set before:** `source astrabash.sh`

Controls how modules are discovered at boot:

| Value | Cost | Behavior |
|---|---|---|
| `fast` | Low | Read from `generated/autoload.map` — lazy |
| `minimal` | Lowest | Kernel only — no module discovery |
| `scan` | Medium | Re-scan all `manifest.sh` files |
| `preload` | High | `fast` + eagerly source all non-lazy modules |
| `ultra` | Lowest | Read from `generated/manifests.cache` — zero subshells |

```bash
AB_BOOT_MODE=minimal source astrabash.sh   # fastest possible boot
AB_BOOT_MODE=fast source astrabash.sh      # lazy, balanced (default)
AB_BOOT_MODE=scan source astrabash.sh      # use after adding modules
```

---

### `AB_PLUGINS_ENABLED`

**Type:** Integer (0 or 1)  
**Default:** `1`  
**Set before:** `source astrabash.sh`

Enable or disable plugin loading at boot:

```bash
AB_PLUGINS_ENABLED=0 source astrabash.sh   # no plugins (recommended in CI/tests)
AB_PLUGINS_ENABLED=1 source astrabash.sh   # all plugins (default)
```

**Always set `AB_PLUGINS_ENABLED=0` in test files.**

---

### `AB_PLUGIN_<NAME>_ENABLED`

**Type:** Integer (0 or 1)  
**Default:** `1` (if `AB_PLUGINS_ENABLED=1`)  
**Set before:** `source astrabash.sh`

Disable a specific plugin while keeping others active:

```bash
AB_PLUGINS_ENABLED=1
AB_PLUGIN_MYPLUGIN_ENABLED=0  # disable myplugin specifically
source astrabash.sh
```

The `<NAME>` is the uppercase plugin ID (e.g., `MYPLUGIN` for `plugins/myplugin/`).

---

## Logging Variables

### `AB_LOG_LEVEL`

**Type:** String  
**Default:** `info`  
**Values:** `debug`, `info`, `warn`, `error`, `fatal`  
**Configurable:** Yes — set before or after sourcing

Minimum severity level to output:

```bash
export AB_LOG_LEVEL=debug    # all messages
export AB_LOG_LEVEL=info     # info and above (default)
export AB_LOG_LEVEL=warn     # only warnings, errors, fatal
export AB_LOG_LEVEL=error    # only errors and fatal
export AB_LOG_LEVEL=fatal    # only fatal messages

# Change at runtime
ab::log::set_level debug
```

---

### `AB_LOG_FILE`

**Type:** Path  
**Default:** (none — stdout/stderr only)  
**Configurable:** Yes

Write log messages to a file in addition to stdout/stderr:

```bash
export AB_LOG_FILE="/var/log/myapp.log"
ab::log::info "This goes to file AND stderr"
```

The directory must exist and be writable.

---

### `AB_LOG_NO_COLOR`

**Type:** Integer (0 or 1)  
**Default:** `0`  
**Configurable:** Yes

Disable ANSI color in log output:

```bash
export AB_LOG_NO_COLOR=1   # use in CI, log parsers
```

Also disables color when output is not a TTY (auto-detected).

---

### `AB_LOG_TIMESTAMPS`

**Type:** Integer (0 or 1)  
**Default:** `0`  
**Configurable:** Yes

Prepend ISO 8601 timestamps to log messages:

```bash
export AB_LOG_TIMESTAMPS=1
ab::log::info "Message"
# → [2024-01-15T10:30:00+00:00] INFO  Message
```

---

## Lock Variables

### `AB_LOCK_DIR`

**Type:** Path  
**Default:** `/tmp/astrabash.locks`  
**Must be exported:** Yes (for cross-process use)

Directory where lock files are created:

```bash
# Default
export AB_LOCK_DIR="/tmp/astrabash.locks"

# Per-application isolation
export AB_LOCK_DIR="/var/run/myapp/locks"
mkdir -p "${AB_LOCK_DIR}"
chmod 700 "${AB_LOCK_DIR}"
```

**Critical:** Never include `$$` in this path — each process would get a different directory and the mutex would silently break.

---

### `AB_LOCK_POLL`

**Type:** Float (seconds)  
**Default:** `0.1`

Default polling interval for the lock acquisition loop:

```bash
export AB_LOCK_POLL=0.5   # poll every 500ms (less CPU for long waits)
```

---

## Mutex Variables

### `AB_MUTEX_DIR`

**Type:** Path  
**Default:** `/tmp/astrabash.mutex`  
**Must be exported:** Yes

Directory for `mutex` module lock files. Same semantics as `AB_LOCK_DIR` but for the higher-level mutex module:

```bash
export AB_MUTEX_DIR="/var/run/myapp/mutex"
```

---

## Task Variables

### `_AB_TASK_LAST_ID`

**Type:** String (internal convention)  
**Set by:** `ab::task::run_async`

Stores the task ID of the most recently started async task:

```bash
ab::task::run_async sleep 5
TID="${_AB_TASK_LAST_ID}"   # always read this way — never use $()
```

Do not set this variable manually.

---

### `AB_TASK_MAX_JOBS`

**Type:** Integer  
**Default:** `4`

Default concurrency limit for `run_parallel`:

```bash
export AB_TASK_MAX_JOBS=8   # allow 8 concurrent jobs
```

---

## Profiler Variables

### `AB_PROFILER_ENABLED`

**Type:** Integer (0 or 1)  
**Default:** `0`

Enable the boot profiler:

```bash
AB_PROFILER_ENABLED=1 bash my-script.sh   # profile one run
export AB_PROFILER_ENABLED=1               # profile all runs in session
```

Profiler output goes to stderr and includes per-module load times and a top-N slowest report.

---

## Store Variables

### `AB_STORE_DIR`

**Type:** Path  
**Default:** `~/.local/share/astrabash/store`

Directory for persistent key-value store files:

```bash
export AB_STORE_DIR="/var/lib/myapp/store"
mkdir -p "${AB_STORE_DIR}"
```

---

## Cache Variables

### `AB_CACHE_L2_DIR`

**Type:** Path  
**Default:** `~/.cache/astrabash`

Directory for L2 (filesystem) cache entries:

```bash
export AB_CACHE_L2_DIR="/tmp/myapp.cache"
```

---

## Variable Quick Reference

| Variable | Default | Set Before Boot? | Notes |
|---|---|---|---|
| `AB_VERSION` | (set at boot) | ❌ read-only | Never set manually |
| `AB_ROOT_DIR` | auto-detected | ✅ | Set in scripts for reliability |
| `AB_SHELL` | (set at boot) | ❌ read-only | |
| `AB_BOOT_MODE` | `fast` | ✅ must | `fast\|minimal\|scan\|preload\|ultra` |
| `AB_PLUGINS_ENABLED` | `1` | ✅ must | Set `0` in tests |
| `AB_PLUGIN_<NAME>_ENABLED` | `1` | ✅ must | Per-plugin disable |
| `AB_LOG_LEVEL` | `info` | ✅ can | Can also call `ab::log::set_level` |
| `AB_LOG_FILE` | (none) | ✅ can | |
| `AB_LOG_NO_COLOR` | `0` | ✅ can | Set `1` in CI |
| `AB_LOG_TIMESTAMPS` | `0` | ✅ can | |
| `AB_LOCK_DIR` | `/tmp/astrabash.locks` | ✅ export | Must be exported |
| `AB_LOCK_POLL` | `0.1` | ✅ can | |
| `AB_MUTEX_DIR` | `/tmp/astrabash.mutex` | ✅ export | Must be exported |
| `_AB_TASK_LAST_ID` | (set by run_async) | ❌ read-only | Read after `run_async` |
| `AB_TASK_MAX_JOBS` | `4` | ✅ can | |
| `AB_PROFILER_ENABLED` | `0` | ✅ can | |
| `AB_STORE_DIR` | `~/.local/share/astrabash/store` | ✅ can | |
| `AB_CACHE_L2_DIR` | `~/.cache/astrabash` | ✅ can | |
