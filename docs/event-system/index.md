# Event System

The AstraBash event bus enables decoupled, publish-subscribe communication between any components of a script.

---

## Core API

```bash
# Subscribe — register a handler for an event
ab::events::on "EVENT_NAME" handler_function

# Unsubscribe — remove a handler
ab::events::off "EVENT_NAME" handler_function

# Emit — fire event, call all handlers synchronously
ab::events::emit "EVENT_NAME" [args...]

# Emit async — fire and return immediately; handlers run in background
ab::events::emit_async "EVENT_NAME" [args...]

# Wait — block until event fires, with optional timeout
ab::events::wait_for "EVENT_NAME" [TIMEOUT_SECS]

# Middleware — add a function called before each handler dispatch
ab::events::use_middleware middleware_function
```

---

## Built-In Runtime Events

| Event | Args | Fired By |
|---|---|---|
| `BOOT_START` | — | `runtime/kernel.sh` at boot start |
| `BOOT_COMPLETE` | — | `runtime/kernel.sh` after all subsystems load |
| `MODULE_LOADED` | `module_id` | `runtime/autoload.sh` after each `ab::import` |
| `ERROR_THROWN` | `error_message` | `runtime/error.sh` on `ab::error::throw` |
| `PLUGIN_ACTIVATED` | `plugin_id` | `runtime/plugin.sh` after each plugin's `on_activate` |

---

## Implementation Details

### Handler Registration

```bash
ab::events::on "MY_EVENT" my_handler
```

Handlers are stored in an associative array: `_AB_EVENT_HANDLERS["MY_EVENT"]`. The same handler function can only be registered once per event — duplicates are silently ignored (no `grep` subshell used; pure `case` match).

### Synchronous Dispatch

```bash
ab::events::emit "MY_EVENT" "arg1" "arg2"
```

Calls each handler synchronously, in registration order:

```
emit("MY_EVENT", "arg1", "arg2")
  → handler1("MY_EVENT", "arg1", "arg2")
  → handler2("MY_EVENT", "arg1", "arg2")
  → [emit returns]
```

Handler errors are caught and logged to stderr but do NOT propagate to the emitter. The dispatch continues even if a handler fails.

### Asynchronous Dispatch

```bash
ab::events::emit_async "MY_EVENT" "arg1"
```

All handlers are called in a background subshell. `emit_async` returns immediately. Handlers run concurrently. Exit codes are not available to the caller.

### Wait For Event

```bash
# Block until DEPLOY_COMPLETE fires, timeout after 60 seconds
ab::events::wait_for "DEPLOY_COMPLETE" 60
```

Polls for the event using a shared state file in `/tmp`. The `emit` function writes to this file; `wait_for` polls with 100ms intervals.

---

## Common Patterns

### Lifecycle Hooks

```bash
# Setup hook on boot completion
ab::events::on "BOOT_COMPLETE" setup_my_service

setup_my_service() {
  ab::import http store
  ab::log::info "Initializing with latest config..."
  config="$(ab::http::get "https://config.example.com/latest")"
  ab::store::set "config" "${config}" 300
}
```

### Module Load Tracking

```bash
declare -a loaded_modules=()

track_loads() {
  local module="$1"
  loaded_modules+=("${module}")
}
ab::events::on "MODULE_LOADED" track_loads

# ... later ...
ab::log::info "Loaded modules: ${loaded_modules[*]}"
```

### Error Monitoring Integration

```bash
send_to_sentry() {
  local err_msg="$1"
  curl -sf "https://sentry.io/api/${SENTRY_PROJECT}/store/" \
    -H "Authorization: Sentry ${SENTRY_DSN}" \
    -H "Content-Type: application/json" \
    -d "{\"message\":\"${err_msg}\",\"level\":\"error\"}" \
    &>/dev/null || true
}
ab::events::on "ERROR_THROWN" send_to_sentry
```

### Application Events

```bash
# Define your application's event vocabulary
readonly EVT_ORDER_PLACED="ORDER_PLACED"
readonly EVT_ORDER_FULFILLED="ORDER_FULFILLED"
readonly EVT_PAYMENT_FAILED="PAYMENT_FAILED"

# Register handlers
ab::events::on "${EVT_ORDER_PLACED}"   notify_warehouse
ab::events::on "${EVT_ORDER_PLACED}"   send_confirmation_email
ab::events::on "${EVT_PAYMENT_FAILED}" alert_finance_team

# Fire events in business logic
process_order() {
  local order_id="$1"
  ab::events::emit "${EVT_ORDER_PLACED}" "${order_id}"
  # handlers run synchronously before we continue
}
```

### Middleware for Audit Logging

```bash
# All events are logged with timestamp
audit_log() {
  local event="$1"
  shift
  printf '[audit] %s %s %s\n' "$(date -Iseconds)" "${event}" "$*" \
    >> /var/log/myapp-audit.log
}
ab::events::use_middleware audit_log
```

---

## Performance Notes

- `emit` with no registered handlers: ~0.1ms
- `emit` with 10 handlers: ~1ms
- `emit_async`: ~2ms (background job + file write)
- `wait_for` poll interval: 100ms (configurable)

Event dispatch is process-local. For cross-process events, use the `store` module or lock files as a signaling mechanism.
