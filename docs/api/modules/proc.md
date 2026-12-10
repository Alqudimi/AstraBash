# proc — Process Management

The `proc` module provides process inspection, management, resource monitoring, and job control utilities.

```bash
ab::import proc
```

---

## Process Inspection

### `ab::proc::list [OPTIONS]`

List running processes.

```bash
ab::proc::list                         # all processes
ab::proc::list --user "$(whoami)"      # current user's processes
ab::proc::list --name "nginx"          # by name
ab::proc::list --pid 1234              # by PID
```

### `ab::proc::find NAME`

Print PIDs of processes matching the name.

```bash
PIDS="$(ab::proc::find nginx)"
while IFS= read -r pid; do
  ab::log::info "nginx PID: ${pid}"
done <<< "${PIDS}"
```

### `ab::proc::exists PID`

Exit 0 if process with PID exists.

```bash
ab::proc::exists "${WORKER_PID}" || ab::log::warn "Worker has died"
```

### `ab::proc::is_running NAME`

Exit 0 if at least one process with the given name is running.

```bash
ab::proc::is_running nginx || ab::log::fatal "nginx is not running"
```

### `ab::proc::count NAME`

Print the number of running processes with the given name.

```bash
WORKERS="$(ab::proc::count worker)"
ab::log::info "Active workers: ${WORKERS}"
```

### `ab::proc::pid_of NAME`

Print the PID of the first matching process.

```bash
NGINX_PID="$(ab::proc::pid_of nginx)"
```

### `ab::proc::pids_of NAME`

Print all matching PIDs (one per line).

### `ab::proc::name_of PID`

Print the process name for a PID.

```bash
ab::proc::name_of "$$"   # → bash
```

### `ab::proc::cmd_of PID`

Print the full command line for a PID.

```bash
ab::proc::cmd_of "${PID}"
```

### `ab::proc::user_of PID`

Print the user running the process.

```bash
USER="$(ab::proc::user_of "${PID}")"
```

### `ab::proc::parent_of PID`

Print the parent PID (PPID).

### `ab::proc::children_of PID`

Print all child PIDs (one per line).

---

## Resource Usage

### `ab::proc::cpu_pct PID`

Print CPU usage percentage for a process.

```bash
CPU="$(ab::proc::cpu_pct "${PID}")"
ab::log::info "CPU: ${CPU}%"
```

### `ab::proc::mem_bytes PID`

Print RSS memory usage in bytes.

```bash
MEM="$(ab::proc::mem_bytes "${PID}")"
ab::log::info "Memory: $(ab::format::bytes "${MEM}")"
```

### `ab::proc::mem_pct PID`

Print memory usage as a percentage of total RAM.

### `ab::proc::open_files PID`

Print the number of open file descriptors.

```bash
FDS="$(ab::proc::open_files "${PID}")"
if [[ "${FDS}" -gt 1000 ]]; then
  ab::log::warn "High FD count: ${FDS} (limit check recommended)"
fi
```

### `ab::proc::threads PID`

Print the number of threads.

### `ab::proc::uptime_secs PID`

Print how long the process has been running in seconds.

```bash
UPTIME="$(ab::proc::uptime_secs "${PID}")"
ab::log::info "Uptime: $(ab::time::format_duration "${UPTIME}")"
```

---

## Signals

### `ab::proc::signal PID SIGNAL`

Send a signal to a process.

```bash
ab::proc::signal "${PID}" SIGHUP    # reload config
ab::proc::signal "${PID}" SIGTERM   # graceful shutdown
ab::proc::signal "${PID}" SIGKILL   # force kill
```

### `ab::proc::terminate PID [TIMEOUT]`

Send SIGTERM, then SIGKILL after timeout.

```bash
ab::proc::terminate "${PID}" 10   # 10s grace period
```

### `ab::proc::kill_all NAME [SIGNAL]`

Kill all processes matching a name.

```bash
ab::proc::kill_all "zombie-worker" SIGTERM
```

### `ab::proc::reload NAME`

Send SIGHUP to all processes matching a name (reload config).

```bash
ab::proc::reload nginx
```

---

## Job Control

### `ab::proc::background CMD [ARGS...]`

Run a command in the background and print the PID.

```bash
PID="$(ab::proc::background long_running_task)"
ab::log::info "Task running as PID ${PID}"
```

### `ab::proc::wait_for PID [TIMEOUT]`

Wait for a process to exit.

```bash
ab::proc::wait_for "${PID}" 60
EXIT_CODE=$?
ab::log::info "Process exited with: ${EXIT_CODE}"
```

### `ab::proc::wait_any PIDS...`

Wait for any one of the given PIDs to exit. Prints the finished PID.

```bash
DONE_PID="$(ab::proc::wait_any "${PID1}" "${PID2}" "${PID3}")"
```

### `ab::proc::wait_all PIDS...`

Wait for all PIDs to exit.

```bash
ab::proc::wait_all "${PID1}" "${PID2}" "${PID3}"
```

---

## PID Files

### `ab::proc::pidfile_write PATH PID`

Write a PID file.

```bash
ab::proc::pidfile_write /var/run/myapp.pid "$$"
```

### `ab::proc::pidfile_read PATH`

Read PID from a file.

```bash
PID="$(ab::proc::pidfile_read /var/run/myapp.pid)"
```

### `ab::proc::pidfile_valid PATH`

Exit 0 if PID file exists and the process is running.

```bash
if ab::proc::pidfile_valid /var/run/myapp.pid; then
  ab::log::fatal "myapp is already running"
fi
```

### `ab::proc::pidfile_cleanup PATH`

Remove PID file if the process is no longer running.

```bash
ab::proc::pidfile_cleanup /var/run/myapp.pid
```

### `ab::proc::lock_pid PATH`

Singleton process guard: atomically claim `PATH` as this process's pid file. Records the *real* current process id (`${BASHPID:-${$}}` — inside subshells and command substitutions this is the actual running process, not the parent shell). Exit behaviour:

- File absent, or present but stale (process dead) → claim it, exit 0.
- File present and its process is alive → throw `GENERIC` ("Process already running") and exit 1.

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import proc

ab::proc::lock_pid /var/run/myjob.pid || { echo "another instance is running"; exit 1; }
trap 'ab::proc::release_pid /var/run/myjob.pid' EXIT
# … only one instance ever reaches this point …
```

### `ab::proc::release_pid PATH`

Remove the pid file claimed by `ab::proc::lock_pid`.

```bash
ab::proc::release_pid /var/run/myjob.pid
```

---

## Limits & Priority

### `ab::proc::nice PID [VALUE]`

Get or set the nice value (priority) of a process.

```bash
ab::proc::nice "${PID}" 10   # lower priority
ab::proc::nice "${PID}"      # get current value
```

### `ab::proc::renice PID VALUE`

Change priority of a running process.

```bash
ab::proc::renice "${BACKGROUND_TASK_PID}" 19   # lowest priority
```

---

## Monitoring Loop

### `ab::proc::monitor NAME INTERVAL_SECS CALLBACK`

Continuously monitor a process and call CALLBACK if it stops.

```bash
on_crash() {
  local name="$1"
  ab::log::error "Process '${name}' crashed — restarting"
  start_service "${name}"
}

ab::proc::monitor nginx 5 on_crash
```

---

## Production Example: Service Guardian

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import proc log notify time

SERVICE="my-api"
START_CMD="./bin/api-server"
MAX_RESTARTS=5
RESTART_COUNT=0
RESTART_WINDOW=300   # 5 minutes

start_service() {
  ab::log::info "Starting ${SERVICE}..."
  $START_CMD &
  PID=$!
  ab::proc::pidfile_write "/var/run/${SERVICE}.pid" "${PID}"
  ab::log::success "${SERVICE} started (PID ${PID})"
}

on_crash() {
  RESTART_COUNT=$(( RESTART_COUNT + 1 ))
  ab::log::error "${SERVICE} crashed (restart ${RESTART_COUNT}/${MAX_RESTARTS})"
  ab::notify::error "${SERVICE} crashed" "Restart attempt ${RESTART_COUNT}"

  if [[ "${RESTART_COUNT}" -ge "${MAX_RESTARTS}" ]]; then
    ab::log::fatal "Too many restarts — giving up"
    ab::notify::error "${SERVICE} down" "Max restarts reached"
    exit 1
  fi

  ab::sys::sleep 2
  start_service
}

start_service

while true; do
  PID="$(ab::proc::pidfile_read "/var/run/${SERVICE}.pid")"

  if ! ab::proc::exists "${PID}"; then
    on_crash
  else
    CPU="$(ab::proc::cpu_pct "${PID}")"
    MEM="$(ab::format::bytes "$(ab::proc::mem_bytes "${PID}")")"
    ab::log::debug "${SERVICE}: CPU=${CPU}% MEM=${MEM}"
  fi

  ab::sys::sleep 5
done
```

---

## See Also

- [task module](../index.md#task) — high-level async job management
- [sys module](sys.md) — system-level process control
- [lock module](../index.md#lock) — preventing duplicate process spawns
