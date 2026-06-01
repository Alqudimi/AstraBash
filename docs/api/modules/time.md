# time — Time and Date

The `time` module provides date/time parsing, formatting, arithmetic, duration handling, timezone operations, and scheduling utilities.

```bash
ab::import time
```

---

## Current Time

### `ab::time::now`

Print the current Unix timestamp (seconds since epoch).

```bash
NOW="$(ab::time::now)"
```

### `ab::time::now_ms`

Print current time in milliseconds.

```bash
START="$(ab::time::now_ms)"
do_work
ELAPSED=$(( $(ab::time::now_ms) - START ))
ab::log::info "Elapsed: $(ab::time::format_duration_ms "${ELAPSED}")"
```

### `ab::time::now_ns`

Print current time in nanoseconds (requires `date` with `%N` support).

### `ab::time::date [FORMAT]`

Print the current date/time in a given format. Default: `%Y-%m-%d %H:%M:%S`.

```bash
ab::time::date                      # → 2026-05-31 14:22:00
ab::time::date "%Y%m%d"             # → 20260531
ab::time::date "%H:%M:%S"           # → 14:22:00
ab::time::date "%Y-%m-%dT%H:%M:%SZ" # → ISO 8601
ab::time::date "%A, %B %d %Y"       # → Saturday, May 31 2026
```

---

## Parsing

### `ab::time::parse DATETIME_STRING [FORMAT]`

Parse a date/time string to Unix timestamp.

```bash
TS="$(ab::time::parse "2026-05-31 14:22:00")"
TS="$(ab::time::parse "2026-05-31T14:22:00Z" "%Y-%m-%dT%H:%M:%SZ")"
TS="$(ab::time::parse "May 31, 2026" "%B %d, %Y")"
```

### `ab::time::from_iso8601 STRING`

Parse an ISO 8601 string.

```bash
TS="$(ab::time::from_iso8601 "2026-05-31T14:22:00Z")"
TS="$(ab::time::from_iso8601 "2026-05-31T14:22:00+05:00")"
```

---

## Formatting

### `ab::time::format TIMESTAMP [FORMAT]`

Format a Unix timestamp.

```bash
ab::time::format "${TS}" "%Y-%m-%d"            # → 2026-05-31
ab::time::format "${TS}" "%H:%M:%S"            # → 14:22:00
ab::time::format "${TS}" "%A"                  # → Saturday
ab::time::format "${TS}" "%B %d, %Y %H:%M:%S" # → May 31, 2026 14:22:00
```

### `ab::time::to_iso8601 TIMESTAMP`

Format as ISO 8601.

```bash
ab::time::to_iso8601 "${TS}"   # → 2026-05-31T14:22:00Z
```

### `ab::time::to_rfc2822 TIMESTAMP`

Format for email/HTTP headers.

```bash
ab::time::to_rfc2822 "${TS}"   # → Sat, 31 May 2026 14:22:00 +0000
```

### `ab::time::human TIMESTAMP`

Format as human-readable relative time.

```bash
ab::time::human "${OLD_TS}"   # → "3 hours ago", "2 days ago", "just now"
```

---

## Arithmetic

### `ab::time::add TIMESTAMP AMOUNT UNIT`

Add time to a timestamp. Units: `seconds`, `minutes`, `hours`, `days`, `weeks`, `months`, `years`.

```bash
TOMORROW="$(ab::time::add "$(ab::time::now)" 1 days)"
NEXT_HOUR="$(ab::time::add "$(ab::time::now)" 1 hours)"
IN_30MIN="$(ab::time::add "$(ab::time::now)" 30 minutes)"
```

### `ab::time::sub TIMESTAMP AMOUNT UNIT`

Subtract time.

```bash
YESTERDAY="$(ab::time::sub "$(ab::time::now)" 1 days)"
LAST_WEEK="$(ab::time::sub "$(ab::time::now)" 7 days)"
```

### `ab::time::diff TS1 TS2 [UNIT]`

Calculate the difference between two timestamps.

```bash
DIFF="$(ab::time::diff "${START}" "${END}" seconds)"
DIFF="$(ab::time::diff "${START}" "${END}" minutes)"
DIFF="$(ab::time::diff "${START}" "${END}" hours)"
```

### `ab::time::elapsed START_TS`

Print seconds elapsed since START_TS.

```bash
START="$(ab::time::now)"
do_long_work
ELAPSED="$(ab::time::elapsed "${START}")"
ab::log::info "Work took ${ELAPSED}s"
```

---

## Comparison

### `ab::time::is_before TS1 TS2`

Exit 0 if TS1 < TS2.

```bash
DEADLINE="$(ab::time::parse "2026-12-31 23:59:59")"
ab::time::is_before "$(ab::time::now)" "${DEADLINE}" || \
  ab::log::fatal "Deadline has passed!"
```

### `ab::time::is_after TS1 TS2`

Exit 0 if TS1 > TS2.

### `ab::time::is_between TS START END`

Exit 0 if TS is within the range [START, END].

### `ab::time::is_expired TS`

Exit 0 if the timestamp is in the past.

```bash
if ab::time::is_expired "${TOKEN_EXPIRY}"; then
  ab::log::warn "Token has expired — refreshing"
  refresh_token
fi
```

---

## Duration Formatting

### `ab::time::format_duration SECONDS`

Format a number of seconds as a human-readable duration.

```bash
ab::time::format_duration 3661    # → 1h 1m 1s
ab::time::format_duration 90      # → 1m 30s
ab::time::format_duration 45      # → 45s
ab::time::format_duration 3600    # → 1h
```

### `ab::time::format_duration_ms MILLISECONDS`

Format milliseconds.

```bash
ab::time::format_duration_ms 5432    # → 5.4s
ab::time::format_duration_ms 75000   # → 1m 15s
```

---

## Calendar Utilities

### `ab::time::year [TIMESTAMP]`

Print the year (current time if no timestamp).

```bash
YEAR="$(ab::time::year)"
```

### `ab::time::month [TIMESTAMP]`

Print the month number (1–12).

### `ab::time::day [TIMESTAMP]`

Print the day of the month (1–31).

### `ab::time::hour [TIMESTAMP]`

Print the hour (0–23).

### `ab::time::minute [TIMESTAMP]`

Print the minute (0–59).

### `ab::time::day_of_week [TIMESTAMP]`

Print the day of the week: `monday`, `tuesday`, etc.

### `ab::time::is_weekday [TIMESTAMP]`

Exit 0 if the timestamp is a weekday (Mon–Fri).

```bash
ab::time::is_weekday || ab::log::warn "Running on a weekend"
```

### `ab::time::is_weekend [TIMESTAMP]`

Exit 0 if Saturday or Sunday.

### `ab::time::days_in_month YEAR MONTH`

Print the number of days in the given month.

```bash
ab::time::days_in_month 2024 2   # → 29 (2024 is a leap year)
```

---

## Timezones

### `ab::time::timezone`

Print the system timezone.

```bash
ab::time::timezone   # → UTC, America/New_York, etc.
```

### `ab::time::convert TIMESTAMP FROM_TZ TO_TZ`

Convert a timestamp between timezones.

```bash
UTC_TS="$(ab::time::now)"
NY_TS="$(ab::time::convert "${UTC_TS}" "UTC" "America/New_York")"
```

---

## Scheduling / Rate Limiting

### `ab::time::sleep_until TIMESTAMP`

Sleep until the given timestamp.

```bash
NEXT_RUN="$(ab::time::add "$(ab::time::now)" 1 hours)"
ab::time::sleep_until "${NEXT_RUN}"
```

### `ab::time::throttle NAME INTERVAL_SECS`

Rate-limit an operation. Returns immediately if called too soon.

```bash
# Don't send more than 1 alert per 5 minutes
if ab::time::throttle "alert_${SERVICE}" 300; then
  ab::notify::error "Service Down" "${SERVICE}"
fi
```

---

## Production Example: Scheduled Backup

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import time log file

BACKUP_DIR="/backups"
SOURCE_DIR="/var/data"
RETENTION_DAYS=30

TIMESTAMP="$(ab::time::date "%Y%m%d_%H%M%S")"
BACKUP_NAME="backup_${TIMESTAMP}.tar.gz"

ab::log::info "Starting backup: ${BACKUP_NAME}"
START="$(ab::time::now_ms)"

tar -czf "${BACKUP_DIR}/${BACKUP_NAME}" "${SOURCE_DIR}"

ELAPSED="$(ab::time::format_duration_ms "$(( $(ab::time::now_ms) - START ))")"
ab::log::success "Backup complete in ${ELAPSED}"

# Clean up old backups
CUTOFF="$(ab::time::sub "$(ab::time::now)" "${RETENTION_DAYS}" days)"
DELETED=0

while IFS= read -r backup_file; do
  FILE_TS="$(ab::file::mtime "${backup_file}")"
  if ab::time::is_before "${FILE_TS}" "${CUTOFF}"; then
    ab::file::delete "${backup_file}"
    DELETED=$(( DELETED + 1 ))
  fi
done < <(ab::file::glob "${BACKUP_DIR}/backup_*.tar.gz")

ab::log::info "Deleted ${DELETED} old backups (older than ${RETENTION_DAYS} days)"
```

---

## See Also

- [format module](../index.md#format) — `format::duration_s`, `format::duration_ms`
- [store module](../index.md#store) — TTL-based key caching with time expiry
- [task module](../index.md#task) — async scheduling
