# notify — Desktop Notifications

The `notify` module sends desktop notifications across platforms with automatic backend selection.

```bash
ab::import notify
```

**Backend selection (auto-detected in order):**
1. `notify-send` (Linux/GNOME)
2. `osascript` (macOS)
3. `terminal-notifier` (macOS alternative)
4. `kdialog` (KDE)
5. No-op fallback (silently skips if none available)

---

## Sending Notifications

### `ab::notify::send TITLE [BODY] [OPTIONS...]`

Send a notification with optional urgency and icon.

```bash
ab::notify::send "Build Complete" "All tests passed in 42s"
ab::notify::send "Error" "Deployment failed" --urgency critical
```

### `ab::notify::info TITLE [BODY]`

Send an info notification (normal urgency).

```bash
ab::notify::info "Backup Complete" "3.2 GB saved to S3"
```

### `ab::notify::success TITLE [BODY]`

Send a success notification.

```bash
ab::notify::success "Deploy Complete" "v2.3.0 deployed to production"
```

### `ab::notify::warn TITLE [BODY]`

Send a warning notification.

```bash
ab::notify::warn "Disk Space" "Only 10% free on /var"
```

### `ab::notify::error TITLE [BODY]`

Send a critical/error notification.

```bash
ab::notify::error "Job Failed" "Backup job timed out after 30 minutes"
```

---

## Options

| Option | Values | Description |
|---|---|---|
| `--urgency LEVEL` | `low`, `normal`, `critical` | Urgency/priority level |
| `--icon PATH` | path or icon name | Custom notification icon |
| `--timeout MS` | milliseconds | Auto-dismiss time |
| `--app NAME` | string | Sending application name |

```bash
ab::notify::send "Alert" "Server CPU high" \
  --urgency critical \
  --icon warning \
  --timeout 10000 \
  --app "MyMonitor"
```

---

## Availability

### `ab::notify::available`

Exit 0 if any notification backend is available.

```bash
if ab::notify::available; then
  ab::notify::success "Done" "Task complete"
else
  ab::log::success "Done: Task complete"
fi
```

### `ab::notify::backend`

Print the detected backend name.

```bash
BACKEND="$(ab::notify::backend)"
ab::log::debug "Notify backend: ${BACKEND}"
# → notify-send, osascript, terminal-notifier, kdialog, or none
```

---

## CI/CD Integration Pattern

```bash
# Gracefully degrade in headless environments
notify_if_available() {
  local level="$1" title="$2" body="${3:-}"
  if ab::notify::available; then
    "ab::notify::${level}" "${title}" "${body}"
  else
    ab::log::info "[notify] ${title}: ${body}"
  fi
}

# Use throughout your script
notify_if_available success "Build Complete" "All 1517 tests passed"
notify_if_available error "Deploy Failed" "API gateway unreachable"
```

---

## Wrapper for Long Operations

```bash
run_with_notification() {
  local name="$1"
  shift

  local start rc=0
  start="$(date +%s)"

  "$@" || rc=$?

  local elapsed
  elapsed="$(ab::format::duration_s "$(( $(date +%s) - start ))")"

  if [[ "${rc}" -eq 0 ]]; then
    ab::notify::success "${name}" "Completed in ${elapsed}"
  else
    ab::notify::error "${name}" "Failed (rc=${rc}) after ${elapsed}"
  fi

  return "${rc}"
}

run_with_notification "Database Backup" bash backup.sh
run_with_notification "Deploy"          bash deploy.sh production
```

---

## See Also

- [clipboard module](clipboard.md) — cross-platform clipboard operations
- [log module](../index.md#log) — structured terminal logging
