# Exit Codes Reference

Standard exit codes used throughout AstraBash.

---

## POSIX Exit Code Conventions

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | General/unspecified error |
| `2` | Misuse of shell builtins or invalid arguments |
| `126` | Command found but not executable |
| `127` | Command not found |
| `128` | Invalid exit argument (to `exit` itself) |
| `128+N` | Process killed by signal N |
| `130` | Script terminated by Ctrl+C (SIGINT, 128+2) |
| `143` | Process killed by SIGTERM (128+15) |

---

## AstraBash CLI Exit Codes

| Code | Context | Meaning |
|---|---|---|
| `0` | Any command | Success |
| `1` | Any command | General error |
| `2` | `ab <command>` | Invalid usage / bad arguments |
| `3` | `ab doctor` | Health check failed |
| `4` | `ab validate` | Manifest validation error |
| `5` | `ab test` | Test suite failed |

---

## Runtime Exit Codes

| Code | Context | Meaning |
|---|---|---|
| `0` | `ab::lock::acquire` | Lock acquired |
| `1` | `ab::lock::acquire` | Timeout — could not acquire |
| `0` | `ab::lock::is_locked` | Lock is held |
| `1` | `ab::lock::is_locked` | Lock is free |
| `0` | `ab::task::wait` | Task completed successfully |
| `N` | `ab::task::wait` | Task exit code (propagated) |
| `0` | `ab::task::is_running` | Task is currently running |
| `1` | `ab::task::is_running` | Task is not running |
| `0` | `ab::task::is_done` | Task completed successfully |
| `1` | `ab::task::is_done` | Task not done or failed |
| `0` | `ab::task::is_failed` | Task failed |
| `1` | `ab::task::is_failed` | Task did not fail |
| `0` | `ab::registry::is_loaded` | Module is loaded |
| `1` | `ab::registry::is_loaded` | Module not loaded |
| `0` | `ab::events::wait_for` | Event fired within timeout |
| `1` | `ab::events::wait_for` | Timeout — event did not fire |
| `0` | `ab::capability::has` | Capability available |
| `1` | `ab::capability::has` | Capability not available |

---

## Module Exit Codes

### `str` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::str::contains` | Substring found |
| `1` | `ab::str::contains` | Substring not found |
| `0` | `ab::str::starts_with` | String starts with prefix |
| `1` | `ab::str::starts_with` | Does not start with prefix |
| `0` | `ab::str::ends_with` | String ends with suffix |
| `1` | `ab::str::ends_with` | Does not end with suffix |

### `arr` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::arr::contains` | Element found |
| `1` | `ab::arr::contains` | Element not found |

### `math` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::math::is_even` | Number is even |
| `1` | `ab::math::is_even` | Number is odd |
| `0` | `ab::math::is_odd` | Number is odd |
| `1` | `ab::math::is_odd` | Number is even |

### `store` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::store::has` | Key exists and is not expired |
| `1` | `ab::store::has` | Key missing or expired |

### `http` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::http::get` | Request succeeded (2xx) |
| `1` | `ab::http::get` | Request failed or non-2xx |
| `0` | `ab::http::download` | Download successful |
| `1` | `ab::http::download` | Download failed |

### `notify` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::notify::available` | A notification backend is available |
| `1` | `ab::notify::available` | No backend available |

### `clipboard` module

| Code | Function | Meaning |
|---|---|---|
| `0` | `ab::clipboard::available` | A clipboard backend is available |
| `1` | `ab::clipboard::available` | No backend available |

---

## Using Exit Codes

```bash
# Test-style usage
if ab::lock::acquire "resource" 5; then
  do_work
  ab::lock::release "resource"
else
  ab::log::fatal "Could not acquire lock within 5 seconds"
fi

# With || for simple fallback
ab::store::has "cached_result" || recompute_and_cache

# Capture for later inspection
RC=0
ab::task::wait "${TID}" || RC=$?
if [[ "${RC}" -ne 0 ]]; then
  ab::log::error "Task failed with exit code ${RC}"
fi

# In test assertions
_t_true  "lock acquired"    ab::lock::acquire "test" 1
_t_false "lock not acquired" ab::lock::is_locked "other"
```

---

## Fatal vs Non-Fatal Errors

```bash
# Non-fatal — function returns non-zero but script continues
if ! ab::http::get "https://api.example.com/optional"; then
  ab::log::warn "Optional service unavailable — using defaults"
fi

# Fatal — exits the script
ab::log::fatal "Database URL is required" 2
# Script never reaches here

# Throw — fires ERROR_THROWN event, then exits
ab::error::throw "Unrecoverable state"
```
