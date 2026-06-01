# log — Advanced Logging Patterns

This page supplements the [main log API reference](../index.md#log) with advanced patterns for structured logging, log rotation, log aggregation, and CI/CD integration.

---

## Structured Logging

### JSON Output Mode

Enable JSON log output for structured log aggregation:

```bash
ab::import log

# Enable JSON output
export AB_LOG_FORMAT=json
source astrabash.sh   # or set before sourcing

ab::log::info "Server started" '{"port":8080,"env":"prod"}'
# Output:
# {"level":"INFO","ts":"2026-05-31T14:22:00Z","msg":"Server started","port":8080,"env":"prod"}
```

### Key-Value Fields

Append structured fields to any log message:

```bash
ab::log::info "Request processed" \
  "duration_ms=45" \
  "user_id=42" \
  "status=200"
# Output: [INFO] Request processed duration_ms=45 user_id=42 status=200
```

---

## Log Contexts

```bash
ab::import log

# Add a persistent context tag to all log messages
ab::log::push_context "deployment"

ab::log::info "Starting"
# → [INFO][deployment] Starting

ab::log::push_context "api-gateway"
ab::log::info "Configured"
# → [INFO][deployment][api-gateway] Configured

ab::log::pop_context
ab::log::info "Moving to next service"
# → [INFO][deployment] Moving to next service

ab::log::pop_context
```

---

## Log Levels Reference

```bash
# Level hierarchy (lowest to highest):
# debug < info < success < warn < error < fatal

# Set minimum level
ab::log::set_level debug     # show everything
ab::log::set_level info      # hide debug (default)
ab::log::set_level warn      # only warn, error, fatal
ab::log::set_level error     # only error and fatal

# Check current level
LEVEL="$(ab::log::get_level)"

# Temporarily suppress all output
ab::log::set_level fatal
run_noisy_command
ab::log::set_level info   # restore
```

---

## Multiple Output Targets

```bash
# Log to file AND stderr
ab::log::set_file "/var/log/deploy.log"
ab::log::add_file "/var/log/all.log"    # also write to second file

# Log to file ONLY (silence stderr)
AB_LOG_STDERR=0 source astrabash.sh
ab::log::set_file "/var/log/deploy.log"

# Log to multiple files with different levels
ab::log::set_file "/var/log/deploy.log"           # all levels
ab::log::add_file "/var/log/errors.log" error     # errors only
ab::log::add_file "/var/log/debug.log"  debug     # debug+ (verbose)
```

---

## Log Rotation

```bash
ab::import log

# Rotate when file exceeds 10MB
ab::log::set_file "/var/log/app.log"
ab::log::set_max_size "10MB"

# Or rotate by count
ab::log::set_max_files 5   # keep 5 rotated files

# Rotate manually
ab::log::rotate
# Renames: app.log → app.log.1 → app.log.2 ...
```

---

## Timestamps

```bash
# Enable timestamps on all messages
export AB_LOG_TIMESTAMPS=1
ab::log::info "This has a timestamp"
# → [2026-05-31 14:22:00] [INFO] This has a timestamp

# Custom timestamp format
export AB_LOG_TIMESTAMP_FORMAT="%Y-%m-%dT%H:%M:%S"
ab::log::info "ISO timestamp"
# → [2026-05-31T14:22:00] [INFO] ISO timestamp
```

---

## CI Integration

```bash
# GitHub Actions — fold output into collapsible groups
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  ab::log::set_format github_actions
fi
# Output:
# ::group::Section Title
# ::notice::Info message
# ::warning::Warn message
# ::error::Error message
# ::endgroup::

# GitLab CI — section markers
if [[ "${GITLAB_CI:-}" == "true" ]]; then
  ab::log::set_format gitlab_ci
fi
```

---

## Performance: Disable in Tests

```bash
# In test files: silence all logs for cleaner test output
AB_LOG_LEVEL=fatal

# Or capture logs for assertion
AB_LOG_FILE="/tmp/test-output.log"
AB_LOG_STDERR=0

run_function_under_test

grep -q "expected message" /tmp/test-output.log && _t_ok "log message correct"
```

---

## Thread-Safe Logging

When multiple background tasks write to the same log file:

```bash
ab::import log lock

log_safe() {
  ab::lock::with "log-write" ab::log::info "$@"
}

# In parallel tasks — all writes are mutex-protected
ab::task::run_async bash -c '
  for i in {1..10}; do
    log_safe "Task 1: step $i"
  done
'
```

---

## See Also

- [log module basics](../index.md#log) — core API reference
- [color module](color.md) — custom log colors
- [lock module](../index.md#lock) — concurrent log writes
