# retry — Retry with Backoff

The `retry` module provides configurable retry logic with exponential backoff, jitter, and per-attempt callbacks. It is essential for resilient network calls, database connections, and any operation that may fail transiently.

```bash
ab::import retry
```

---

## Core API

### `ab::retry::run [OPTIONS] CMD [ARGS...]`

Run a command, retrying on failure.

**Options:**

| Option | Default | Description |
|---|---|---|
| `--max N` | `3` | Maximum number of attempts |
| `--delay SECS` | `1` | Initial delay between retries |
| `--max-delay SECS` | `60` | Maximum delay cap |
| `--backoff FACTOR` | `2` | Exponential backoff multiplier |
| `--jitter` | off | Add random jitter to delay |
| `--on-retry FN` | — | Callback: `FN attempt max_attempts exit_code` |
| `--on-fail FN` | — | Callback on final failure |
| `--on-success FN` | — | Callback on success |
| `--exit-on CODE` | — | Stop retrying if exit code matches |

```bash
# Retry curl up to 5 times, with exponential backoff
ab::retry::run --max 5 --delay 2 --backoff 2 \
  curl -sf https://api.example.com/health

# With callback
on_retry() {
  local attempt="$1" max="$2" rc="$3"
  ab::log::warn "Attempt ${attempt}/${max} failed (rc=${rc}) — retrying..."
}

ab::retry::run --max 3 --on-retry on_retry \
  ping -c 1 database.internal
```

**Return value:** Exit code of the final attempt (0 on success, last exit code on exhaustion).

---

### `ab::retry::until [OPTIONS] CMD [ARGS...]`

Retry until the command succeeds or a timeout is reached.

```bash
ab::retry::until --timeout 60 --delay 2 test -f /tmp/ready.flag

ab::retry::until --timeout 120 \
  ab::http::get https://service.internal/ready
```

**Additional options:**
- `--timeout SECS` — total time limit (0 = no limit)

---

### `ab::retry::while [OPTIONS] CMD [ARGS...]`

Retry while the command succeeds (stop on first failure or timeout).

```bash
# Keep running health check until it fails
ab::retry::while --timeout 30 --delay 1 \
  ab::http::get https://service.internal/health
```

---

## Configuration Presets

### `ab::retry::preset_network`

Apply sensible defaults for network operations:
- max: 5
- delay: 1s
- backoff: 2×
- max-delay: 30s
- jitter: on

```bash
# Use preset, then override specific values
ab::retry::preset_network
ab::retry::run --max 10 curl -sf https://api.example.com/data
```

### `ab::retry::preset_database`

Preset for database connection retries:
- max: 10
- delay: 2s
- backoff: 1.5×
- max-delay: 60s

```bash
ab::retry::preset_database
ab::retry::until psql -U myuser -c "SELECT 1" 2>/dev/null
```

### `ab::retry::preset_fast`

Preset for fast-failing services:
- max: 3
- delay: 0.1s
- backoff: 2×
- max-delay: 2s

---

## Delay Calculation

The delay between attempts follows:

```
delay_n = min(initial_delay × (backoff ^ (attempt - 1)), max_delay)
```

With `--jitter`, a random value between 0 and `delay_n / 2` is added.

| Attempt | delay=1, backoff=2 | With jitter |
|---|---|---|
| 1 | 1s | 1.0–1.5s |
| 2 | 2s | 2.0–3.0s |
| 3 | 4s | 4.0–6.0s |
| 4 | 8s | 8.0–12.0s |
| 5 | 16s | 16.0–24.0s |

---

## Callbacks

### On Retry

```bash
on_retry() {
  local attempt="$1"
  local max="$2"
  local exit_code="$3"
  local delay="$4"

  ab::log::warn "[attempt ${attempt}/${max}] Exit code ${exit_code} — waiting ${delay}s"
}

ab::retry::run --max 5 --on-retry on_retry deploy_service
```

### On Final Failure

```bash
on_fail() {
  local total_attempts="$1"
  local last_exit_code="$2"

  ab::log::error "All ${total_attempts} attempts failed (last rc=${last_exit_code})"
  ab::notify::error "Deployment Failed" "Service could not start after ${total_attempts} attempts"
  exit 1
}

ab::retry::run --max 5 --on-fail on_fail start_service
```

### On Success

```bash
on_success() {
  local attempt="$1"
  ab::log::success "Succeeded on attempt ${attempt}"
}

ab::retry::run --max 3 --on-success on_success check_health
```

---

## Exit Code Filtering

Stop retrying on specific exit codes:

```bash
# Stop retrying on authentication error (exit 401) — no point retrying
ab::retry::run --max 5 --exit-on 401 \
  curl -sf -H "Authorization: Bearer ${TOKEN}" https://api.example.com/resource
```

---

## Integration with Task Module

```bash
ab::import task retry

# Run retried operation as an async task
retry_with_async() {
  ab::retry::run --max 3 "$@"
}

ab::task::run_async retry_with_async curl -sf https://api-1.example.com
TID1="${_AB_TASK_LAST_ID}"

ab::task::run_async retry_with_async curl -sf https://api-2.example.com
TID2="${_AB_TASK_LAST_ID}"

ab::task::wait "${TID1}"
ab::task::wait "${TID2}"
```

---

## Production Example: Service Health Check Loop

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import retry log notify

SERVICES=("auth-service" "data-service" "api-gateway")
BASE_URL="https://internal.example.com"

check_service() {
  local name="$1"
  local url="${BASE_URL}/${name}/health"

  on_retry() {
    ab::log::warn "[${name}] Health check failed (attempt $1/$2) — retrying in ${4}s"
  }

  on_fail() {
    ab::log::error "[${name}] All health checks failed"
    ab::notify::error "Service Down" "${name} is not responding"
    return 1
  }

  ab::retry::run \
    --max 10 \
    --delay 3 \
    --backoff 1.5 \
    --max-delay 30 \
    --jitter \
    --on-retry on_retry \
    --on-fail on_fail \
    ab::http::get "${url}"
}

for service in "${SERVICES[@]}"; do
  check_service "${service}" && ab::log::success "[${service}] Healthy"
done
```

---

## See Also

- [task module](../index.md#task) — async execution of retried operations
- [http module](../index.md#http) — HTTP client used in network retry scenarios
- [log module](../index.md#log) — logging retry attempts
