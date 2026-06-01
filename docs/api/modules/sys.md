# sys — System Management

The `sys` module provides low-level system management utilities: process control, resource limits, signal handling helpers, system calls, and runtime environment inspection.

```bash
ab::import sys
```

---

## Process Management

### `ab::sys::pid`

Print the current process ID.

```bash
ab::log::info "PID: $(ab::sys::pid)"
```

### `ab::sys::ppid`

Print the parent process ID.

### `ab::sys::pid_exists PID`

Exit 0 if a process with that PID is running.

```bash
ab::sys::pid_exists "${WORKER_PID}" || ab::log::warn "Worker died"
```

### `ab::sys::pid_name PID`

Print the process name for a given PID.

```bash
ab::sys::pid_name "$$"   # → bash
```

### `ab::sys::kill PID [SIGNAL]`

Send a signal to a process. Default: SIGTERM.

```bash
ab::sys::kill "${PID}"
ab::sys::kill "${PID}" SIGKILL
ab::sys::kill "${PID}" SIGHUP   # reload config
```

### `ab::sys::kill_wait PID [TIMEOUT_SECS]`

Send SIGTERM and wait for the process to exit. Sends SIGKILL after timeout.

```bash
ab::sys::kill_wait "${PID}" 10   # graceful 10s, then force-kill
```

### `ab::sys::wait_for_pid PID [TIMEOUT_SECS]`

Block until a process exits or timeout.

```bash
ab::sys::wait_for_pid "${PID}" 30
```

---

## Resource Limits

### `ab::sys::get_ulimit RESOURCE`

Print current ulimit for a resource. Resources: `files`, `procs`, `stack`, `core`, `mem`.

```bash
MAX_FILES="$(ab::sys::get_ulimit files)"
ab::log::info "Max open files: ${MAX_FILES}"
```

### `ab::sys::set_ulimit RESOURCE VALUE`

Set a resource limit for the current shell and child processes.

```bash
ab::sys::set_ulimit files 65536
```

### `ab::sys::memory_usage_bytes`

Print current process RSS in bytes.

```bash
MEM="$(ab::sys::memory_usage_bytes)"
ab::log::info "Memory: $(ab::format::bytes "${MEM}")"
```

---

## Executable Discovery

### `ab::sys::which CMD`

Print full path to an executable, or empty string if not found.

```bash
JQ="$(ab::sys::which jq)"
if [[ -n "${JQ}" ]]; then
  ab::log::info "jq found at: ${JQ}"
fi
```

### `ab::sys::has_cmd CMD`

Exit 0 if a command is available in PATH.

```bash
ab::sys::has_cmd jq       || ab::log::warn "jq not installed — using fallback"
ab::sys::has_cmd shellcheck || ab::log::fatal "shellcheck required"
```

### `ab::sys::require_cmd CMD [MESSAGE]`

Fatal error if command is not available.

```bash
ab::sys::require_cmd git "Git is required. Install: apt-get install git"
ab::sys::require_cmd jq
```

### `ab::sys::cmd_version CMD [ARGS...]`

Print the version of a command.

```bash
ab::sys::cmd_version git "--version"   # → git version 2.39.0
ab::sys::cmd_version bash "--version" | head -1
```

---

## Environment

### `ab::sys::env_list`

Print all environment variables (name=value pairs).

```bash
ab::sys::env_list | grep "^AB_"
```

### `ab::sys::path_list`

Print PATH entries (one per line).

```bash
while IFS= read -r dir; do
  ab::log::info "PATH entry: ${dir}"
done < <(ab::sys::path_list)
```

### `ab::sys::path_add DIR [POSITION]`

Add a directory to PATH. Position: `prepend` (default) or `append`.

```bash
ab::sys::path_add "$HOME/.local/bin"
ab::sys::path_add "/opt/mytools/bin" append
```

### `ab::sys::path_contains DIR`

Exit 0 if the directory is in PATH.

```bash
ab::sys::path_contains "$HOME/.local/bin" || ab::sys::path_add "$HOME/.local/bin"
```

---

## Timing

### `ab::sys::timestamp`

Print current Unix timestamp (seconds).

```bash
START="$(ab::sys::timestamp)"
do_work
ELAPSED=$(( $(ab::sys::timestamp) - START ))
```

### `ab::sys::timestamp_ms`

Print current Unix timestamp in milliseconds.

```bash
START="$(ab::sys::timestamp_ms)"
# ...
ELAPSED_MS=$(( $(ab::sys::timestamp_ms) - START ))
ab::log::info "Elapsed: $(ab::format::duration_ms "${ELAPSED_MS}")"
```

### `ab::sys::date [FORMAT]`

Print formatted date. Default format: `%Y-%m-%d %H:%M:%S`.

```bash
ab::sys::date                    # → 2026-05-31 14:22:00
ab::sys::date "%Y%m%d"           # → 20260531
ab::sys::date "%Y-%m-%dT%H:%M:%SZ"  # → ISO 8601
```

---

## Temporary Files

### `ab::sys::tmpdir`

Print the system temp directory (`/tmp` on Linux, `$TMPDIR` on macOS).

```bash
WORK="$(ab::sys::tmpdir)/my-script.$$"
mkdir -p "${WORK}"
```

### `ab::sys::mktemp [TEMPLATE]`

Create a temp file and print its path.

```bash
TMP="$(ab::sys::mktemp)"
ab::sys::mktemp "prefix.XXXXXX"
```

### `ab::sys::mktemp_dir [TEMPLATE]`

Create a temp directory.

```bash
TMPDIR="$(ab::sys::mktemp_dir)"
```

---

## Script Utilities

### `ab::sys::script_dir`

Print the directory containing the currently running script (Bash + Zsh compatible).

```bash
SCRIPT_DIR="$(ab::sys::script_dir)"
source "${SCRIPT_DIR}/lib/helpers.sh"
```

### `ab::sys::script_path`

Print the full path of the currently running script.

### `ab::sys::is_interactive`

Exit 0 if the shell is interactive.

```bash
if ab::sys::is_interactive; then
  ab::log::info "Interactive session"
else
  ab::log::disable_color
fi
```

### `ab::sys::is_sourced`

Exit 0 if the current script is being sourced (not executed).

```bash
ab::sys::is_sourced || ab::log::fatal "This file must be sourced, not executed"
```

### `ab::sys::bash_version`

Print the Bash version as `MAJOR.MINOR.PATCH`.

```bash
if [[ "$(ab::sys::bash_version_major)" -lt 5 ]]; then
  ab::log::warn "Bash 5+ recommended for optimal performance"
fi
```

### `ab::sys::bash_version_major`

Print the Bash major version integer.

---

## System Calls

### `ab::sys::nproc`

Print the number of available CPU cores (alias for `os::cpu_count`).

```bash
ab::task::set_max_jobs "$(ab::sys::nproc)"
```

### `ab::sys::sleep SECONDS`

Sleep for SECONDS (supports fractional).

```bash
ab::sys::sleep 0.5
ab::sys::sleep 2
```

### `ab::sys::reboot [DELAY_SECS]`

Reboot the system after optional delay.

```bash
ab::os::is_root || ab::log::fatal "Root required for reboot"
ab::sys::reboot 30
```

---

## Production Example: System Health Check

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import sys os log format

ab::log::section "System Health Report — $(ab::sys::date)"

# Check required tools
REQUIRED_CMDS=("curl" "git" "jq" "awk" "sed")
for cmd in "${REQUIRED_CMDS[@]}"; do
  if ab::sys::has_cmd "${cmd}"; then
    ab::log::info "  ✔ ${cmd} ($(ab::sys::which "${cmd}"))"
  else
    ab::log::error "  ✖ ${cmd} — NOT FOUND"
  fi
done

# Resource check
FREE_DISK="$(ab::os::disk_free /)"
FREE_MEM="$(ab::os::free_memory)"
LOAD="$(ab::os::load_average)"

ab::log::info "Free disk: $(ab::format::bytes "${FREE_DISK}")"
ab::log::info "Free memory: $(ab::format::bytes "${FREE_MEM}")"
ab::log::info "Load average: ${LOAD}"

# Warnings
[[ "${FREE_DISK}" -lt 1073741824 ]] && \
  ab::log::warn "LOW DISK: less than 1GB free"

ab::log::success "Health check complete"
```

---

## See Also

- [os module](os.md) — OS detection and distribution info
- [proc module](proc.md) — process inspection
- [log module](../index.md#log) — output and logging
