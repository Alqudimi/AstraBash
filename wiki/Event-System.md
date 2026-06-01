# Event System

> Complete reference for AstraBash's pub/sub event bus (`runtime/events.sh`). The event system
> enables decoupled, reactive programming between modules, plugins, and user code.

---

## Table of Contents

- [Core Concepts](#core-concepts)
- [API Reference](#api-reference)
- [Built-in Runtime Events](#built-in-runtime-events)
- [Event Handler Signatures](#event-handler-signatures)
- [Synchronous vs Asynchronous Dispatch](#synchronous-vs-asynchronous-dispatch)
- [One-Time Subscriptions](#one-time-subscriptions)
- [Waiting for Events](#waiting-for-events)
- [Custom Events](#custom-events)
- [Event Middleware](#event-middleware)
- [Error Safety in Handlers](#error-safety-in-handlers)
- [Performance Characteristics](#performance-characteristics)
- [Patterns and Recipes](#patterns-and-recipes)
- [Implementation Notes](#implementation-notes)

---

## Core Concepts

### Pub/Sub Model

The event system implements the **publish/subscribe** pattern:

- **Publishers** call `ab::events::emit EVENT [args...]` — they do not know who is listening
- **Subscribers** call `ab::events::on EVENT HANDLER` — they do not know who fires the event
- Decoupling: modules and plugins can react to events without direct references to each other

### Internal Storage

Handler lists are stored in an associative array `_AB_EVENTS`:

```
_AB_EVENTS[MODULE_LOADED] = "handler1 handler2 handler3"
_AB_EVENTS[BOOT_COMPLETE] = "my_init_handler"
_AB_EVENTS[ERROR_THROWN]  = "notify_slack error_log"
```

When an event is emitted, each handler function is called in registration order.

### Available After Boot

The event system is a runtime subsystem (Layer 2) — it is always available without any
`ab::import` call:

```bash
source astrabash.sh   # loads events.sh as part of kernel

# Available immediately:
ab::events::on "MY_EVENT" my_handler
ab::events::emit "MY_EVENT" "arg1"
```

---

## API Reference

### Subscribe

```bash
# Subscribe: call HANDLER whenever EVENT fires
# HANDLER receives event arguments as $1, $2, etc.
ab::events::on EVENT_NAME HANDLER_FUNCTION

# Example:
ab::events::on "BOOT_COMPLETE" my_post_boot_handler
ab::events::on "ERROR_THROWN" send_error_to_slack
ab::events::on "MODULE_LOADED" track_import_time
```

### Unsubscribe

```bash
# Unsubscribe a specific handler from an event
ab::events::off EVENT_NAME HANDLER_FUNCTION

# Example:
ab::events::off "MODULE_LOADED" track_import_time
```

**Important:** Always unsubscribe in plugin `on_deactivate()` to prevent handler leaks.

### Emit (Synchronous)

```bash
# Fire event synchronously — all handlers run before emit returns
ab::events::emit EVENT_NAME [arg1 arg2 ...]

# Example:
ab::events::emit "BOOT_COMPLETE"                         # no args
ab::events::emit "MODULE_LOADED" "str"                   # one arg
ab::events::emit "ERROR_THROWN" "Connection refused" "1" # two args
ab::events::emit "MY_APP_EVENT" "payload_data"
```

**Synchronous behavior:** All registered handlers are called in order before `emit` returns.
The emitter blocks until all handlers complete.

### Emit Async

```bash
# Fire event asynchronously — returns immediately, handlers run in background
ab::events::emit_async EVENT_NAME [args...]

# Example (non-blocking notification):
ab::events::emit_async "DEPLOY_COMPLETE" "${env}" "${version}"
```

**Use with care:** async handlers cannot return values to the emitter, and errors in async
handlers are invisible without explicit error handling in the handler.

### One-Time Subscription

```bash
# Subscribe, auto-unsubscribe after first fire
ab::events::once EVENT_NAME HANDLER_FUNCTION

# Example: init that should run exactly once after boot
init_database_pool() {
  ab::import store
  ab::store::set "db_pool_ready" "1"
  ab::log::info "Database pool initialized"
}
ab::events::once "BOOT_COMPLETE" init_database_pool
# init_database_pool runs once when BOOT_COMPLETE fires, then is unregistered
```

### Wait For Event

```bash
# Block current execution until EVENT fires (or timeout)
ab::events::wait_for EVENT_NAME [TIMEOUT_SECS]

# Returns: 0 if event fired, 1 if timeout
# Example: wait for another process to signal readiness
ab::events::wait_for "WORKER_READY" 30
echo "Worker is ready!"
```

### List Handlers

```bash
# Print all registered handlers for an event
ab::events::list EVENT_NAME

ab::events::list "MODULE_LOADED"
# Output: handler1 handler2 handler3
```

### Clear Handlers

```bash
# Remove all handlers for an event
ab::events::clear EVENT_NAME

# CAREFUL: this removes ALL handlers, including those registered by plugins
```

---

## Built-in Runtime Events

These events are fired automatically by AstraBash's own runtime:

| Event | Args | When | Who Fires |
|---|---|---|---|
| `BOOT_START` | — | Very first line of `kernel.sh` | `kernel.sh` |
| `BOOT_COMPLETE` | — | After all 14 subsystems + plugins loaded | `kernel.sh` |
| `MODULE_LOADED` | `module_id` | After each successful `ab::import` | `autoload.sh` |
| `ERROR_THROWN` | `message` `exit_code` | On `ab::error::throw` | `error.sh` |
| `PLUGIN_ACTIVATED` | `plugin_id` | After each plugin's `on_activate()` | `plugin.sh` |
| `PLUGIN_DEACTIVATED` | `plugin_id` | After each plugin's `on_deactivate()` | `plugin.sh` |

### Subscribing to Built-in Events

```bash
# React to boot completion
on_boot() {
  ab::log::info "System ready. Starting application..."
  start_background_workers
}
ab::events::on "BOOT_COMPLETE" on_boot

# React to module loading (e.g., for timing/audit)
on_module() {
  local module="$1"
  printf '%s: loaded module=%s\n' "$(date -u +%H:%M:%S)" "${module}" >> /var/log/modules.log
}
ab::events::on "MODULE_LOADED" on_module

# React to errors (e.g., for error reporting)
on_error() {
  local message="$1"
  local code="${2:-1}"
  send_to_error_tracker "${message}" "${code}"
}
ab::events::on "ERROR_THROWN" on_error
```

---

## Event Handler Signatures

Handler functions receive the event's arguments as positional parameters:

```bash
# BOOT_COMPLETE: no args
on_boot() {
  # no args
  ab::log::info "Boot complete"
}
ab::events::on "BOOT_COMPLETE" on_boot

# MODULE_LOADED: arg1 = module_id
on_module_loaded() {
  local module_id="$1"
  ab::log::debug "Module loaded: ${module_id}"
}
ab::events::on "MODULE_LOADED" on_module_loaded

# ERROR_THROWN: arg1 = message, arg2 = exit_code
on_error() {
  local message="$1"
  local exit_code="${2:-1}"
  ab::log::error "Error [${exit_code}]: ${message}"
}
ab::events::on "ERROR_THROWN" on_error

# Custom event with multiple args
on_request() {
  local method="$1"
  local path="$2"
  local status="$3"
  ab::log::info "${method} ${path} → ${status}"
}
ab::events::on "HTTP_REQUEST" on_request

# Emitting with multiple args
ab::events::emit "HTTP_REQUEST" "GET" "/api/users" "200"
```

---

## Synchronous vs Asynchronous Dispatch

### Synchronous (`emit`)

```
ab::events::emit "MY_EVENT" "arg1"
   │
   ├── call handler1("arg1")    ← blocks until handler1 returns
   ├── call handler2("arg1")    ← blocks until handler2 returns
   └── call handler3("arg1")    ← blocks until handler3 returns
   
   emit returns after ALL handlers complete
```

**Use when:**
- Handlers produce results that the emitter needs
- Handlers must complete before the program continues
- Order of execution matters
- Most cases — synchronous is the safe default

### Asynchronous (`emit_async`)

```
ab::events::emit_async "MY_EVENT" "arg1"
   │
   └── spawn background job:
       ├── call handler1("arg1")
       ├── call handler2("arg1")
       └── call handler3("arg1")

   emit_async returns immediately (background job runs later)
```

**Use when:**
- Handlers do slow I/O (network calls, file writes) that should not block
- Handlers are fire-and-forget (e.g., telemetry, notifications)
- Handlers do not need to affect the emitter's behavior

---

## One-Time Subscriptions

`ab::events::once` is a subscription that automatically removes itself after the first fire:

```bash
# Pattern: expensive initialization that runs exactly once
initialize_expensive_resource() {
  ab::log::info "Initializing connection pool..."
  # This only runs once, even if BOOT_COMPLETE fires multiple times
  create_connection_pool
}
ab::events::once "BOOT_COMPLETE" initialize_expensive_resource

# Pattern: wait for a module to be loaded, then act
on_json_loaded() {
  ab::log::debug "JSON module now available — loading config"
  load_json_config "${CONFIG_FILE}"
}
ab::events::once "MODULE_LOADED" on_json_loaded
# Note: fires on the FIRST module loaded, not specifically "json"
# For specific module: check the arg inside the handler
```

### Targeted Once Pattern

```bash
# Wait for a specific module to load
on_json_loaded() {
  local module="$1"
  [[ "${module}" == "json" ]] || return 0   # ignore other modules
  load_json_config "${CONFIG_FILE}"
  # Handler stays registered — it's not a "once" in this case
}
ab::events::on "MODULE_LOADED" on_json_loaded
```

---

## Waiting for Events

`ab::events::wait_for` blocks execution until an event fires or a timeout is reached:

```bash
# Wait up to 30 seconds for a "ready" event
if ab::events::wait_for "SERVER_READY" 30; then
  ab::log::success "Server is ready"
else
  ab::log::fatal "Server did not become ready within 30 seconds"
fi
```

### Cross-Process Wait Pattern

For cross-process signaling, combine event wait with the lock subsystem or filesystem flags:

```bash
# Process 1: signal readiness by writing a file + emitting event
touch /tmp/worker_ready
ab::events::emit "WORKER_READY"

# Process 2: poll for the file (since events don't cross processes)
until [[ -f /tmp/worker_ready ]]; do
  sleep 0.5
done
ab::log::info "Worker is ready"
```

---

## Custom Events

Define your own events for application-level communication:

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import log

# ── Define event names as constants (prevents typos) ────────────────────────
readonly EVT_REQUEST_START="APP_REQUEST_START"
readonly EVT_REQUEST_END="APP_REQUEST_END"
readonly EVT_ERROR="APP_REQUEST_ERROR"
readonly EVT_CACHE_HIT="APP_CACHE_HIT"

# ── Handlers ─────────────────────────────────────────────────────────────────
on_request_start() {
  local req_id="$1" method="$2" path="$3"
  ab::log::info "[${req_id}] ${method} ${path} started"
}

on_request_end() {
  local req_id="$1" status="$2" duration_ms="$3"
  if [[ "${status}" -lt 400 ]]; then
    ab::log::success "[${req_id}] → ${status} (${duration_ms}ms)"
  else
    ab::log::warn "[${req_id}] → ${status} (${duration_ms}ms)"
  fi
}

on_request_error() {
  local req_id="$1" message="$2"
  ab::log::error "[${req_id}] ERROR: ${message}"
}

# ── Subscribe ─────────────────────────────────────────────────────────────────
ab::events::on "${EVT_REQUEST_START}" on_request_start
ab::events::on "${EVT_REQUEST_END}"   on_request_end
ab::events::on "${EVT_ERROR}"         on_request_error

# ── Application code ──────────────────────────────────────────────────────────
handle_request() {
  local method="$1" path="$2"
  local req_id="req-${RANDOM}"
  local start_ms; start_ms="$(ab::compat::hrtime_ms)"

  ab::events::emit "${EVT_REQUEST_START}" "${req_id}" "${method}" "${path}"

  local status=200
  process_request "${method}" "${path}" || status=$?

  local duration=$(( $(ab::compat::hrtime_ms) - start_ms ))
  ab::events::emit "${EVT_REQUEST_END}" "${req_id}" "${status}" "${duration}"
}
```

---

## Event Middleware

Middleware functions are called before each handler dispatch:

```bash
# Middleware receives: event_name handler_name args...
my_middleware() {
  local event="$1" handler="$2"; shift 2
  ab::log::debug "[event-bus] ${event} → ${handler}($*)"
}
ab::events::use_middleware my_middleware

# Now every handler call is logged:
ab::events::emit "MY_EVENT" "arg"
# → [event-bus] MY_EVENT → my_handler(arg)
```

**Performance note:** Middleware adds ~0.5ms per handler dispatch. Use only in development/debug.

---

## Error Safety in Handlers

Handler errors are caught and do not propagate to the emitter:

```bash
bad_handler() {
  exit 1   # This does NOT kill the event dispatch loop
}

ab::events::on "MY_EVENT" bad_handler

# safe_handler still runs even though bad_handler failed
safe_handler() {
  ab::log::info "I still run"
}
ab::events::on "MY_EVENT" safe_handler

ab::events::emit "MY_EVENT"
# bad_handler exits 1 → caught, logged
# safe_handler runs normally
```

**Best practice:** Use `|| true` in handlers for operations that might fail:

```bash
my_handler() {
  send_metric "${1:-}" || true    # don't kill the event loop on network error
  ab::log::info "handled" || true
}
```

---

## Performance Characteristics

| Operation | Time |
|---|---|
| `ab::events::on` (subscribe) | ~0.2ms |
| `ab::events::off` (unsubscribe) | ~0.2ms |
| `ab::events::emit` (0 handlers) | ~0.05ms |
| `ab::events::emit` (1 handler) | ~0.3ms |
| `ab::events::emit` (5 handlers) | ~1.2ms |
| `ab::events::emit` × 1000 (1 handler) | ~300ms |
| `ab::events::once` (subscribe) | ~0.3ms |
| `ab::events::wait_for` (poll interval) | ~100ms per poll |

**Optimization:** Keep event handler counts low on frequently-fired events (e.g., `MODULE_LOADED`)
to avoid multiplying latency.

---

## Patterns and Recipes

### Application Lifecycle

```bash
# Structured application lifecycle using events
on_start() {
  ab::log::info "Application starting..."
  load_config
}

on_ready() {
  ab::log::success "Application ready"
}

on_shutdown() {
  ab::log::info "Shutting down..."
  flush_logs
  close_connections
}

ab::events::on "BOOT_COMPLETE"     on_start
ab::events::once "APP_READY"       on_ready
ab::signal::on EXIT                on_shutdown
```

### Request Tracing

```bash
# Trace request IDs through the event system
trace_id=""

set_trace() { trace_id="$1"; }
get_trace() { printf '%s' "${trace_id}"; }

ab::events::on "REQUEST_START" set_trace
# All subsequent handlers can call get_trace() to get the current request ID
```

### Fan-Out Pattern

```bash
# Single event, multiple independent handlers
on_user_created() {
  local user_id="$1" email="$2"
  # Each handler is independent
}

ab::events::on "USER_CREATED" send_welcome_email
ab::events::on "USER_CREATED" create_default_projects
ab::events::on "USER_CREATED" log_to_analytics
ab::events::on "USER_CREATED" notify_admin

# One emit triggers all four handlers
ab::events::emit "USER_CREATED" "user-123" "alice@example.com"
```

### Conditional Subscription

```bash
# Only subscribe in non-test environments
if [[ "${TESTING:-0}" != "1" ]]; then
  ab::events::on "ERROR_THROWN" send_to_sentry
fi

# Only subscribe if a capability is available
if ab::capability::has notify; then
  ab::events::on "ERROR_THROWN" notify_desktop_user
fi
```

---

## Implementation Notes

### Handler Deduplication

Registering the same handler twice for the same event is a no-op — the handler is only added
once per event:

```bash
ab::events::on "MY_EVENT" my_handler
ab::events::on "MY_EVENT" my_handler   # no-op — already registered
# Result: my_handler fires exactly once when MY_EVENT fires
```

### Handler Order

Handlers fire in registration order. First registered = first called.

### Process Isolation

Events are process-local. They are NOT shared between separate shell processes. If you start
a background job with `$()` or `&`, that job has its own event system state:

```bash
ab::events::on "MY_EVENT" my_handler   # registered in THIS process

(
  # This subshell has its own events state
  ab::events::emit "MY_EVENT"   # my_handler does NOT fire here
)
```

For cross-process communication, use files, sockets, or the store module.

### Thread Safety

Shell is single-threaded. Event handlers are never called concurrently — they always run
one at a time in the calling process.
