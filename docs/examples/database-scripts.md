# Database Automation Examples

Database administration, backup, migration, and monitoring scripts using AstraBash.

---

## Example 1: Database Backup with Rotation

```bash
#!/usr/bin/env bash
# scripts/db-backup.sh — Daily database backup with rotation
set -euo pipefail
source astrabash.sh
ab::import log time notify lock file

BACKUP_DIR="${BACKUP_DIR:-/backups/postgres}"
DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5432}"
DB_USER="${DB_USER:-postgres}"
DB_NAME="${DB_NAME:?DB_NAME is required}"
KEEP_DAYS="${KEEP_DAYS:-30}"

ab::lock::acquire "db-backup-${DB_NAME}" 1800 || \
  ab::log::fatal "Another backup is already running for ${DB_NAME}"

trap 'ab::lock::release "db-backup-${DB_NAME}"' EXIT

ab::log::section "Database Backup: ${DB_NAME}"
ab::log::field "Host"      "${DB_HOST}:${DB_PORT}"
ab::log::field "User"      "${DB_USER}"
ab::log::field "Directory" "${BACKUP_DIR}"
ab::log::field "Retention" "${KEEP_DAYS} days"

# ── Create backup directory ───────────────────────────────────────────────────
mkdir -p "${BACKUP_DIR}"

TIMESTAMP="$(ab::time::format "$(ab::time::now_ms)" "%Y%m%d_%H%M%S")"
BACKUP_FILE="${BACKUP_DIR}/${DB_NAME}_${TIMESTAMP}.sql.gz"

# ── Dump ─────────────────────────────────────────────────────────────────────
ab::log::info "Starting pg_dump..."
START="$(ab::time::now_ms)"

PGPASSWORD="${DB_PASSWORD:-}" \
  pg_dump \
    --host="${DB_HOST}" \
    --port="${DB_PORT}" \
    --username="${DB_USER}" \
    --format=plain \
    --no-acl \
    --no-owner \
    "${DB_NAME}" | gzip -9 > "${BACKUP_FILE}"

ELAPSED=$(( ($(ab::time::now_ms) - START) / 1000 ))
SIZE="$(du -sh "${BACKUP_FILE}" | cut -f1)"

ab::log::success "Backup complete: ${BACKUP_FILE} (${SIZE}) in ${ELAPSED}s"

# ── Verify backup integrity ───────────────────────────────────────────────────
ab::log::info "Verifying backup integrity..."
if gzip -t "${BACKUP_FILE}"; then
  ab::log::success "Backup file is valid"
else
  ab::log::fatal "Backup file is CORRUPTED: ${BACKUP_FILE}"
fi

# ── Rotate old backups ────────────────────────────────────────────────────────
ab::log::info "Rotating backups older than ${KEEP_DAYS} days..."

REMOVED=0
while IFS= read -r old_backup; do
  rm -f "${old_backup}"
  REMOVED=$(( REMOVED + 1 ))
  ab::log::debug "Removed: ${old_backup}"
done < <(find "${BACKUP_DIR}" \
  -name "${DB_NAME}_*.sql.gz" \
  -mtime "+${KEEP_DAYS}" 2>/dev/null)

[[ "${REMOVED}" -gt 0 ]] && ab::log::info "Removed ${REMOVED} old backup(s)"

# ── Report ────────────────────────────────────────────────────────────────────
TOTAL_BACKUPS="$(find "${BACKUP_DIR}" -name "${DB_NAME}_*.sql.gz" | wc -l)"
TOTAL_SIZE="$(du -sh "${BACKUP_DIR}" | cut -f1)"

ab::log::section "Backup Summary"
ab::log::field "File"          "${BACKUP_FILE}"
ab::log::field "Size"          "${SIZE}"
ab::log::field "Duration"      "${ELAPSED}s"
ab::log::field "Total Backups" "${TOTAL_BACKUPS}"
ab::log::field "Total Size"    "${TOTAL_SIZE}"

ab::notify::success "DB Backup Complete" "${DB_NAME}: ${SIZE} in ${ELAPSED}s"
```

---

## Example 2: Migration Runner

```bash
#!/usr/bin/env bash
# scripts/db-migrate.sh — Run pending SQL migrations
set -euo pipefail
source astrabash.sh
ab::import log cli time file

ab::cli::name "db-migrate"
ab::cli::option "--dir|-d"     "Migrations directory" "MIGRATIONS_DIR" "migrations"
ab::cli::option "--dsn|-s"     "Database DSN"         "DB_DSN"
ab::cli::flag   "--dry-run|-n" "Show pending migrations without running"
ab::cli::flag   "--down|-D"    "Roll back last migration"
ab::cli::require "--dsn"
ab::cli::parse "$@"

MIGRATIONS_DIR="$(ab::cli::get --dir)"
DB_DSN="$(ab::cli::get --dsn)"
DRY_RUN="$(ab::cli::flag_set --dry-run && echo 1 || echo 0)"
ROLLBACK="$(ab::cli::flag_set --down && echo 1 || echo 0)"

# Ensure migrations table exists
psql "${DB_DSN}" -c "
  CREATE TABLE IF NOT EXISTS schema_migrations (
    version     TEXT PRIMARY KEY,
    applied_at  TIMESTAMPTZ DEFAULT NOW(),
    checksum    TEXT
  )
"

# Get applied migrations
mapfile -t APPLIED < <(psql "${DB_DSN}" -tA -c \
  "SELECT version FROM schema_migrations ORDER BY version")

# Discover migration files
mapfile -t ALL_MIGRATIONS < <(
  find "${MIGRATIONS_DIR}" -name '*.up.sql' | sort)

# Find pending
PENDING=()
for migration_file in "${ALL_MIGRATIONS[@]}"; do
  VERSION="$(basename "${migration_file}" .up.sql)"
  if ! printf '%s\n' "${APPLIED[@]}" | grep -qx "${VERSION}"; then
    PENDING+=("${migration_file}")
  fi
done

if [[ "${#PENDING[@]}" -eq 0 ]]; then
  ab::log::success "No pending migrations"
  exit 0
fi

ab::log::section "Pending Migrations: ${#PENDING[@]}"
for f in "${PENDING[@]}"; do
  ab::log::info "  • $(basename "${f}")"
done

[[ "${DRY_RUN}" == "1" ]] && exit 0

# Run pending migrations
ab::log::section "Applying Migrations"
APPLIED_COUNT=0

for migration_file in "${PENDING[@]}"; do
  VERSION="$(basename "${migration_file}" .up.sql)"
  CHECKSUM="$(sha256sum "${migration_file}" | awk '{print $1}')"

  ab::log::info "Applying: ${VERSION}"
  START="$(ab::time::now_ms)"

  if psql "${DB_DSN}" -f "${migration_file}"; then
    ELAPSED=$(( $(ab::time::now_ms) - START ))
    psql "${DB_DSN}" -c "
      INSERT INTO schema_migrations (version, checksum)
      VALUES ('${VERSION}', '${CHECKSUM}')
    "
    ab::log::success "  Applied ${VERSION} (${ELAPSED}ms)"
    APPLIED_COUNT=$(( APPLIED_COUNT + 1 ))
  else
    ab::log::fatal "Migration FAILED: ${VERSION}"
  fi
done

ab::log::success "Applied ${APPLIED_COUNT} migration(s)"
```

---

## Example 3: Database Health Monitor

```bash
#!/usr/bin/env bash
# scripts/db-health.sh — Monitor database health metrics
set -euo pipefail
source astrabash.sh
ab::import log net time table ui

DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-postgres}"
DB_USER="${DB_USER:-postgres}"

run_query() {
  PGPASSWORD="${DB_PASSWORD:-}" \
    psql --host="${DB_HOST}" --port="${DB_PORT}" \
      --username="${DB_USER}" --dbname="${DB_NAME}" \
      --tuples-only --no-align -c "$1" 2>/dev/null
}

ab::log::section "Database Health Monitor"

# Check reachability
if ! ab::net::is_reachable "${DB_HOST}" "${DB_PORT}" 5; then
  ab::ui::alert_error "Database Unreachable" "${DB_HOST}:${DB_PORT}"
  exit 1
fi

# Gather metrics
CONNECTIONS="$(run_query "SELECT count(*) FROM pg_stat_activity WHERE datname='${DB_NAME}'")"
MAX_CONNECTIONS="$(run_query "SHOW max_connections")"
DB_SIZE="$(run_query "SELECT pg_size_pretty(pg_database_size('${DB_NAME}'))")"
UPTIME="$(run_query "SELECT date_trunc('second', now() - pg_postmaster_start_time())")"
CACHE_HIT="$(run_query "SELECT round(100.0 * blks_hit / (blks_hit + blks_read), 2) FROM pg_stat_database WHERE datname='${DB_NAME}'")"
LONG_QUERIES="$(run_query "SELECT count(*) FROM pg_stat_activity WHERE now() - query_start > interval '1 minute' AND state = 'active'")"

# Build health report
T="$(ab::table::new)"
ab::table::add_header "${T}" "Metric" "Value" "Status"

add_metric() {
  local name="$1" value="$2" status="$3"
  ab::table::add_row "${T}" "${name}" "${value}" "${status}"
}

# Evaluate health
CONN_RATIO="$(( CONNECTIONS * 100 / MAX_CONNECTIONS ))"
[[ "${CONN_RATIO}" -lt 80 ]] && CONN_STATUS="✔ OK" || CONN_STATUS="⚠ HIGH"
[[ "${LONG_QUERIES:-0}" -eq 0 ]] && LQ_STATUS="✔ None" || LQ_STATUS="⚠ ${LONG_QUERIES} found"
[[ "${CACHE_HIT%.*}" -ge 95 ]] && CACHE_STATUS="✔ Good" || CACHE_STATUS="⚠ Low"

add_metric "Connections"    "${CONNECTIONS}/${MAX_CONNECTIONS} (${CONN_RATIO}%)" "${CONN_STATUS}"
add_metric "Database Size"  "${DB_SIZE}"                                         "✔"
add_metric "Cache Hit Rate" "${CACHE_HIT}%"                                      "${CACHE_STATUS}"
add_metric "Uptime"         "${UPTIME}"                                          "✔"
add_metric "Long Queries"   "${LONG_QUERIES:-0}"                                 "${LQ_STATUS}"

ab::table::render "${T}"
```

---

## See Also

- [Deployment Scripts](deployment-scripts.md) — deploy automation
- [System Administration](system-administration.md) — sysadmin tasks
- [lock module](../api/modules/lock.md) — distributed locking for backups
