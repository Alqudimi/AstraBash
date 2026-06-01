# Runtime Hooks and Extension Points

AstraBash exposes multiple extension points for advanced customization without modifying the core runtime.

---

## Extension Point Overview

| Extension Point | How | Use Case |
|---|---|---|
| **Events** | `ab::events::on` | React to runtime lifecycle events |
| **Plugins** | `plugins/<name>/plugin.sh` | Bundle of hooks + API at boot |
| **Custom modules** | `modules/<name>/` | Add functions to the module registry |
| **Runtime subsystem** | `runtime/<name>.sh` | Add a new core capability |
| **Boot hooks** | `AB_PRE_BOOT_HOOK`, `AB_POST_BOOT_HOOK` | Inject code around the boot sequence |
| **Profiler checkpoints** | `ab::profiler::checkpoint` | Instrument any code path |
| **Signal handlers** | `ab::signal::on` | React to OS signals |
| **Context** | `ab::context::push/pop` | Pass data through call stacks |

---

## Event System

### Subscribing to Built-In Events

```bash
# Subscribe to boot completion
my_init() {
  ab::log::info "Custom init running after boot"
  setup_my_service
}
ab::events::on "BOOT_COMPLETE" my_init

# Subscribe to module load events
track_modules() {
  local module_name="$1"
  ab::log::debug "Module loaded: ${module_name}"
}
ab::events::on "MODULE_LOADED" track_modules

# Subscribe to errors
alert_on_error() {
  local err_msg="$1"
  # Send to monitoring system
  curl -s -X POST "https://monitoring.example.com/alert" \
    -d "message=${err_msg}" &>/dev/null || true
}
ab::events::on "ERROR_THROWN" alert_on_error
```

### Custom Events

```bash
# Define and emit custom events
DEPLOYMENT_STARTED="DEPLOYMENT_STARTED"
DEPLOYMENT_COMPLETE="DEPLOYMENT_COMPLETE"

on_deploy_start() {
  local env="$1"
  ab::log::info "Deployment started: ${env}"
}

on_deploy_complete() {
  local env="$1"
  local duration="$2"
  ab::log::success "Deployed to ${env} in ${duration}ms"
}

ab::events::on "${DEPLOYMENT_STARTED}" on_deploy_start
ab::events::on "${DEPLOYMENT_COMPLETE}" on_deploy_complete

# Fire them in your deployment code
ab::events::emit "${DEPLOYMENT_STARTED}" "production"
# ... deploy ...
ab::events::emit "${DEPLOYMENT_COMPLETE}" "production" "12345"
```

### Event Middleware

```bash
# Add middleware to inspect/transform events before handlers
log_all_events() {
  local event="$1"
  local payload="$2"
  ab::log::debug "[event] ${event}: ${payload}"
}
ab::events::use_middleware log_all_events
```

### Async Events

```bash
# Fire an event without blocking for handlers
ab::events::emit_async "BACKGROUND_TASK_DONE" "${task_id}"

# Wait for a specific event
ab::events::wait_for "SERVICE_READY" 30   # timeout 30s
```

---

## Signal Handling

### Composable Trap System

The `runtime/signal.sh` subsystem provides composable trap routing — multiple handlers for the same signal, in order:

```bash
# Register cleanup handlers
cleanup_tempfiles() {
  rm -rf /tmp/myapp.*
  ab::log::info "Temp files cleaned up"
}

cleanup_locks() {
  ab::lock::cleanup
  ab::log::info "Locks released"
}

# Both handlers are called on EXIT (in registration order)
ab::signal::on EXIT cleanup_tempfiles
ab::signal::on EXIT cleanup_locks

# Handle SIGTERM gracefully
on_sigterm() {
  ab::log::warn "Received SIGTERM — graceful shutdown"
  ab::task::cancel_all
  exit 143  # 128 + 15 (SIGTERM)
}
ab::signal::on SIGTERM on_sigterm
ab::signal::on INT     on_sigterm   # also handle Ctrl+C
```

### Signal API

```bash
ab::signal::on     SIGNAL HANDLER_FUNCTION   # add handler
ab::signal::off    SIGNAL HANDLER_FUNCTION   # remove handler
ab::signal::fire   SIGNAL                    # manually trigger
ab::signal::list                             # list all registered handlers
ab::signal::clear  SIGNAL                    # remove all handlers for signal
```

### Built-In Signal Behavior

The runtime registers EXIT handlers for:
- `ab::lock::cleanup` — releases all locks held by current process
- `ab::task::cleanup` — cleans up completed task state files
- `ab::cache::flush` — flushes in-memory L1 cache (optional)

User handlers are called **after** runtime handlers.

---

## Context System

The context system passes data through call stacks without global variables:

```bash
# Push context (scoped key-value)
ab::context::push request_id "req-$(date +%s)"
ab::context::push user_id    "12345"

# Deep in the call stack:
request_id="$(ab::context::get request_id)"
user_id="$(ab::context::get user_id)"

ab::log::info "[req:${request_id}] Processing for user ${user_id}"

# Pop context (restore previous scope)
ab::context::pop request_id
ab::context::pop user_id
```

### Context with Nested Functions

```bash
process_request() {
  local req_id="$1"
  
  ab::context::push "request_id" "${req_id}"
  
  # All functions called from here can read request_id from context
  validate_input "$@"
  fetch_data "$@"
  render_response "$@"
  
  ab::context::pop "request_id"
}

# Inside fetch_data:
fetch_data() {
  local req_id
  req_id="$(ab::context::get request_id)"
  ab::log::debug "[${req_id}] Fetching data..."
}
```

---

## Profiler Checkpoints

Instrument any code path without modifying the profiler:

```bash
# Enable profiling
export AB_PROFILER_ENABLED=1
source astrabash.sh

# In your code:
ab::profiler::checkpoint "before-db-query"
# ... expensive database operation ...
ab::profiler::checkpoint "after-db-query"

ab::profiler::checkpoint "before-render"
# ... render operation ...
ab::profiler::checkpoint "after-render"

# At the end, show the top slowest operations
ab::profiler::top_n 10

# Or get a summary
ab::profiler::summary
```

### Profiler API

```bash
ab::profiler::checkpoint NAME          # record named milestone (elapsed since boot)
ab::profiler::top_n [N]               # print N slowest checkpoints (default: 10)
ab::profiler::summary                 # one-line boot summary
ab::profiler::reset                   # clear all checkpoint data
ab::profiler::export                  # print all data as key=value pairs
```

---

## Capability System

Query and extend runtime capabilities:

```bash
# Check what's available
ab::capability::has "json"          # → 0 if jq/python3 available
ab::capability::has "http"          # → 0 if curl/wget available
ab::capability::backend "json"      # → "jq" or "python3" or "bash"

# Register a custom capability
ab::capability::register "redis" "redis-cli --version >/dev/null 2>&1"
if ab::capability::has "redis"; then
  ab::log::info "Redis CLI available: $(ab::capability::backend "redis")"
fi

# Require a capability (fatal if missing)
ab::capability::require "http"   # exits with clear error if no http backend
```

### Capability-Aware Module Pattern

```bash
ab::http::get() {
  local url="$1"
  shift
  local backend
  backend="$(ab::capability::backend "http")"

  case "${backend}" in
    curl)  curl -sf "${url}" "$@" ;;
    wget)  wget -qO- "${url}" ;;
    *)     ab::log::fatal "No HTTP backend available" ;;
  esac
}
```

---

## Custom Runtime Subsystems

For advanced use cases, you can add custom subsystems that load before modules:

```bash
# runtime/mysubsystem.sh
[[ -n "${_AB_MYSUBSYSTEM_LOADED:-}" ]] && return 0
readonly _AB_MYSUBSYSTEM_LOADED=1

# Initialize at load time
_ab_mysubsystem_init() {
  ab::log::debug "[mysubsystem] Initializing..."
  # ... setup ...
}

ab::mysubsystem::do_thing() { ... }

_ab_mysubsystem_init
```

Load it from `runtime/kernel.sh` after `compat.sh` (which it depends on):

```bash
# In runtime/kernel.sh, after compat.sh:
source "${AB_ROOT_DIR}/runtime/mysubsystem.sh"
```

> **Note:** Custom subsystems in `runtime/` are loaded before modules and before `AB_BOOT_MODE` is processed. They are always available, unlike modules which require `ab::import`.
