# log — Structured Logging

The `log` module provides structured, leveled logging with colored output, multiple formats, and optional file output.

```bash
ab::import log
```

---

## Log Levels

| Level | Function | Color | Use when |
|---|---|---|---|
| `trace` | `ab::log::trace` | gray | Very verbose internal details |
| `debug` | `ab::log::debug` | cyan | Debugging information |
| `info` | `ab::log::info` | white | Normal operational messages |
| `success` | `ab::log::success` | green | Operation succeeded |
| `warn` | `ab::log::warn` | yellow | Warning — potential issue |
| `error` | `ab::log::error` | red | Error — something failed |
| `fatal` | `ab::log::fatal` | bold red | Fatal error — exits immediately |

Control which levels appear:
```bash
export AB_LOG_LEVEL=debug   # show debug and above
export AB_LOG_LEVEL=warn    # show only warn, error, fatal
```

---

## Basic Logging

```bash
ab::log::trace   "Low-level: value=${val}"
ab::log::debug   "Debug: connecting to ${DB_HOST}:${DB_PORT}"
ab::log::info    "Starting backup process"
ab::log::success "Backup complete: 3.2 GB saved"
ab::log::warn    "Disk usage at 78%"
ab::log::error   "Connection refused: ${DB_HOST}"
ab::log::fatal   "Cannot continue: no write access to ${LOG_DIR}"
# fatal exits immediately with code 1
```

---

## Structured Output

### `ab::log::section TITLE`

Print a section header.

```bash
ab::log::section "Deployment"
# → ── Deployment ─────────────────────────────────────
```

### `ab::log::step N TOTAL MESSAGE`

Print a numbered step.

```bash
ab::log::step 1 5 "Lint code"
ab::log::step 2 5 "Run tests"
ab::log::step 3 5 "Build image"
# → [1/5] Lint code
# → [2/5] Run tests
# → [3/5] Build image
```

### `ab::log::field KEY VALUE`

Print a key-value pair.

```bash
ab::log::field "Host"    "web-01.prod.example.com"
ab::log::field "Version" "v2.3.0"
ab::log::field "Status"  "healthy"
# →   Host:    web-01.prod.example.com
# →   Version: v2.3.0
# →   Status:  healthy
```

---

## Log Formats

### Pretty (default)

```
 ✔ Backup complete: 3.2 GB saved
 ⚠ Disk usage at 78%
 ✖ Connection refused: db-host
```

### JSON (for log aggregators)

```bash
export AB_LOG_FORMAT=json
ab::log::info "Backup complete"
# → {"level":"info","message":"Backup complete","ts":"2026-05-31T14:22:01Z","pid":12345}
```

### Plain (for CI/CD)

```bash
export AB_LOG_FORMAT=plain
ab::log::info "Backup complete"
# → [INFO] Backup complete
```

---

## File Logging

```bash
export AB_LOG_FILE="/var/log/myapp/deploy.log"
ab::log::info "Deploy started"
# → Writes to both stderr AND /var/log/myapp/deploy.log
```

---

## Log Context

```bash
# Add context to all log messages in a scope
ab::log::push_context "deploy:production"
ab::log::info "Starting..."  # → [deploy:production] Starting...
ab::log::pop_context
```

---

## Conditional Logging

```bash
# Only log in debug mode
ab::log::is_debug && ab::log::debug "Detailed trace: ${val}"

# Log with level check
ab::log::at_level warn && {
  ab::log::warn "This only prints if log level >= warn"
}
```

---

## Production Example

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import log time

ab::log::section "Deployment Pipeline"
START="$(ab::time::now_ms)"

STEPS=("lint" "test" "build" "push" "deploy")
TOTAL="${#STEPS[@]}"

for i in "${!STEPS[@]}"; do
  STEP="${STEPS[${i}]}"
  ab::log::step "$(( i + 1 ))" "${TOTAL}" "${STEP}"

  if run_step "${STEP}"; then
    ab::log::success "  ${STEP} completed"
  else
    ab::log::error "  ${STEP} FAILED"
    ab::log::fatal "Pipeline aborted at step: ${STEP}"
  fi
done

ELAPSED="$(( $(ab::time::now_ms) - START ))"
ab::log::section "Complete"
ab::log::success "All steps passed in $((ELAPSED / 1000))s"
```

---

## See Also

- [color module](color.md) — raw ANSI color functions
- [ansi module](ansi.md) — terminal escape sequences
- [progress module](progress.md) — progress bars (uses log internally)
