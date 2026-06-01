# watch — File System Watching

The `watch` module monitors files and directories for changes, executing callbacks when events occur.

```bash
ab::import watch
```

---

## Watching Files

### `ab::watch::file FILE CALLBACK`

Watch a file for changes. Calls CALLBACK when the file is modified.

```bash
on_config_change() {
  local file="$1"
  ab::log::info "Config changed: ${file} — reloading..."
  reload_config "${file}"
}

ab::watch::file "/etc/myapp/config.ini" on_config_change
```

### `ab::watch::file_once FILE CALLBACK [TIMEOUT]`

Watch until a change occurs (or timeout), then stop.

```bash
# Wait for a signal file to appear
on_signal() { ab::log::info "Signal received!"; }
ab::watch::file_once "/tmp/start-signal" on_signal 60
```

---

## Watching Directories

### `ab::watch::dir DIR CALLBACK [EVENTS...]`

Watch a directory for changes. CALLBACK receives (event, file_path).

Events: `create`, `modify`, `delete`, `rename` (default: all)

```bash
on_file_event() {
  local event="$1" path="$2"
  ab::log::info "[${event}] ${path}"

  case "${event}" in
    create|modify)
      [[ "${path}" == *.sh ]] && shellcheck "${path}"
      ;;
    delete)
      ab::log::warn "Deleted: ${path}"
      ;;
  esac
}

ab::watch::dir "/var/data/uploads" on_file_event create modify
```

### `ab::watch::dir_recursive DIR CALLBACK [EVENTS...]`

Recursively watch a directory and all subdirectories.

```bash
ab::watch::dir_recursive "/src" on_source_change modify
```

---

## Polling Mode

When `inotifywait` (Linux) or `fsevents` (macOS) aren't available, the module falls back to polling:

### `ab::watch::set_poll_interval MS`

Set the polling interval in milliseconds (default: 500ms).

```bash
ab::watch::set_poll_interval 1000   # check every second
ab::watch::set_poll_interval 100    # check 10x per second
```

---

## Controlling Watchers

### `ab::watch::stop FILE_OR_DIR`

Stop watching a specific path.

```bash
ab::watch::stop "/etc/myapp/config.ini"
```

### `ab::watch::stop_all`

Stop all active watchers.

```bash
trap 'ab::watch::stop_all' EXIT
```

### `ab::watch::list`

List all currently watched paths.

### `ab::watch::is_watching FILE_OR_DIR`

Exit 0 if currently watching the path.

---

## Debouncing

Prevent rapid-fire callbacks when many changes happen at once:

### `ab::watch::set_debounce PATH MS`

Debounce callbacks for PATH by MS milliseconds.

```bash
# Don't call reload_config more than once per 2 seconds
ab::watch::file "/etc/myapp/config.ini" reload_config
ab::watch::set_debounce "/etc/myapp/config.ini" 2000
```

---

## Backend Detection

```bash
ab::log::info "Watch backend: ${AB_CAP_WATCH}"
# → inotifywait (Linux), fsevents (macOS), or poll (fallback)
```

---

## Production Example: Auto-Reload Dev Server

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import watch task log

SERVER_PID=""

start_server() {
  ab::task::run_async bash -c 'exec myapp serve --port 8080'
  SERVER_PID="${_AB_TASK_LAST_ID}"
  ab::log::success "Server started"
}

restart_server() {
  local event="$1" path="$2"
  ab::log::info "[${event}] ${path} — restarting server"
  ab::task::kill "${SERVER_PID}" 2>/dev/null || true
  sleep 0.5
  start_server
}

trap 'ab::watch::stop_all; ab::task::kill_all' EXIT INT TERM

ab::log::section "Dev Server (auto-reload)"

# Start server
start_server

# Watch for changes with 500ms debounce
ab::watch::dir_recursive "./src" restart_server modify create delete
ab::watch::set_debounce "./src" 500

# Block main process
ab::log::info "Watching ./src for changes... (Ctrl+C to stop)"
wait
```

---

## See Also

- [task module](task.md) — watch + async task patterns
- [file module](file.md) — file operations triggered by watch events
- [signal module](../../wiki/Runtime-API-Reference.md#signal) — POSIX signal handling
