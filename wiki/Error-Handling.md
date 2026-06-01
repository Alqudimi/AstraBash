# Error Handling

> Complete guide to AstraBash's error handling philosophy, the `ab::error::*` API, structured
> error propagation, exit codes, signal handling, and the retry subsystem.

---

## Table of Contents

- [Philosophy: Fail Fast, Fail Loudly](#philosophy-fail-fast-fail-loudly)
- [The Foundation: `set -euo pipefail`](#the-foundation-set--euo-pipefail)
- [The Error Subsystem API](#the-error-subsystem-api)
- [Fatal Logging vs Error Throw](#fatal-logging-vs-error-throw)
- [Expected Failures — Suppression Patterns](#expected-failures--suppression-patterns)
- [Error Events](#error-events)
- [Graceful Shutdown with Signal Handlers](#graceful-shutdown-with-signal-handlers)
- [The Retry System](#the-retry-system)
- [Structured Error Context](#structured-error-context)
- [Stack Traces](#stack-traces)
- [Arithmetic Safety](#arithmetic-safety)
- [Pipe Safety](#pipe-safety)
- [Exit Code Conventions](#exit-code-conventions)
- [Error Handling Patterns](#error-handling-patterns)
- [Common Mistakes](#common-mistakes)

---

## Philosophy: Fail Fast, Fail Loudly

AstraBash's error handling is built on a simple conviction:

> **Silent failures are the worst kind.** A script that silently does nothing is harder
> to debug than one that fails loudly and immediately.

Three consequences:
1. `set -euo pipefail` is mandatory — every file that sources AstraBash starts in strict mode
2. Errors produce meaningful messages that tell you what failed and where
3. Recovery is explicit — suppressing an error is a deliberate choice, not a default

---

## The Foundation: `set -euo pipefail`

Every AstraBash module and script operates under:

```bash
set -euo pipefail
```

### What Each Flag Does

**`-e` (errexit):** Exit immediately if any command fails (returns non-zero).

```bash
set -e
cat /nonexistent_file    # exits immediately — no more code runs
echo "this never prints"
```

**`-u` (nounset):** Treat unset variable references as errors.

```bash
set -u
echo "${UNDEFINED_VAR}"  # error: UNDEFINED_VAR: unbound variable
```

This is why AstraBash uses `${VAR:-default}` extensively — to provide safe defaults when a
variable may not be set.

**`-o pipefail`:** Pipeline exit code is the first non-zero exit, not just the last command.

```bash
set -o pipefail
false | true   # exits 1 (false failed) — without pipefail, exits 0 (true's exit)
```

### The `:-` Pattern

Under `set -u`, every variable reference must either be set or have a default:

```bash
# ✅ Safe — provides empty default if unset
echo "${MAYBE_UNSET:-}"

# ✅ Safe — provides explicit default
echo "${TIMEOUT:-30}"

# ❌ Errors if unset
echo "${MAYBE_UNSET}"
```

The load guard in every module uses `:-`:
```bash
[[ -n "${_AB_MOD_STR_LOADED:-}" ]] && return 0
```

---

## The Error Subsystem API

Always available (runtime subsystem, no `ab::import` needed):

```bash
# Throw a structured error
ab::error::throw MESSAGE [EXIT_CODE]

# Add context to the next error report
ab::error::context KEY VALUE

# Inspect last error
ab::error::last_message    # print last error message
ab::error::last_trace      # print last call stack trace
ab::error::last_code       # print last exit code

# Run a command, suppress non-zero exit
ab::error::suppress COMMAND [ARGS...]

# Assert a condition — throws if false
ab::error::assert CONDITION MESSAGE
```

### `ab::error::throw`

```bash
# Throw with default exit code 1
ab::error::throw "Failed to connect to database"

# Throw with specific exit code
ab::error::throw "Invalid configuration: API_URL is required" 2

# Throw with context
ab::error::context "config_file" "/etc/myapp/config.sh"
ab::error::context "missing_key" "API_URL"
ab::error::throw "Required configuration missing"
```

What `throw` does:
1. Logs the error message to stderr at ERROR level
2. Fires the `ERROR_THROWN` event (plugins can react)
3. Stores the message in `_AB_LAST_ERROR` for inspection
4. Exits with the specified code

### `ab::error::context`

Context key-value pairs are attached to the next error report, providing additional
diagnostic information:

```bash
ab::error::context "request_id" "req-12345"
ab::error::context "user_id"    "usr-67890"
ab::error::context "endpoint"   "/api/users"
ab::error::throw "API request failed with status 503"

# Error output:
# [ERROR] API request failed with status 503
# Context:
#   request_id = req-12345
#   user_id    = usr-67890
#   endpoint   = /api/users
```

### `ab::error::suppress`

```bash
# Run a command and ignore non-zero exit
ab::error::suppress rm -f /tmp/maybe_not_there   # no error if file doesn't exist

# This is equivalent to:
rm -f /tmp/maybe_not_there || true   # also valid
```

Use `suppress` (or `|| true`) for operations that legitimately may fail without it being
a problem — file cleanups, optional service stops, best-effort notifications.

### `ab::error::assert`

```bash
# Assert a condition — throws with message if false
ab::error::assert "[[ -f '${config_file}' ]]" "Config file not found: ${config_file}"
ab::error::assert "[[ -n '${API_KEY:-}' ]]" "API_KEY environment variable is required"
ab::error::assert "ab::capability::has json" "This script requires jq or python3"
```

---

## Fatal Logging vs Error Throw

| Method | What it does | When to use |
|---|---|---|
| `ab::log::fatal "msg"` | Logs message + exits 1 | Simple unrecoverable error |
| `ab::log::fatal "msg" 5` | Logs message + exits 5 | With specific exit code |
| `ab::error::throw "msg"` | Logs + emits event + exits 1 | When plugins/handlers need to react |
| `ab::error::throw "msg" 2` | Logs + emits event + exits 2 | With code + event dispatch |

```bash
# Simple fatal: use log::fatal
[[ -n "${DATABASE_URL:-}" ]] || ab::log::fatal "DATABASE_URL is required"

# When you need error event to fire (e.g., for audit logging plugin):
[[ -f "${config}" ]] || {
  ab::error::context "searched_path" "${config}"
  ab::error::throw "Configuration file not found"
}
```

---

## Expected Failures — Suppression Patterns

When a command may legitimately fail, suppress the error explicitly:

```bash
# Pattern 1: || true (clearest)
rm -f "${temp_file}" || true            # ok if file doesn't exist

# Pattern 2: || with handler
curl -sf "${health_url}" || {
  ab::log::warn "Health check failed — service may be starting"
}

# Pattern 3: capture exit code
rc=0
curl -sf "${url}" || rc=$?
if [[ "${rc}" -ne 0 ]]; then
  ab::log::warn "curl returned ${rc}"
fi

# Pattern 4: ab::error::suppress
ab::error::suppress pkill -f "old_worker"

# Pattern 5: subshell isolation (error doesn't affect outer shell)
(
  set +e
  risky_command
) || true
```

---

## Error Events

The `ERROR_THROWN` event fires whenever `ab::error::throw` is called:

```bash
# Subscribe to errors from anywhere in the application
error_reporter() {
  local message="$1"
  local exit_code="${2:-1}"

  # Post to monitoring system
  ab::error::suppress curl -sf -X POST "${MONITORING_URL}" \
    -d "{\"error\":\"${message}\",\"code\":${exit_code}}" \
    2>/dev/null

  # Log to file
  printf '[%s] ERROR (%d): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "${exit_code}" "${message}" >> "${ERROR_LOG}"
}
ab::events::on "ERROR_THROWN" error_reporter
```

**Important:** `error_reporter` must NOT call `ab::error::throw` itself (infinite loop).
Use `ab::log::error` or `ab::error::suppress` for errors in the handler.

---

## Graceful Shutdown with Signal Handlers

Use `ab::signal::on` (not plain `trap`) to register cleanup handlers that compose correctly:

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import task log

# Register cleanup for any exit path
cleanup() {
  local exit_code="${1:-$?}"
  ab::log::info "Cleaning up (exit code: ${exit_code})..."

  # Cancel pending async tasks
  ab::task::cleanup_all 2>/dev/null || true

  # Release all locks held by this process
  ab::lock::cleanup 2>/dev/null || true

  # Remove temp files
  rm -rf "${TEMP_DIR:-}" 2>/dev/null || true

  ab::log::info "Cleanup complete"
}

# Register for multiple signals
ab::signal::on EXIT    cleanup
ab::signal::on SIGTERM cleanup
ab::signal::on SIGINT  cleanup
```

**Why `ab::signal::on` instead of `trap`?**

`trap` overwrites any existing handler. `ab::signal::on` adds to a handler chain:

```bash
trap 'cleanup_a' EXIT   # registers cleanup_a
trap 'cleanup_b' EXIT   # OVERWRITES cleanup_a — cleanup_a never runs!

ab::signal::on EXIT cleanup_a   # adds cleanup_a
ab::signal::on EXIT cleanup_b   # cleanup_a still runs, then cleanup_b
```

---

## The Retry System

For transient failures (network timeouts, temporary service unavailability):

```bash
ab::import retry

# Basic retry: 3 attempts with 5-second delays
ab::retry::run --attempts 3 --delay 5 \
  curl -sf "https://api.example.com/health"

# Exponential backoff
ab::retry::run \
  --attempts 5 \
  --delay 1 \
  --exponential \          # 1s, 2s, 4s, 8s, 16s
  --max-delay 30 \
  curl -sf "https://api.example.com/data"

# With timeout (regardless of attempt count)
ab::retry::run \
  --attempts 60 \
  --delay 5 \
  --timeout 300 \          # give up after 5 minutes total
  wait_for_service_ready

# With custom on-failure handler
on_attempt_failed() {
  local attempt="$1" max="$2" exit_code="$3"
  ab::log::warn "Attempt ${attempt}/${max} failed (exit ${exit_code}), retrying..."
}
ab::retry::run \
  --attempts 3 \
  --on-fail on_attempt_failed \
  risky_command
```

### Retry Patterns

```bash
# Wait for deployment to complete
ab::retry::run \
  --attempts 60 \           # 60 attempts
  --delay 10 \              # 10 seconds between each
  --timeout 600 \           # max 10 minutes
  bash -c "kubectl rollout status deployment/my-app --timeout=5s"

# Retry database connection with exponential backoff
ab::retry::run \
  --attempts 8 \
  --delay 2 \
  --exponential \
  --max-delay 120 \
  test_database_connection

# HTTP request with retry
ab::retry::run \
  --attempts 3 \
  --delay 1 \
  ab::http::get "https://api.example.com/resource"
```

---

## Structured Error Context

Build up context before throwing an error for richer diagnostics:

```bash
process_config() {
  local file="$1"

  ab::error::context "config_file" "${file}"

  if [[ ! -f "${file}" ]]; then
    ab::error::throw "Configuration file not found"
  fi

  # Source the config
  ab::error::context "stage" "sourcing"
  source "${file}" || ab::error::throw "Configuration file has syntax errors"

  # Validate required fields
  ab::error::context "stage" "validation"
  for field in API_URL DATABASE_URL SECRET_KEY; do
    if [[ -z "${!field:-}" ]]; then
      ab::error::context "missing_field" "${field}"
      ab::error::throw "Required configuration field '${field}' is not set"
    fi
  done
}
```

---

## Stack Traces

When running with `AB_LOG_LEVEL=DEBUG`, error throws include a simulated call stack:

```
[ERROR] Connection refused to database
Context:
  host = db.example.com
  port = 5432
  attempt = 3
Stack trace:
  connect_to_db (scripts/db.sh:45)
  initialize_app (scripts/app.sh:12)
  main (app.sh:89)
```

The stack is simulated using `FUNCNAME[@]` and `BASH_LINENO[@]` (Bash) or Zsh equivalents.

---

## Arithmetic Safety

Under `set -e`, arithmetic expressions can cause unexpected exits:

```bash
set -e

count=0

# ❌ DANGEROUS: exits when count is 0 (expression evaluates to 0 = false)
(( count++ ))    # count was 0 → expression value = 0 → set -e exits!

# ✅ SAFE: assignment always exits 0
count=$(( count + 1 ))

# ✅ SAFE: suppress exit code
(( count++ )) || true

# ✅ SAFE: increment that's always non-zero
(( count += 1 ))   # result = 1 when count was 0 → safe
```

**Rule:** Never use `(( expr ))` as a statement under `set -e` unless you add `|| true`.
Always use `var=$(( var + 1 ))` for counters.

---

## Pipe Safety

With `set -o pipefail`, any failure in a pipeline causes the pipeline to fail:

```bash
set -o pipefail

# All of these will fail if grep returns no matches (exit 1):
cat file | grep "pattern" | wc -l    # exits 1 if "pattern" not found

# Safe patterns:
cat file | grep "pattern" | wc -l || true   # suppress
count="$(cat file | grep -c "pattern" || echo 0)"  # default 0

# Check grep specifically:
if grep -q "pattern" file; then
  count="$(grep -c "pattern" file)"
else
  count=0
fi
```

---

## Exit Code Conventions

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | General error (default for `ab::error::throw`) |
| `2` | Usage error / invalid arguments (default for CLI `ab` commands) |
| `3–125` | Application-specific (document your codes) |
| `124` | Timeout (used by `ab::task::wait`, `ab::retry::run`) |
| `125` | Command found but not executable |
| `126` | Command invoked cannot execute |
| `127` | Command not found |
| `128+N` | Killed by signal N |
| `130` | Interrupted by Ctrl+C (128 + SIGINT=2) |
| `143` | Killed by SIGTERM (128 + 15) |

**Define your own codes:**

```bash
readonly ERR_CONFIG_MISSING=10
readonly ERR_AUTH_FAILED=11
readonly ERR_NETWORK_TIMEOUT=12
readonly ERR_DISK_FULL=13

if [[ ! -f "${config}" ]]; then
  ab::error::throw "Config missing: ${config}" "${ERR_CONFIG_MISSING}"
fi
```

---

## Error Handling Patterns

### Input Validation at Function Entry

```bash
my_function() {
  local url="${1:?my_function: URL argument is required}"
  local timeout="${2:-30}"

  # Validate format
  if [[ ! "${url}" =~ ^https?:// ]]; then
    ab::error::throw "my_function: URL must start with http:// or https://" 2
  fi

  # Validate range
  if [[ "${timeout}" -lt 1 || "${timeout}" -gt 300 ]]; then
    ab::error::throw "my_function: timeout must be 1-300 seconds" 2
  fi
}
```

### Resource Cleanup Pattern

```bash
#!/usr/bin/env bash
source astrabash.sh

TEMP_DIR=""

cleanup() {
  [[ -n "${TEMP_DIR}" ]] && rm -rf "${TEMP_DIR}" || true
}
ab::signal::on EXIT cleanup

TEMP_DIR="$(mktemp -d)"
# ... use TEMP_DIR ...
# cleanup runs automatically at exit
```

### Function Error Wrapping

```bash
safe_run() {
  local step_name="$1"; shift

  ab::error::context "step" "${step_name}"
  if "$@"; then
    ab::log::success "✔ ${step_name}"
  else
    ab::error::throw "Step failed: ${step_name}"
  fi
}

safe_run "Format check"  make fmt-check
safe_run "Unit tests"    make test
safe_run "Deploy"        bash scripts/deploy.sh
```

---

## Common Mistakes

| Mistake | Symptom | Fix |
|---|---|---|
| `(( counter++ ))` at zero | Script exits unexpectedly | Use `counter=$(( counter + 1 ))` |
| `printf "${user_input}"` | Format string injection | Use `printf '%s' "${user_input}"` |
| No `:-` in variable refs | "unbound variable" errors | Use `${VAR:-default}` |
| `exit 1` in event handler | Kills event dispatch loop | Use `return 1` or `|| true` |
| Missing `|| true` in cleanup | Cleanup errors mask original error | Always `|| true` in cleanup |
| `trap 'cleanup' EXIT` | Overwrites previous EXIT traps | Use `ab::signal::on EXIT cleanup` |
| `grep` returning no matches | Pipeline fails with pipefail | Use `grep ... || true` |
