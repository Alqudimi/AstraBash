# Error Codes Reference

Named error codes and error message patterns in AstraBash.

---

## Error Code Format

AstraBash uses descriptive error messages rather than numeric error codes in most cases. When `ab::error::throw` is called, it:

1. Logs the error message to stderr
2. Fires the `ERROR_THROWN` event with the message
3. Exits with the given code (default 1)

---

## Module-Specific Error Messages

### Import Errors

| Error Message | Cause | Solution |
|---|---|---|
| `ab::import: module 'X' not found` | Module not in autoload map | Run `bash bin/ab generate` |
| `ab::import: circular dependency detected: A → B → A` | Circular dep in manifests | Fix `AB_MODULE_DEPS` |
| `ab::import: required command 'X' not found` | `AB_MODULE_REQUIRES` not met | Install the required command |
| `ab::require: module 'X' not found` | Module doesn't exist | Check module ID spelling |

### Lock Errors

| Error Message | Cause | Solution |
|---|---|---|
| `ab::lock::acquire: timeout after Ns on lock 'X'` | Lock held by another process | Increase timeout or investigate holder |
| `ab::lock::release: lock 'X' not held by this process` | Wrong process releasing | Check lock ownership |
| `ab::lock::acquire: AB_LOCK_DIR not set or not writable` | Lock dir doesn't exist | `mkdir -p "${AB_LOCK_DIR}"` |

### Task Errors

| Error Message | Cause | Solution |
|---|---|---|
| `_AB_TASK_LAST_ID: unbound variable` | `run_async` not called | Call `run_async` before reading |
| `ab::task::wait: unknown task ID 'X'` | Bad task ID | Use `_AB_TASK_LAST_ID` immediately |
| `ab::task::output: task 'X' has no output file` | Task state cleaned up | Call `output` before `cleanup` |

### Boot Errors

| Error Message | Cause | Solution |
|---|---|---|
| `AB_ROOT_DIR is not set or invalid` | Missing install | Set `AB_ROOT_DIR` before sourcing |
| `generated/autoload.map not found` | Map not generated | Run `bash bin/ab generate` |
| `Plugin 'X' requires AstraBash >= Y` | Old runtime | Update AstraBash |
| `Plugin 'X' dependency 'Y' not found` | Missing module | Check `AB_PLUGIN_DEPS` |

### Store/Cache Errors

| Error Message | Cause | Solution |
|---|---|---|
| `ab::store: store directory not writable` | Permissions | `chmod u+w "${AB_STORE_DIR}"` |
| `ab::cache::l2: cache directory not accessible` | Missing dir | `mkdir -p "${AB_CACHE_L2_DIR}"` |

---

## Bash-Level Errors

These come from the shell itself when `set -euo pipefail` is active:

| Error | Cause | Example |
|---|---|---|
| `bash: VARNAME: unbound variable` | `set -u` + unset variable | Missing `:-` in load guard |
| `[: too many arguments` | Unquoted expansion | `[[ ${arr[@]} ]]` |
| `bad substitution` | Invalid parameter expansion | Bash-only syntax in Zsh |
| `cannot allocate memory in static TLS block` | Preloaded library issue | Rarely seen; reload the shell |

---

## ShellCheck Warning Patterns

Common shellcheck warnings in AstraBash code and their correct resolution:

| Code | Warning | Correct Resolution |
|---|---|---|
| SC2034 | Variable unused | Add `# shellcheck disable=SC2034` for manifest vars |
| SC1090 | Can't follow source | Add `# shellcheck source=/dev/null` before `ab::import` |
| SC2154 | Variable referenced but not assigned | For output parameters — add `# shellcheck disable=SC2154` |
| SC2229 | Read by name | For `printf -v` patterns — disable SC2229 inline |
| SC2296 | Zsh-specific syntax | Add `# shellcheck disable=SC2296` for Zsh compat layer |
| SC2064 | Trap quoted early expansion | Intentional in some signal patterns — disable SC2064 inline |
| SC2155 | Declare and assign separately | `local var; var=$(cmd)` — separate for correct exit code |

---

## Error Handling API

```bash
# Throw a named error
ab::error::throw "LOCK_TIMEOUT: could not acquire 'database' within 30s" 1

# Subscribe to catch all errors
monitor_errors() {
  local err_msg="$1"
  # send to monitoring system
  curl -sf "https://monitoring.example.com/errors" \
    -d "msg=${err_msg}" &>/dev/null || true
}
ab::events::on "ERROR_THROWN" monitor_errors

# Print call stack at error
ab::signal::on SIGTERM "ab::error::stack"
```
