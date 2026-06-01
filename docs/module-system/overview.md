# Module System Overview

The module system is the foundation of AstraBash's architecture. Every feature is a module. Modules are self-describing, independently loadable, and idempotent.

---

## Module Anatomy

Every module lives in its own directory with exactly two files:

```
modules/<name>/
  <name>.sh       ← implementation (functions)
  manifest.sh     ← metadata (id, version, exports, deps)
```

### The Implementation File

```bash
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: str — String manipulation utilities
# =============================================================================

# ── Load guard — MUST be first two executable lines ─────────────────────────
[[ -n "${_AB_MOD_STR_LOADED:-}" ]] && return 0
readonly _AB_MOD_STR_LOADED=1

# ── Internal state (use _AB_STR_ prefix) ─────────────────────────────────────
_AB_STR_VERSION="1.0.0"

# ── Public API (use ab::str:: prefix) ────────────────────────────────────────
ab::str::trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "${s}"
}

ab::str::upper() {
  local s="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    printf '%s' "${(U)s}"
  else
    printf '%s' "${s^^}"
  fi
}
```

### The Manifest File

```bash
#!/usr/bin/env bash
# Manifest: str — String manipulation utilities

AB_MODULE_ID="str"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="String manipulation: trim, upper, lower, replace, split, and more"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1                      # 1 = load on demand, 0 = load at boot
AB_MODULE_DEPS=()                     # no dependencies
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()                 # no external commands required
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("text" "utility" "core")
AB_MODULE_EXPORTS=(
  "ab::str::trim"
  "ab::str::upper"
  "ab::str::lower"
  "ab::str::length"
  "ab::str::contains"
  "ab::str::starts_with"
  "ab::str::ends_with"
  "ab::str::replace"
  "ab::str::split"
  "ab::str::repeat"
  "ab::str::pad_left"
  "ab::str::pad_right"
  "ab::str::strip_ansi"
)
```

---

## Loading Modules

### Basic Import

```bash
source astrabash.sh

ab::import str             # single module
ab::import log str math    # multiple modules in one call
ab::import task            # auto-imports task's deps (log, str)
```

### Import is Always Safe

```bash
ab::import str
ab::import str   # no-op — load guard prevents re-sourcing
ab::import str   # no-op — idempotent
```

### Require (Fatal on Missing)

```bash
ab::require task   # same as import, but exits with error if module not found
```

---

## Dependency Resolution

When you `ab::import task`, the system:

1. Reads `modules/task/manifest.sh`
2. Sees `AB_MODULE_DEPS=("log" "str")`
3. Resolves the full dependency graph: `log → str → task`
4. Topologically sorts them (Kahn's algorithm)
5. Sources each in the correct order

Dependencies are recursive — if `log` depends on something, that's resolved too. Circular dependencies are detected and cause a fatal error.

### Declaring Dependencies in Manifests

```bash
AB_MODULE_DEPS=("log" "str")          # always imported before this module
AB_MODULE_OPTIONAL_DEPS=("json")      # checked but NOT auto-imported
AB_MODULE_REQUIRES=("curl" "jq")      # external commands checked at import time
```

---

## The Load Guard

Every module's first two executable lines:

```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1
```

The `:-` suffix handles `set -u` (nounset mode) — without it, referencing an unset variable would be an error. This pattern is critical for correctness.

**Never remove the `:-` default expansion from the load guard check.**

---

## Module Registration

Modules are registered by:

1. **`fast`/`ultra` boot** — read from pre-built maps (`generated/autoload.map`, `generated/manifests.cache`)
2. **`scan` boot** — scanning all `modules/*/manifest.sh` files
3. **`ab::import`** — registers on-demand if not yet known

After adding a new module:
```bash
bash bin/ab generate   # rebuild maps for fast/ultra boot
```

---

## Module Catalog

### Text & Format

| Module | Description | Key Functions |
|---|---|---|
| `str` | String manipulation | `trim`, `upper`, `lower`, `replace`, `split`, `pad_*` |
| `fmt` | Terminal formatting | `align_*`, `table`, `banner`, `hr` |
| `format` | Human-readable formats | `bytes`, `duration_s`, `number`, `percent`, `truncate` |
| `template` | Mustache-style rendering | `render`, `escape_html`, `slug` |
| `color` | ANSI colors | `red`, `green`, `blue`, `bold`, `reset` |
| `ansi` | Raw ANSI sequences | `cursor_*`, `erase_*`, `style` |

### Data Structures

| Module | Description | Key Functions |
|---|---|---|
| `arr` | Array operations | `push`, `pop`, `get`, `each`, `map`, `filter`, `sort` |
| `math` | Integer arithmetic | `add`, `sub`, `mul`, `div`, `mod`, `max`, `min`, `abs` |
| `json` | JSON parsing/generation | `get`, `set`, `array`, `object`, `parse` |
| `store` | KV store with TTL | `set`, `get`, `has`, `delete`, `list`, `dump` |

### I/O & System

| Module | Description | Key Functions |
|---|---|---|
| `log` | Structured logging | `debug`, `info`, `success`, `warn`, `error`, `fatal` |
| `file` | File operations | `read`, `write`, `append`, `exists`, `size`, `watch` |
| `path` | Path manipulation | `join`, `dirname`, `basename`, `expand`, `relative` |
| `env` | Environment variables | `require`, `default`, `export_all`, `load_file` |
| `os` | OS detection | `is_linux`, `is_macos`, `is_ci`, `distro`, `arch` |

### Async & Concurrency

| Module | Description | Key Functions |
|---|---|---|
| `task` | Async task engine | `run_async`, `wait`, `status`, `output`, `run_parallel` |
| `mutex` | Named mutexes | `acquire`, `release`, `with`, `try_acquire`, `is_held` |
| `retry` | Retry with backoff | `run`, `with_timeout`, `exponential` |

### Developer Tools

| Module | Description | Key Functions |
|---|---|---|
| `assert` | Test assertions | `equals`, `contains`, `matches`, `exits_0` |
| `cli` | CLI argument parsing | `parse`, `flag`, `option`, `positional`, `usage` |
| `time` | Time and date | `now`, `format`, `elapsed`, `sleep_until`, `timestamp` |
| `crypto` | Hashing | `sha256`, `md5`, `base64_encode`, `base64_decode` |

### DevOps

| Module | Description | Key Functions |
|---|---|---|
| `http` | HTTP client | `get`, `post`, `put`, `delete`, `download` |
| `git` | Git operations | `status`, `branch`, `commit`, `tag`, `log` |
| `docker` | Docker operations | `build`, `run`, `push`, `images`, `containers` |
| `notify` | Desktop notifications | `send`, `info`, `warn`, `error`, `success` |
| `clipboard` | Clipboard access | `copy`, `paste`, `clear`, `copy_file` |

---

## Creating a New Module

See the [Module Development Guide](creating-modules.md) for the complete step-by-step guide.

Quick reference:

```bash
# 1. Create directory
mkdir -p modules/mymodule

# 2. Create implementation
cat > modules/mymodule/mymodule.sh << 'EOF'
#!/usr/bin/env bash
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMODULE_LOADED=1

ab::mymodule::hello() {
  printf 'Hello, %s!\n' "${1:-world}"
}
EOF

# 3. Create manifest
cat > modules/mymodule/manifest.sh << 'EOF'
AB_MODULE_ID="mymodule"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="My example module"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_EXPORTS=("ab::mymodule::hello")
EOF

# 4. Register
bash bin/ab generate

# 5. Test
bash -c 'source astrabash.sh; ab::import mymodule; ab::mymodule::hello'
```
