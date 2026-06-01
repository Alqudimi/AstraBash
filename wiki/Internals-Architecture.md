# Internals Architecture

Deep technical documentation for contributors and advanced users who want to understand how AstraBash works under the hood.

---

## Boot Sequence (Detailed)

When you `source astrabash.sh`, this is exactly what happens:

```
source astrabash.sh
    │
    ├─ 1. Double-source guard check
    │      [[ -n "${_ASTRABASH_LOADED:-}" ]] && return 0
    │
    ├─ 2. Shell detection
    │      AB_SHELL=bash or zsh
    │      Detect shell version
    │
    ├─ 3. Root dir resolution
    │      Bash: AB_ROOT_DIR via BASH_SOURCE[0]
    │      Zsh:  AB_ROOT_DIR via ${(%):-%x}
    │
    ├─ 4. Source runtime/kernel.sh
    │
    └─ runtime/kernel.sh
           │
           ├─ 4a. Source runtime/compat.sh
           │       Sets up declare_assoc, assoc_get/set/keys/count, hrtime_ms
           │
           ├─ 4b. Source runtime/registry.sh
           │       Initializes module registry assoc array
           │       Sets _AB_REG_LOADED_COUNT=0
           │
           ├─ 4c. Source runtime/cache.sh
           │       L1 (memory) + L2 (disk) cache system
           │
           ├─ 4d. Source runtime/manifest.sh
           │       Module metadata parser
           │
           ├─ 4e. Source runtime/events.sh
           │       Pub/sub event system
           │       Initializes _AB_EVENTS_HANDLERS assoc array
           │
           ├─ 4f. Source runtime/lock.sh
           │       File-based mutual exclusion (mkdir-based)
           │
           ├─ 4g. Source runtime/signal.sh
           │       POSIX signal handler registration
           │
           ├─ 4h. Source runtime/error.sh
           │       ERR trap + ab::error::throw
           │
           ├─ 4i. Source runtime/capability.sh
           │       Detect: curl/wget, uuidgen, notify-send, etc.
           │       Sets AB_CAP_* variables
           │
           ├─ 4j. Source runtime/context.sh
           │       Call stack context for error messages
           │
           ├─ 4k. Source runtime/profiler.sh  (if AB_PROFILER_ENABLED=1)
           │       Checkpoint timing, top_n, summary
           │
           ├─ 4l. Source runtime/resolver.sh
           │       Dependency resolution + topological sort
           │
           ├─ 4m. Source runtime/plugin.sh
           │       Plugin activation engine
           │
           ├─ 4n. Source runtime/autoload.sh
           │       command_not_found_handle (Bash) / _handler (Zsh)
           │       Loads autoload.map if AB_BOOT_MODE=fast|ultra
           │
           └─ 4o. Module discovery (depends on AB_BOOT_MODE)
                   ultra:  read manifests.cache (8-field format)
                   fast:   read autoload.map + register lazily
                   scan:   find + source all manifest.sh files
                   preload: fast + eager source of all modules
                   minimal: skip discovery entirely
```

---

## Module Registry Internals

The registry is built on an associative array `_AB_REG_MODULES`:

```bash
# Format of _AB_REG_MODULES entries:
# Key:   module_name
# Value: "ID:VERSION:PATH:DEPS:LAZY:LOADED:EXPORTS:TAGS"
#                                         ← 8-field format (v2.3.0+)

# Example entry for "str":
_AB_REG_MODULES["str"]="str:1.2.0:/path/to/str.sh::1:0:ab::str::trim ab::str::upper...:text string"
```

### Registry Functions

```bash
ab::registry::register NAME VERSION PATH DEPS LAZY
    → Adds entry to _AB_REG_MODULES
    → Stores in manifests.cache if AB_BOOT_MODE=ultra

ab::registry::mark_loaded NAME
    → Sets LOADED field to 1
    → Increments _AB_REG_LOADED_COUNT (no double-count)

ab::registry::is_loaded NAME
    → Returns 0 if LOADED=1

ab::registry::resolve_deps NAME
    → Calls resolver::resolve_dep_order
    → Returns topologically sorted dep list

ab::registry::list
    → Iterates _AB_REG_MODULES, prints all entries

ab::registry::loaded_count
    → Returns _AB_REG_LOADED_COUNT (no fork)
```

---

## Manifests Cache Format (v2.3.0)

The 8-field manifests.cache format:

```
# generated/manifests.cache
# Format: ID:VERSION:PATH:DEPS:LAZY:LOADED:EXPORTS:TAGS
str:1.2.0:/opt/astrabash/modules/str/str.sh::1:0:ab::str::trim ab::str::upper ab::str::lower...:text string
arr:1.1.0:/opt/astrabash/modules/arr/arr.sh:str:1:0:ab::arr::push ab::arr::pop...:array collection
task:2.0.0:/opt/astrabash/modules/task/task.sh:lock:1:0:ab::task::run_async ab::task::wait...:async concurrency
```

Fields:
1. `ID` — module identifier (lowercase)
2. `VERSION` — semver version
3. `PATH` — absolute path to module .sh file
4. `DEPS` — space-separated dependency IDs (can be empty)
5. `LAZY` — 1=lazy, 0=eager
6. `LOADED` — 1=already loaded, 0=not yet (always 0 in cache)
7. `EXPORTS` — space-separated public function names
8. `TAGS` — space-separated tags for search/filter

---

## The Compat Layer (Cross-Shell)

### Associative Arrays

The most important compat concern: Bash and Zsh have slightly different associative array behavior, and Bash 4.x with `set -u` fires `nounset` on empty arrays.

```bash
# runtime/compat.sh

ab::compat::declare_assoc() {
  local name="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # shellcheck disable=SC2296  # Zsh-specific syntax
    typeset -gA "${name}"
  else
    declare -gA "${name}"
  fi
}

ab::compat::assoc_count() {
  # The critical fix: ${#assoc[@]} with set -u on Bash 4.x
  # fires nounset BEFORE the || can rescue it.
  # Solution: temporarily disable nounset.
  local name="$1"
  local _count_var="${2:-}"

  local _count
  # shellcheck disable=SC2034
  set +u   # ← REQUIRED: guard against nounset on empty assoc in bash 4.x
  local -n _count_ref="${name}"
  _count="${#_count_ref[@]}"
  set -u   # ← restore

  if [[ -n "${_count_var}" ]]; then
    printf -v "${_count_var}" '%d' "${_count}"
  else
    printf '%d\n' "${_count}"
  fi
}
```

### High-Resolution Time

```bash
ab::compat::hrtime_ms() {
  # EPOCHREALTIME is available: Bash 5.0+, Zsh 5.4+
  if [[ -n "${EPOCHREALTIME:-}" ]]; then
    local _er="${EPOCHREALTIME}"
    printf '%d' "$(( ${_er/./} / 1000 ))"
  else
    # Fallback: date with nanoseconds (GNU date)
    date +%s%3N
  fi
}
```

---

## Event System Internals

Events use an associative array mapping event names to handler arrays:

```bash
# Internal structure:
_AB_EVENTS_HANDLERS["user.created"]="func1 func2 func3"
_AB_EVENTS_HANDLERS["deploy.complete"]="smoke_test update_metrics"

# emit: iterates the handler array and calls each function
ab::events::emit() {
  local event_name="$1"
  shift

  local handlers
  ab::compat::assoc_get _AB_EVENTS_HANDLERS "${event_name}" handlers

  local fn
  for fn in ${handlers}; do
    "${fn}" "$@"   # call each handler with original args
  done
}
```

### Async Events

```bash
ab::events::emit_async() {
  local event_name="$1"
  shift

  # Start each handler as a background task
  local handlers
  ab::compat::assoc_get _AB_EVENTS_HANDLERS "${event_name}" handlers

  for fn in ${handlers}; do
    ab::task::run_async "${fn}" "$@"
  done
}
```

---

## Lock Subsystem Internals

```
How mkdir-based mutual exclusion works:

Process A         Process B         File System
─────────         ─────────         ───────────
mkdir lock_dir    mkdir lock_dir    (concurrent attempt)
    │                 │
    ├── SUCCEEDS ──── │             /tmp/.../lock_dir/ created
    │                 └── FAILS    (mkdir is POSIX-atomic)
    │
    │                 poll loop:
    │                 while ! mkdir ...; do sleep 0.1; done
    │
    │  [do work]
    │
    rmdir lock_dir                  lock_dir removed
    │
                      mkdir SUCCEEDS
                         [do work]
                      rmdir lock_dir
```

### Lock File Structure

```
${AB_LOCK_DIR}/
  ${LOCK_NAME}/         ← atomic mkdir creates this directory
    pid                 ← owner's PID (for stale detection)
    created             ← epoch seconds (for age checks)
```

### Stale Lock Detection

```bash
ab::lock::acquire() {
  local name="$1"
  # ...
  while ! mkdir "${LOCK_DIR}/${name}" 2>/dev/null; do
    # Check for stale lock
    if [[ -f "${LOCK_DIR}/${name}/pid" ]]; then
      OWNER_PID="$(cat "${LOCK_DIR}/${name}/pid")"
      if ! kill -0 "${OWNER_PID}" 2>/dev/null; then
        # Process is dead → lock is stale → remove it
        rm -rf "${LOCK_DIR}/${name}"
        continue   # retry mkdir immediately
      fi
    fi
    sleep 0.1  # poll interval
    # ... timeout check ...
  done
  # Write PID for stale detection by others
  printf '%d' "$$" > "${LOCK_DIR}/${name}/pid"
}
```

---

## Task Engine Internals

```
ab::task::run_async my_function arg1 arg2
    │
    ├─ Increment task counter: _AB_TASK_COUNTER++
    ├─ Create task dir: /tmp/astrabash.tasks.$$/task_${ID}/
    ├─ Write state: task_${ID}/status = "running"
    │
    ├─ Start background job:
    │    {
    │      my_function arg1 arg2 > task_${ID}/stdout 2> task_${ID}/stderr
    │      RC=$?
    │      echo "${RC}" > task_${ID}/rc
    │      echo "success|failure" > task_${ID}/status
    │    } &
    │
    ├─ disown $!   ← prevent "Terminated" messages
    │
    └─ Set _AB_TASK_LAST_ID=${ID}   ← NEVER use $() to capture this

ab::task::wait TID
    │
    └─ Poll loop: while status == "running"; do sleep 0.05; done
       Read rc from task_${TID}/rc
       Return that rc
```

---

## Plugin Activation

```
AB_PLUGINS_ENABLED=1 (default)
    │
    ├─ Scan ${AB_PLUGINS_DIR}/ for plugin.manifest files
    │
    ├─ For each plugin:
    │    ├─ Check AB_PLUGIN_${NAME}_ENABLED != "0"
    │    ├─ Check dependency plugins are active
    │    ├─ Source plugin.sh
    │    └─ Call on_activate() if defined
    │
    └─ Emit "plugins.all_loaded" event
```

---

## See Also

- [Architecture Overview](../docs/architecture/overview.md) — high-level design
- [Boot Sequence](../docs/runtime/boot-sequence.md) — step-by-step boot trace
- [Module Best Practices](Module-Best-Practices.md) — how to write modules
- [Advanced Patterns](Advanced-Patterns.md) — leveraging internals
