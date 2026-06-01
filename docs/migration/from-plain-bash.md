# Migrating from Plain Bash to AstraBash

This guide helps you convert existing Bash scripts to use AstraBash patterns, module by module.

---

## Overview

You don't have to migrate all at once. AstraBash is designed to be adopted incrementally:

1. Add `source astrabash.sh` to an existing script
2. Replace one utility pattern at a time
3. Eventually refactor into modules if the script grows

Your existing Bash code continues to work unchanged alongside AstraBash code.

---

## Step 1: The Minimal Migration

The smallest possible change — add the runtime with no other changes:

```bash
#!/usr/bin/env bash
# Before: plain bash
set -euo pipefail

echo "Hello, World!"
```

```bash
#!/usr/bin/env bash
# After: AstraBash — everything else unchanged
set -euo pipefail
source astrabash.sh
ab::import log

ab::log::info "Hello, World!"   # optional: use structured logging
```

---

## Step 2: Replace Common Patterns

### Logging

```bash
# Before: ad-hoc logging
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'
echo -e "${GREEN}[SUCCESS]${NC} Deployment complete"
echo -e "${RED}[ERROR]${NC} Failed to connect" >&2

# After: structured logging module
ab::import log
ab::log::success "Deployment complete"
ab::log::error   "Failed to connect"
```

### String Manipulation

```bash
# Before: Bash built-ins (Bash-only)
name="  hello world  "
trimmed="${name#"${name%%[![:space:]]*}"}"
trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
upper="${trimmed^^}"

# After: str module (cross-shell compatible)
ab::import str
trimmed="$(ab::str::trim "${name}")"
upper="$(ab::str::upper "${trimmed}")"
```

### Math

```bash
# Before: arithmetic expansion
total=0
for n in "${numbers[@]}"; do
  total=$(( total + n ))
done

# After: math module (cleaner, less error-prone)
ab::import math
total="$(ab::math::add "${numbers[@]}")"
```

### Retry Logic

```bash
# Before: manual retry loop
MAX=5
for i in $(seq 1 "${MAX}"); do
  if curl -sf "https://api.example.com/health"; then
    echo "OK"
    break
  fi
  if [[ "${i}" -eq "${MAX}" ]]; then
    echo "FAILED after ${MAX} attempts" >&2
    exit 1
  fi
  sleep "$(( i * 2 ))"
done

# After: retry module
ab::import retry
ab::retry::run \
  --attempts 5 \
  --delay 2 \
  --exponential \
  curl -sf "https://api.example.com/health"
```

### HTTP Requests

```bash
# Before: raw curl with error handling
response="$(curl -sf \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  "https://api.example.com/data")" || {
  echo "HTTP request failed" >&2
  exit 1
}

# After: http module
ab::import http
response="$(ab::http::get "https://api.example.com/data" \
  "Authorization: Bearer ${TOKEN}" \
  "Content-Type: application/json")"
```

### Concurrent Execution

```bash
# Before: manual background jobs
pids=()
for f in "${files[@]}"; do
  process_file "${f}" &
  pids+=($!)
done
for pid in "${pids[@]}"; do
  wait "${pid}" || echo "Process ${pid} failed"
done

# After: task module
ab::import task
declare -a task_ids=()
for f in "${files[@]}"; do
  ab::task::run_async process_file "${f}"
  task_ids+=("${_AB_TASK_LAST_ID}")
done
for tid in "${task_ids[@]}"; do
  ab::task::wait "${tid}"
  ab::task::is_failed "${tid}" && ab::log::error "Task ${tid} failed"
done
```

### Mutual Exclusion

```bash
# Before: lockfile with trap
LOCKFILE="/tmp/myapp.lock"
trap 'rm -f "${LOCKFILE}"' EXIT

if ! ln -s "$$" "${LOCKFILE}" 2>/dev/null; then
  echo "Already running" >&2
  exit 1
fi

# After: lock subsystem
if ! ab::lock::acquire "myapp" 0; then  # 0 = fail immediately
  ab::log::fatal "Already running"
fi
trap 'ab::lock::release "myapp"' EXIT
```

### Configuration from Environment

```bash
# Before: manual env var handling
DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5432}"
if [[ -z "${DB_PASSWORD:-}" ]]; then
  echo "DB_PASSWORD is required" >&2
  exit 1
fi

# After: env module
ab::import env
ab::env::default DB_HOST "localhost"
ab::env::default DB_PORT "5432"
ab::env::require DB_PASSWORD   # fatal if missing
```

---

## Step 3: Extract into Modules

When a script grows beyond ~200 lines, consider extracting groups of functions into modules:

```bash
# Before: all functions in one file (deploy.sh)
deploy_validate() { ... }
deploy_build()    { ... }
deploy_push()     { ... }
deploy_rollback() { ... }
```

```bash
# After: extracted to modules/deploy/deploy.sh
[[ -n "${_AB_MOD_DEPLOY_LOADED:-}" ]] && return 0
readonly _AB_MOD_DEPLOY_LOADED=1

ab::deploy::validate() { ... }
ab::deploy::build()    { ... }
ab::deploy::push()     { ... }
ab::deploy::rollback() { ... }
```

Then in your script:
```bash
ab::import deploy
ab::deploy::validate
ab::deploy::build
ab::deploy::push
```

---

## Common Migration Pitfalls

### Don't Wrap the Import in `$()`

```bash
# WRONG — the $() is for the log output, but ab::import produces no output
output="$(ab::import str)"   # unnecessary subshell

# CORRECT
ab::import str
```

### Don't Import Inside Functions Called Frequently

```bash
# SLOW — guard check + possible load on every call
process() {
  ab::import str   # guard check per call (cheap, but accumulates)
  ab::str::trim "$1"
}

# FAST — import once at top
ab::import str
process() {
  ab::str::trim "$1"
}
```

### Keep `set -euo pipefail`

AstraBash requires strict mode. If your existing script doesn't have it, add it — and fix any code that breaks (usually unquoted variables or missing `|| true` guards).

---

## Migration Checklist

```
[ ] Add: source astrabash.sh
[ ] Add: set -euo pipefail (if missing)
[ ] Import: ab::import log str math ... (only what you need)
[ ] Replace: echo/printf logging → ab::log::*
[ ] Replace: Bash-only string ops → ab::str::* (for cross-shell compat)
[ ] Replace: raw curl → ab::http::*
[ ] Replace: manual background & → ab::task::run_async + _AB_TASK_LAST_ID
[ ] Replace: lockfile hacks → ab::lock::acquire/release
[ ] Replace: repeated env var checks → ab::env::require/default
[ ] Check: no (( counter++ )) where counter may be 0
[ ] Check: no printf "${variable}" (always use format string)
[ ] Check: AB_LOCK_DIR exported if using cross-process locks
```
