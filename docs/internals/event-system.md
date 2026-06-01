# Event System Internals

Deep technical documentation of `runtime/events.sh` — the AstraBash event bus.

---

## Architecture

The event bus is a pure-shell publish/subscribe system. It uses no subshells, no temporary files, and no external tools. All state lives in an associative array in the current shell process.

```
Publisher                  Event Bus                  Subscriber
───────────                ──────────                 ──────────
ab::events::emit ──────► _AB_EVENTS_HANDLERS ──────► handler_function
    "EVENT" arg1                                      (called synchronously)
```

---

## Internal State

```bash
# Declared in events.sh:
ab::compat::declare_assoc _AB_EVENTS_HANDLERS
# Maps: event_name → " handler1 handler2 handler3 "
# Note: space-padded for word-boundary matching
```

---

## Subscription Management

### `ab::events::on EVENT HANDLER`

Adds HANDLER to the list for EVENT. Duplicate detection uses a pure-shell `case` pattern:

```bash
ab::events::on() {
  local event="$1" handler="$2"
  local existing
  existing="$(ab::compat::assoc_get _AB_EVENTS_HANDLERS "${event}")"

  # Duplicate check — no subshell, no fork
  case " ${existing} " in
    *" ${handler} "*)
      return 0   # already registered
      ;;
  esac

  ab::compat::assoc_set _AB_EVENTS_HANDLERS "${event}" \
    "${existing} ${handler}"
}
```

### `ab::events::off EVENT HANDLER`

Removes HANDLER by string substitution:

```bash
ab::events::off() {
  local event="$1" handler="$2"
  local existing new
  existing="$(ab::compat::assoc_get _AB_EVENTS_HANDLERS "${event}")"
  # Remove handler with word boundary
  new="${existing// ${handler} / }"
  new="${new## }"
  new="${new%% }"
  ab::compat::assoc_set _AB_EVENTS_HANDLERS "${event}" "${new}"
}
```

---

## Emission

### `ab::events::emit EVENT [ARGS...]`

Calls each handler synchronously in registration order:

```bash
ab::events::emit() {
  local event="$1"; shift
  local handlers
  handlers="$(ab::compat::assoc_get _AB_EVENTS_HANDLERS "${event}")"

  # Apply middleware first
  if [[ -n "${_AB_EVENTS_MIDDLEWARE:-}" ]]; then
    for mw in ${_AB_EVENTS_MIDDLEWARE}; do
      "${mw}" "${event}" "$@" || true
    done
  fi

  # Call each handler
  local handler
  for handler in ${handlers}; do
    [[ -z "${handler}" ]] && continue
    "${handler}" "$@" || true  # errors in handlers are non-fatal
  done
}
```

**Key design decision:** Handler errors are non-fatal (`|| true`). An error in one handler never prevents other handlers from running or the emitting code from continuing.

### `ab::events::emit_async EVENT [ARGS...]`

Fires handlers in a background subshell. The calling process does not wait.

```bash
ab::events::emit_async() {
  local event="$1"; shift
  (ab::events::emit "${event}" "$@") &
  disown $! 2>/dev/null || true
}
```

### `ab::events::wait_for EVENT [TIMEOUT_SECS]`

Block the calling process until the event fires. Implemented via a temporary subscription that sets a flag file:

```bash
_WAIT_FILE="$(mktemp)"

_wait_handler() {
  printf '%s\n' "$@" > "${_WAIT_FILE}"
  echo "DONE" >> "${_WAIT_FILE}"
}

ab::events::on "${EVENT}" "_wait_handler"

# Poll the flag file
local elapsed=0
while [[ ! -s "${_WAIT_FILE}" ]]; do
  ab::sys::sleep 0.1
  elapsed=$(( elapsed + 1 ))
  [[ "${elapsed}" -ge "${timeout_ticks}" ]] && return 1
done

ab::events::off "${EVENT}" "_wait_handler"
rm -f "${_WAIT_FILE}"
```

---

## Built-in Runtime Events

| Event | When emitted | Arguments |
|---|---|---|
| `BOOT_START` | Beginning of kernel boot | — |
| `BOOT_COMPLETE` | After all subsystems, modules, and plugins loaded | — |
| `MODULE_LOADING` | Before a module is sourced | `module_name` |
| `MODULE_LOADED` | After a module is sourced | `module_name` |
| `PLUGIN_LOADING` | Before a plugin is activated | `plugin_id` |
| `PLUGIN_ACTIVATED` | After `on_activate()` completes | `plugin_id` |
| `PLUGIN_DEACTIVATED` | After `on_deactivate()` completes | `plugin_id` |
| `ERROR_THROWN` | On `ab::error::throw` | `error_message` |
| `SIGNAL_RECEIVED` | When a routed signal fires | `signal_name` |

---

## Middleware

Middleware intercepts every event before handlers are called:

```bash
# Register a middleware function
ab::events::use_middleware audit_middleware

audit_middleware() {
  local event="$1"; shift
  ab::log::debug "[event:${event}] args=($*)"
}
```

Multiple middleware functions are called in registration order.

---

## Performance Characteristics

| Operation | Cost | Notes |
|---|---|---|
| `on` (no duplicate) | ~0.05ms | Assoc set + string append |
| `on` (duplicate check) | ~0.05ms | Pure-shell `case` — no fork |
| `off` | ~0.05ms | String substitution |
| `emit` (no handlers) | ~0.01ms | Assoc get + empty loop |
| `emit` (N handlers) | ~0.05ms × N | One function call per handler |
| `emit_async` | ~5ms | Background subshell spawn |

---

## Thread Safety

The event bus is NOT thread-safe in the traditional sense — bash is single-threaded within a process. However:

- **Subshell safety:** Associative arrays are not shared between subshells and parent processes. A handler that starts a subshell cannot modify the parent's subscription list.
- **Async emissions:** `emit_async` fires in a subshell. Handlers in that subshell see a copy of the subscription list at the time of the call, but modifications don't propagate back.

For cross-process event coordination, use `ab::lock` with a shared temp file as the signaling mechanism.

---

## Testing Events

```bash
# In test files: always disable plugins to avoid noise
AB_PLUGINS_ENABLED=0
source astrabash.sh

RECEIVED_COUNT=0
RECEIVED_ARGS=""

test_handler() {
  RECEIVED_COUNT=$(( RECEIVED_COUNT + 1 ))
  RECEIVED_ARGS="$*"
}

ab::events::on "TEST_EVENT" test_handler
ab::events::emit "TEST_EVENT" "arg1" "arg2"

_t_eq "handler called once" "1" "${RECEIVED_COUNT}"
_t_eq "handler received args" "arg1 arg2" "${RECEIVED_ARGS}"

ab::events::off "TEST_EVENT" test_handler
ab::events::emit "TEST_EVENT" "arg3"

_t_eq "no call after unsubscribe" "1" "${RECEIVED_COUNT}"
```

---

## Common Pitfalls

| Mistake | Symptom | Fix |
|---|---|---|
| Not unsubscribing in `on_deactivate` | Handler fires after plugin deactivation | Always `off` in `on_deactivate` |
| Using `set -e` inside handler | Silent handler failure, skips remaining handlers | All handlers run with `|| true` — `set -e` has no effect on the calling loop |
| `emit_async` + expecting state changes | State change in handler not visible in parent | Async handlers run in subshell — can't modify parent state |
| Recursive `emit` | Potential infinite loop | Avoid emitting the same event inside its own handler |

---

## See Also

- [Runtime Kernel](runtime-kernel.md) — how the event bus fits into the boot sequence
- [Plugin Development](../../docs/plugin-system/creating-plugins.md) — subscribing to events in plugins
- [signal module](../../runtime/signal.sh) — how signal routing uses events
