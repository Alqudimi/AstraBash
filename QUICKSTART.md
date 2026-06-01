# AstraBash Quick Start

> From zero to a production-ready AstraBash script in under 10 minutes.

---

## Step 1 — Install

### Option A: One-Line Installer (Recommended)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)
```

### Option B: Clone and Install

```bash
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
bash install.sh
```

### Option C: Silent CI Install

```bash
bash install.sh --yes --dir /opt/astrabash
```

After installation, open a **new terminal** (or `source ~/.bashrc` / `source ~/.zshrc`).

### Verify Installation

```bash
ab version       # → AstraBash 2.3.0
ab doctor        # → All checks passed (160+ checks)
ab health        # → Health gate: 162/162 assertions passed
```

---

## Step 2 — Your First Script

```bash
#!/usr/bin/env bash
# hello.sh
set -euo pipefail

source astrabash.sh       # or: source ~/.local/share/astrabash/astrabash.sh

ab::import log            # import the log module

ab::log::info    "Hello from AstraBash!"
ab::log::success "Installation verified ✓"
ab::log::warn    "This is a warning message"
ab::log::error   "This is a non-fatal error"
```

```bash
bash hello.sh
```

Output:
```
[INFO]    Hello from AstraBash!
[SUCCESS] Installation verified ✓
[WARN]    This is a warning message
[ERROR]   This is a non-fatal error
```

---

## Step 3 — String and Array Operations

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log str arr

# ── String operations ──────────────────────────────────────────────────────────
raw="  hello, world  "
trimmed="$(ab::str::trim "${raw}")"      # → "hello, world"
upper="$(ab::str::upper "${trimmed}")"   # → "HELLO, WORLD"
replaced="$(ab::str::replace "${upper}" "," " &")"  # → "HELLO & WORLD"

ab::log::info "Processed: ${replaced}"

# Contains / starts_with / ends_with
ab::str::contains "${trimmed}" "world" && ab::log::info "Contains 'world': yes"
ab::str::starts_with "${trimmed}" "hello" && ab::log::info "Starts with 'hello': yes"

# Split into array
ab::str::split "${trimmed}" ", " parts
ab::log::info "First part: ${parts[0]}"
ab::log::info "Second part: ${parts[1]}"

# ── Array operations ───────────────────────────────────────────────────────────
declare -a fruits=()
ab::arr::push fruits "apple" "banana" "cherry" "date"

ab::log::info "All fruits:"
ab::arr::each fruits ab::log::info   # print each element

ab::log::info "Sorted:"
ab::arr::sort fruits
ab::arr::each fruits ab::log::info

ab::log::info "Contains banana: $(ab::arr::contains fruits "banana" && echo yes || echo no)"
ab::log::info "Count: ${#fruits[@]}"
```

---

## Step 4 — Async Tasks (Parallel Execution)

The task engine is AstraBash's most powerful feature for I/O-bound work:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import task log format

# ── Run three tasks concurrently ───────────────────────────────────────────────
ab::log::info "Starting 3 parallel tasks..."
START_MS="$(ab::compat::hrtime_ms)"

# ⚠️ CRITICAL: Do NOT use $() with run_async.
# Use _AB_TASK_LAST_ID to capture the task ID.

ab::task::run_async sleep 3;  T1="${_AB_TASK_LAST_ID}"   # ✅ correct
ab::task::run_async sleep 2;  T2="${_AB_TASK_LAST_ID}"   # ✅ correct
ab::task::run_async sleep 1;  T3="${_AB_TASK_LAST_ID}"   # ✅ correct

# T1="$(ab::task::run_async sleep 3)"                    # ❌ WRONG — blocks 3s

# Do other work while tasks run:
ab::log::info "All tasks started — doing other work..."
sleep 0.5

# Wait for completion
ab::task::wait "${T1}" 10
ab::task::wait "${T2}" 10
ab::task::wait "${T3}" 10

ELAPSED=$(( $(ab::compat::hrtime_ms) - START_MS ))
ab::log::success "3 tasks done in $(ab::format::duration_ms "${ELAPSED}")"
# → 3 tasks done in 3.0s  (not 6s — they ran in parallel!)
```

### Parallel with Output Collection

```bash
ab::import task log

# Fetch data from 4 sources in parallel
for server in "web1" "web2" "db1" "db2"; do
  ab::task::run_async bash -c "
    curl -sf 'https://${server}.example.com/health' 2>/dev/null || echo 'DOWN'
  "
  declare "TID_${server}=${_AB_TASK_LAST_ID}"
done

for server in "web1" "web2" "db1" "db2"; do
  declare -n tid="TID_${server}"
  ab::task::wait "${tid}" 15 || true
  status="$(ab::task::output "${tid}" 2>/dev/null || echo 'TIMEOUT')"
  ab::log::info "${server}: ${status}"
done
```

---

## Step 5 — File-Based Locking

Prevent concurrent access to shared resources:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log

# ── RAII-style lock (auto-released even on failure) ────────────────────────────
ab::log::info "Entering critical section..."
ab::lock::with "database_writer" 30 -- bash -c '
  echo "Writing to database..."
  sleep 2
  echo "Write complete"
'
ab::log::success "Critical section complete"

# ── Explicit acquire/release ───────────────────────────────────────────────────
if ab::lock::acquire "report_generator" 10; then
  ab::signal::on EXIT 'ab::lock::release "report_generator"'

  ab::log::info "Generating report..."
  generate_report
  ab::log::success "Report complete"
else
  ab::log::error "Could not acquire lock — another instance running"
  exit 1
fi

# ── Non-blocking check ─────────────────────────────────────────────────────────
if ab::lock::try_acquire "optional_task"; then
  do_optional_work
  ab::lock::release "optional_task"
else
  ab::log::info "Optional task already running — skipping"
fi
```

---

## Step 6 — Persistent Key-Value Store

Store data between script runs:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import store log time

# ── Store values ───────────────────────────────────────────────────────────────
ab::store::set "last_deploy_time"  "$(date -Iseconds)"
ab::store::set "last_deploy_env"   "production"
ab::store::set "api_token_cache"   "Bearer eyJ..."  3600   # expires in 1 hour

# ── Retrieve values ────────────────────────────────────────────────────────────
if ab::store::has "last_deploy_time"; then
  last="$(ab::store::get "last_deploy_time")"
  ab::log::info "Last deploy: ${last}"
fi

env="$(ab::store::get "last_deploy_env" "never")"   # default "never"
ab::log::info "Last env: ${env}"

# ── Pattern: cache expensive operations ───────────────────────────────────────
get_config() {
  local key="$1"
  local cache_key="config_${key}"

  if ab::store::has "${cache_key}"; then
    ab::store::get "${cache_key}"
    return 0
  fi

  # Expensive lookup
  local value; value="$(fetch_config_from_api "${key}")"
  ab::store::set "${cache_key}" "${value}" 3600   # cache 1 hour
  printf '%s' "${value}"
}
```

---

## Step 7 — Event System

React to events across your application:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log

# ── Subscribe to events ────────────────────────────────────────────────────────
on_boot_complete() {
  ab::log::info "System ready — running post-boot initialization"
}
ab::events::on "BOOT_COMPLETE" on_boot_complete

# ── Custom application events ─────────────────────────────────────────────────
on_file_processed() {
  local filename="$1" lines="$2"
  ab::log::success "Processed: ${filename} (${lines} lines)"
}
on_file_error() {
  local filename="$1" error="$2"
  ab::log::error "Failed: ${filename} — ${error}"
}

ab::events::on "FILE_PROCESSED" on_file_processed
ab::events::on "FILE_ERROR"     on_file_error

# ── Emit events in your code ──────────────────────────────────────────────────
process_file() {
  local file="$1"
  if process_it "${file}"; then
    ab::events::emit "FILE_PROCESSED" "${file}" "$(wc -l < "${file}")"
  else
    ab::events::emit "FILE_ERROR" "${file}" "processing failed"
  fi
}
```

---

## Step 8 — CLI Argument Parsing

Build user-friendly command-line interfaces:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import cli log

ab::cli::name        "my-deploy"
ab::cli::description "Deploy application to an environment"
ab::cli::version     "1.0.0"

ab::cli::option  "--env|-e"       "Target environment"   "ENV"       "staging"
ab::cli::option  "--version|-v"   "Version to deploy"   "VERSION"
ab::cli::option  "--timeout|-t"   "Deploy timeout (s)"  "SECS"      "300"
ab::cli::flag    "--dry-run|-n"   "Simulate deployment (no changes)"
ab::cli::flag    "--verbose"      "Verbose output"
ab::cli::flag    "--skip-tests"   "Skip smoke tests after deploy"

ab::cli::parse "$@"

ENV="$(ab::cli::get "--env")"
VERSION="$(ab::cli::get "--version" "")"
DRY_RUN="$(ab::cli::flag_set "--dry-run" && echo 1 || echo 0)"

[[ -z "${VERSION}" ]] && ab::log::fatal "--version is required"

ab::log::section "Deploy: ${VERSION} → ${ENV}"
ab::log::info "Dry run: ${DRY_RUN}"

[[ "${DRY_RUN}" == "1" ]] && ab::log::info "(dry run mode — no changes)"
```

```bash
bash my-deploy.sh --help
# → Usage: my-deploy [OPTIONS]
# → Deploy application to an environment
# →
# → Options:
# →   --env, -e ENV           Target environment (default: staging)
# →   --version, -v VERSION   Version to deploy
# →   --timeout, -t SECS      Deploy timeout (default: 300)
# →   --dry-run, -n           Simulate deployment
# →   --verbose               Verbose output
# →   --skip-tests            Skip smoke tests
# →   --version               Show version
# →   --help, -h              Show this help
```

---

## Step 9 — Error Handling

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log retry

# ── Fatal on unrecoverable error ──────────────────────────────────────────────
[[ -n "${DATABASE_URL:-}" ]] || ab::log::fatal "DATABASE_URL is required"

# ── Throw with context ────────────────────────────────────────────────────────
ab::error::context "config_file" "/etc/myapp/config.sh"
[[ -f "/etc/myapp/config.sh" ]] || ab::error::throw "Config file not found" 2

# ── Retry transient failures ──────────────────────────────────────────────────
ab::retry::run \
  --attempts 5 \
  --delay 2 \
  --exponential \
  --max-delay 60 \
  curl -sf "https://api.example.com/health"

# ── Graceful cleanup ──────────────────────────────────────────────────────────
TEMP_DIR="$(mktemp -d)"
ab::signal::on EXIT "rm -rf '${TEMP_DIR}'"

# ── Suppress expected failures ────────────────────────────────────────────────
ab::error::suppress rm -f "/tmp/optional-file"  # ok if not there
```

---

## Boot Mode Quick Reference

| Situation | Boot mode | Reason |
|---|---|---|
| Interactive development | `fast` (default) | Good balance, no setup needed |
| Actively adding modules | `scan` | Always reads fresh from filesystem |
| CI/cloud (has generated files) | `ultra` | Zero subshells, fastest on cloud |
| Scripts using 1-2 modules | `minimal` | Smallest overhead |
| Long-running services (many modules) | `preload` | Pay once at startup |

```bash
# Set boot mode
export AB_BOOT_MODE=ultra   # or: minimal, fast, scan, preload
source astrabash.sh

# Profile any script
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep '\[profiler\]'
```

---

## Next Steps

| Topic | Resource |
|---|---|
| All installation options | [`docs/installation/index.md`](docs/installation/index.md) |
| Step-by-step tutorials | [`docs/tutorials/01-hello-astrabash.md`](docs/tutorials/01-hello-astrabash.md) |
| Module catalog (29+ modules) | [`wiki/Module-System.md`](wiki/Module-System.md) |
| Async task deep dive | [`wiki/Task-Engine-Internals.md`](wiki/Task-Engine-Internals.md) |
| Plugin development | [`wiki/Creating-Plugins.md`](wiki/Creating-Plugins.md) |
| Performance optimization | [`wiki/Performance-Guide.md`](wiki/Performance-Guide.md) |
| Troubleshooting | [`wiki/Troubleshooting.md`](wiki/Troubleshooting.md) |
| Architecture overview | [`docs/architecture/overview.md`](docs/architecture/overview.md) |
| CI/CD integration | [`wiki/CI-CD-Integration.md`](wiki/CI-CD-Integration.md) |
| Cookbook recipes | [`wiki/Cookbook-DevOps.md`](wiki/Cookbook-DevOps.md) |

---

*Questions?* See [`wiki/Troubleshooting.md`](wiki/Troubleshooting.md) or open a
[GitHub Discussion](https://github.com/Alqudimi/AstraBash/discussions).
