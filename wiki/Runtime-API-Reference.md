# Runtime API Reference

Functions available without any `ab::import` — they're runtime subsystems, always loaded.

---

## Core Runtime

```bash
ab::import <module>...     # load module(s) and their dependencies
ab::require <module>       # load module; fatal if not found
ab::loaded <module>        # exit 0 if module is loaded
```

---

## Registry (`runtime/registry.sh`)

```bash
ab::registry::mark_loaded   MODULE_ID           # mark as loaded (idempotent)
ab::registry::is_loaded     MODULE_ID           # exit 0 if loaded
ab::registry::list_modules                      # print all module IDs
ab::registry::set_exports   MODULE_ID EXPORTS   # record exported functions
ab::registry::set_deps      MODULE_ID DEPS      # record dependencies
ab::registry::stats                             # print load count (fork-free)
```

---

## Event Bus (`runtime/events.sh`)

```bash
ab::events::on            EVENT HANDLER         # subscribe
ab::events::off           EVENT HANDLER         # unsubscribe
ab::events::emit          EVENT [ARGS...]        # fire synchronously
ab::events::emit_async    EVENT [ARGS...]        # fire asynchronously
ab::events::wait_for      EVENT [TIMEOUT_SECS]  # block until event fires
ab::events::use_middleware FUNCTION              # add dispatch middleware
```

### Built-in Events
- `BOOT_START` — kernel begins
- `BOOT_COMPLETE` — all subsystems loaded
- `MODULE_LOADED MODULE_ID` — after each `ab::import`
- `ERROR_THROWN MESSAGE` — on `ab::error::throw`
- `PLUGIN_ACTIVATED PLUGIN_ID` — after plugin `on_activate`

---

## Lock (`runtime/lock.sh`)

```bash
ab::lock::acquire    NAME [TIMEOUT_SECS] [POLL_SECS]  # blocking acquire
ab::lock::release    NAME                              # release
ab::lock::is_locked  NAME                              # exit 0 if locked
ab::lock::owner      NAME                              # print holder PID
ab::lock::with       NAME CMD [ARGS...]                # RAII-style
ab::lock::with_timeout NAME TIMEOUT CMD [ARGS...]       # RAII with timeout
ab::lock::cleanup                                      # release all (current proc)
ab::lock::list                                         # name pid timestamp
```

**Config:** `export AB_LOCK_DIR="/path/to/locks"` (must be exported)

---

## Signal (`runtime/signal.sh`)

```bash
ab::signal::on    SIGNAL HANDLER     # add handler (composable)
ab::signal::off   SIGNAL HANDLER     # remove handler
ab::signal::fire  SIGNAL             # manually trigger
ab::signal::list                     # list all registered handlers
ab::signal::clear SIGNAL             # remove all handlers for signal
```

Supported signals: `EXIT`, `SIGTERM`, `SIGINT`, `SIGHUP`, `SIGUSR1`, `SIGUSR2`, `SIGPIPE`

---

## Cache (`runtime/cache.sh`)

```bash
# L1 — in-process memory
ab::cache::l1::set KEY VALUE [TTL_SECS]
ab::cache::l1::get KEY              # prints value or empty
ab::cache::l1::has KEY              # exit 0 if present
ab::cache::l1::delete KEY
ab::cache::l1::count                # number of entries (fork-free)

# L2 — filesystem (~/.cache/astrabash/)
ab::cache::l2::set KEY VALUE [TTL_SECS]
ab::cache::l2::get KEY
ab::cache::l2::has KEY
ab::cache::l2::delete KEY

# Both
ab::cache::flush                    # clear L1
ab::cache::flush_all                # clear L1 + L2
```

**Config:** `AB_CACHE_L2_DIR="/path"` (default: `~/.cache/astrabash`)

---

## Context (`runtime/context.sh`)

```bash
ab::context::push KEY VALUE         # push scoped value
ab::context::pop  KEY               # pop (restore previous)
ab::context::get  KEY               # get current value
ab::context::has  KEY               # exit 0 if set
ab::context::dump                   # print all context
```

---

## Capability (`runtime/capability.sh`)

```bash
ab::capability::has      NAME       # exit 0 if capability available
ab::capability::backend  NAME       # print backend name
ab::capability::require  NAME       # fatal if not available
ab::capability::register NAME TEST  # register custom capability
ab::capability::detect_all          # run all detection (called at boot)
```

Built-in capabilities: `json`, `http`, `hash`, `notify`, `clipboard`

---

## Compat (`runtime/compat.sh`)

```bash
# Associative arrays (cross-shell)
ab::compat::declare_assoc  NAME
ab::compat::assoc_set      NAME KEY VALUE
ab::compat::assoc_get      NAME KEY          # prints value
ab::compat::assoc_has      NAME KEY          # exit 0 if present
ab::compat::assoc_unset    NAME KEY
ab::compat::assoc_keys     NAME              # prints keys (one per line)
ab::compat::assoc_count    NAME [VAR]        # count (fork-free with VAR)

# Timing
ab::compat::hrtime_ms                        # millisecond timestamp

# Introspection
ab::compat::function_exists FNAME            # exit 0 if function defined
```

---

## Profiler (`runtime/profiler.sh`)

```bash
ab::profiler::checkpoint NAME        # record named milestone
ab::profiler::top_n [N]             # print N slowest (default 10)
ab::profiler::summary               # one-line boot summary
ab::profiler::reset                 # clear all data
ab::profiler::export                # print all data as key=value
```

**Enable:** `AB_PROFILER_ENABLED=1` before sourcing

---

## Error (`runtime/error.sh`)

```bash
ab::error::throw   MESSAGE [CODE]   # throw error; fires ERROR_THROWN event
ab::error::catch   FUNCTION         # register catch handler
ab::error::stack                    # print call stack
ab::error::context                  # print current error context
```

---

## Plugin (`runtime/plugin.sh`)

```bash
ab::plugin::register   ID           # register without activating
ab::plugin::activate   ID           # activate (calls on_activate)
ab::plugin::deactivate ID           # deactivate (calls on_deactivate)
ab::plugin::list                    # list all registered plugins
ab::plugin::is_active  ID           # exit 0 if active
```

---

## Resolver (`runtime/resolver.sh`)

```bash
ab::resolver::resolve_dep_order "mod1 mod2 mod3"   # topological sort
ab::resolver::has_cycle "mod1 mod2"                 # exit 0 if cycle
```
