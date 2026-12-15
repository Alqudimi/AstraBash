# Migration Guide

> How to migrate to AstraBash from plain Bash, upgrade between versions, and update
> scripts when APIs change.

---

## Table of Contents

- [Migrating from Plain Bash](#migrating-from-plain-bash)
- [v2.2.0 → v2.3.0 Upgrade Guide](#v220--v230-upgrade-guide)
- [v2.1.0 → v2.2.0 Upgrade Guide](#v210--v220-upgrade-guide)
- [v2.0.0 → v2.1.0 Upgrade Guide](#v200--v210-upgrade-guide)
- [Compatibility Matrix](#compatibility-matrix)
- [Incremental Migration Strategy](#incremental-migration-strategy)

---

## Migrating from Plain Bash

### Why Migrate?

Plain Bash scripts accumulate these problems over time:

| Problem | Plain Bash | AstraBash solution |
|---|---|---|
| Copy-paste utility functions | Re-implement `trim`, `upper`, `log` everywhere | `ab::import str log` |
| Name collisions from `source` | Globals clobber each other | `ab::str::*` namespaced functions |
| Background jobs | Fragile `&` + PID tracking + wait | `ab::task::run_async` + `_AB_TASK_LAST_ID` |
| Safe concurrency | `flock` (Linux-only), touch-file races | `ab::lock::acquire` (atomic `mkdir(2)`) |
| State persistence | `/tmp` files, no expiry | `ab::store::set key val 3600` |
| Error handling | Silently ignored `|| true` everywhere | `ab::error::throw`, ERR trap, events |
| CLI parsing | Manual `getopts` with edge cases | `ab::cli::parse` |
| Testing | No structure | `_t_ok`, `_t_eq`, `ab::assert::*` |
| Logging | `echo "INFO: ..."` or `logger` | `ab::log::info` (level/color/file/timestamp) |
| Retries | Manual `for` loops with `sleep` | `ab::retry::run --exponential --max-delay 30` |

### Migration Patterns

#### Pattern 1: Replace Utility Functions

```bash
# ── Before: custom utility functions at top of every script ──────────────────
trim_whitespace() {
  local s="${1#"${1%%[![:space:]]*}"}"
  echo "${s%"${s##*[![:space:]]}"}"
}
to_upper() { echo "${1}" | tr '[:lower:]' '[:upper:]'; }
contains() { [[ "${1}" == *"${2}"* ]]; }

name="$(trim_whitespace "  hello  ")"
upper="$(to_upper "${name}")"

# ── After: import str module ──────────────────────────────────────────────────
ab::import str

name="$(ab::str::trim "  hello  ")"
upper="$(ab::str::upper "${name}")"
```

#### Pattern 2: Replace Background Jobs

```bash
# ── Before: fragile parallel execution ───────────────────────────────────────
fetch_data "server1" &
PID1=$!
fetch_data "server2" &
PID2=$!
wait "${PID1}" "${PID2}"
# Problems: can't get output, can't get exit codes, PID reuse

# ── After: task module ────────────────────────────────────────────────────────
ab::import task
ab::task::run_async fetch_data "server1"; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async fetch_data "server2"; T2="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}" 30
ab::task::wait "${T2}" 30
echo "Server 1: $(ab::task::output "${T1}")"
echo "Server 2: $(ab::task::output "${T2}")"
```

**Critical:** Never use `$()` with `run_async`. The command substitution creates a subshell
that waits for background jobs to finish, blocking execution. Always use `_AB_TASK_LAST_ID`:

```bash
# ❌ Blocks for the full duration of the task
TID="$(ab::task::run_async slow_function)"

# ✅ Returns in ~2ms
ab::task::run_async slow_function
TID="${_AB_TASK_LAST_ID}"
```

#### Pattern 3: Replace Lock Files

```bash
# ── Before: touch-file locking (has a race window) ───────────────────────────
LOCKFILE="/tmp/myapp.lock"
if [[ -f "${LOCKFILE}" ]]; then
  echo "Another instance running"
  exit 1
fi
touch "${LOCKFILE}"
trap "rm -f '${LOCKFILE}'" EXIT
do_exclusive_work
rm -f "${LOCKFILE}"
# Problem: race between check and creation; no stale lock recovery

# ── After: atomic mkdir lock ─────────────────────────────────────────────────
# RAII — lock released even if work fails
ab::lock::with_timeout 30 "myapp_exclusive" do_exclusive_work

# Or with explicit acquire/release:
ab::lock::acquire "myapp_exclusive" 30
ab::signal::on EXIT 'ab::lock::release "myapp_exclusive"'
do_exclusive_work
```

#### Pattern 4: Replace Logging

```bash
# ── Before: manual log with echo/printf ──────────────────────────────────────
LOG_FILE="/var/log/deploy.log"
log_info()    { echo "[$(date)] INFO:  $*" | tee -a "${LOG_FILE}"; }
log_error()   { echo "[$(date)] ERROR: $*" | tee -a "${LOG_FILE}" >&2; }
log_success() { echo "[$(date)] OK:    $*" | tee -a "${LOG_FILE}"; }

log_info "Starting deployment"
log_error "Connection refused"

# ── After: structured log module ─────────────────────────────────────────────
ab::import log
ab::log::set_file "/var/log/deploy.log"   # auto-tee to file + stdout
ab::log::set_level INFO                    # or DEBUG/WARN/ERROR

ab::log::info    "Starting deployment"
ab::log::error   "Connection refused"
ab::log::success "Deploy complete"
ab::log::section "Deployment Phase 2"     # visual separator
```

#### Pattern 5: Replace `getopts`

```bash
# ── Before: manual getopts ────────────────────────────────────────────────────
VERBOSE=0
OUTPUT=""
while getopts ":v:o:h" opt; do
  case "${opt}" in
    v) VERBOSE="${OPTARG}" ;;
    o) OUTPUT="${OPTARG}" ;;
    h) echo "Usage: script [-v level] [-o file]"; exit 0 ;;
    :) echo "Option -${OPTARG} requires an argument"; exit 1 ;;
    ?) echo "Unknown option: -${OPTARG}"; exit 1 ;;
  esac
done
shift $(( OPTIND - 1 ))
# Problems: no long options, no --help generation, no validation

# ── After: cli module ─────────────────────────────────────────────────────────
ab::import cli
ab::cli::name "my-script"
ab::cli::description "Process data files"
ab::cli::flag   "--verbose|-v"  "Enable verbose output"
ab::cli::option "--output|-o"   "Output file path" "FILE"
ab::cli::option "--format|-f"   "Output format (json|csv)" "FORMAT" "json"
ab::cli::parse "$@"

VERBOSE="$(ab::cli::flag_set "--verbose" && echo 1 || echo 0)"
OUTPUT="$(ab::cli::get "--output" "")"  # default empty
FORMAT="$(ab::cli::get "--format" "json")"

# Auto-generated --help:
# Usage: my-script [OPTIONS]
# Process data files
#
# Options:
#   --verbose, -v       Enable verbose output
#   --output, -o FILE   Output file path
#   --format, -f FORMAT Output format (json|csv) (default: json)
#   --help, -h          Show this help
```

#### Pattern 6: Replace Manual Retries

```bash
# ── Before: manual retry with sleep ──────────────────────────────────────────
MAX_RETRIES=5
attempt=0
while [[ "${attempt}" -lt "${MAX_RETRIES}" ]]; do
  if curl -sf "https://api.example.com/health"; then
    echo "OK"
    break
  fi
  attempt=$(( attempt + 1 ))
  sleep $(( 2 ** attempt ))
done
[[ "${attempt}" -lt "${MAX_RETRIES}" ]] || { echo "Failed after ${MAX_RETRIES}"; exit 1; }

# ── After: retry module ───────────────────────────────────────────────────────
ab::import retry
ab::retry::run \
  --attempts 5 \
  --delay 1 \
  --exponential \
  --max-delay 30 \
  curl -sf "https://api.example.com/health"
```

---

## v2.2.0 → v2.3.0 Upgrade Guide

**Released:** 2026-05-28  
**Type:** Non-breaking. No changes required for existing code.

### New Features

#### New Modules

| Module | Description | Import |
|---|---|---|
| `clipboard` | Cross-platform clipboard read/write | `ab::import clipboard` |
| `notify` | Desktop notifications (Linux: libnotify, macOS: osascript) | `ab::import notify` |
| `mutex` | Named mutex API wrapping the lock subsystem | `ab::import mutex` |
| `format` | Human-readable formatting (bytes, duration, numbers) | `ab::import format` |

#### New APIs

```bash
# Profiler: manual checkpoints
ab::profiler::checkpoint "stage_name"  # mark a point in time
ab::profiler::top_n 10                 # show 10 slowest checkpoints
ab::profiler::summary                  # full timing report

# Compat: fork-free associative array count
# Before (spawns a subshell):
count="$(ab::compat::assoc_count NAME)"

# After v2.3.0 (no subshell):
ab::compat::assoc_count NAME count_var  # stores in count_var
# OR:
ab::compat::assoc_count NAME            # still prints if no var arg (backward compat)
```

#### Updated `manifests.cache` Format

v2.3.0 adds an `EXPORTS` field between `TAGS` and `DIR`. The parser handles both v1 (7 fields)
and v2 (8 fields) format transparently.

**If you use `ultra` boot mode**, regenerate after upgrading:

```bash
git -C ~/.local/share/astrabash pull origin main
bash bin/ab generate   # regenerates both autoload.map and manifests.cache
```

---

## v2.1.0 → v2.2.0 Upgrade Guide

**Released:** 2025-12-01  
**Type:** Additive with one new requirement.

### New Features

| Feature | Details |
|---|---|
| `AB_BOOT_MODE=ultra` | Zero-subshell boot using `manifests.cache` |
| `ab::events::emit_async` | Non-blocking event dispatch |
| `ab::events::wait_for` | Block until event fires |
| `ab::events::use_middleware` | Event dispatch middleware |
| `ab::capability::require` | Require a capability or exit |
| `ab::capability::detect_all` | Detect all available capabilities |
| Parallel test runner | `bash tests/runner.sh --parallel --jobs 4` |
| TAP output | `bash tests/runner.sh --tap` |

### Required Action: Regenerate After Upgrade

If you use `ultra` or `fast` boot mode, regenerate the boot artifacts after upgrading:

```bash
git pull origin main   # or update your install
bash bin/ab generate   # must regenerate — v2 cache format added
```

### New `AB_BOOT_MODE=ultra` Usage

```bash
# Ultra mode requires manifests.cache to exist
bash bin/ab generate   # generates generated/manifests.cache

# Use in CI for maximum speed:
export AB_BOOT_MODE=ultra
source astrabash.sh
```

---

## v2.0.0 → v2.1.0 Upgrade Guide

**Released:** 2025-07-15  
**Type:** Breaking change to `ab::task::run_async` usage pattern.

### ⚠️ Breaking Change: `ab::task::run_async` Return Value

**Before v2.1.0 (broken):**

```bash
# This worked in v2.0 but SILENTLY FAILS in v2.1+
TID="$(ab::task::run_async sleep 10)"   # task dies immediately in subshell
ab::task::is_running "${TID}"            # always false
```

**After v2.1.0 (correct):**

```bash
# REQUIRED pattern from v2.1.0 onwards
ab::task::run_async sleep 10   # direct call
TID="${_AB_TASK_LAST_ID}"      # read output parameter immediately
ab::task::is_running "${TID}"   # works correctly
```

**Why this changed:** The `_AB_TASK_LAST_ID` output parameter avoids a fundamental bash issue
where command substitution `$()` creates a subshell, and the subshell's shell waits for its
background jobs before exiting — effectively blocking the entire call.

**How to find all affected code:**

```bash
# Find all places using $() with run_async:
grep -rn '"$(ab::task::run_async' .
grep -rn '=$(ab::task::run_async' .
# Any results need to be updated
```

### Registry API Rename

Internal registry functions were renamed to follow the `ab::*` convention:

```bash
# Before v2.1.0 (private, undocumented)
ab_registry_register "mymod" "/path"
ab_registry_loaded "mymod"

# After v2.1.0 (public, documented)
ab::registry::register "mymod" "/path"
ab::registry::is_loaded "mymod"
```

### New Features in 2.1.0

- 14 core runtime subsystems (up from 10 in v2.0)
- `AB_BOOT_MODE=preload` — eager-load all non-lazy modules
- Full plugin system with `on_activate` / `on_deactivate` lifecycle
- `ab::signal::on` — composable signal handlers (replace bare `trap`)

---

## Compatibility Matrix

| AstraBash Version | Bash | Zsh | macOS | Linux | Docker |
|---|---|---|---|---|---|
| v2.3.0 | 4.4, 5.0, 5.1, 5.2 | 5.0, 5.8, 5.9 | ✅ Monterey+ | ✅ Ubuntu 20.04+ | ✅ |
| v2.2.0 | 4.4, 5.0, 5.1, 5.2 | 5.0, 5.8 | ✅ Big Sur+ | ✅ Ubuntu 18.04+ | ✅ |
| v2.1.0 | 4.4, 5.0, 5.1 | 5.0, 5.8 | ✅ Catalina+ | ✅ Ubuntu 18.04+ | ✅ |
| v2.0.0 | 4.4, 5.0 | 5.0 | ⚠️ | ✅ | ⚠️ |

### Known Incompatibilities

| Issue | Affected | Fix |
|---|---|---|
| `${var^^}` / `${var,,}` | Zsh < 5.0 | Use `ab::compat::upper` / `ab::compat::lower` |
| `declare -A` | Bash < 4.0 | Upgrade Bash |
| `declare -n` (namerefs) | Bash < 4.3 | Use `eval` alternative |
| `EPOCHREALTIME` | Bash < 5.0 | Falls back to `date +%s%N` |
| `${!var}` (indirect) | Zsh (different syntax) | Use `ab::compat` layer |

---

## Incremental Migration Strategy

You don't need to migrate everything at once. AstraBash is fully compatible with existing
Bash code:

```bash
#!/usr/bin/env bash
set -euo pipefail

# ── Phase 1: Add AstraBash for new code only ──────────────────────────────────
source astrabash.sh
ab::import log str   # only the modules you need

# ── Old code — still works ────────────────────────────────────────────────────
my_old_helper() {
  echo "legacy code"
}

trim_old() {
  local s="${1#"${1%%[![:space:]]*}"}"
  echo "${s%"${s##*[![:space:]]}"}"
}

# ── New code using AstraBash ──────────────────────────────────────────────────
ab::log::info "Starting process"
name="$(ab::str::trim "${input}")"   # use new function
my_old_helper                         # old function still works
```

### Recommended Phases

**Phase 1 (Week 1):** Add `source astrabash.sh` + `ab::import log`. Replace all `echo "INFO:..."` 
with `ab::log::*`. No behavior change.

**Phase 2 (Week 2-3):** Import `str`, `arr`. Replace custom utility functions with module functions.

**Phase 3 (Month 1):** Replace manual background jobs with `ab::task::run_async`. Replace
touch-file locks with `ab::lock::acquire`.

**Phase 4 (Month 2):** Write tests in the AstraBash test format. Add error handling with
`ab::error::throw`. Migrate `getopts` to `ab::cli::parse`.

**Phase 5 (Ongoing):** Extract shared helpers into proper modules. Add plugins for
cross-cutting concerns.
