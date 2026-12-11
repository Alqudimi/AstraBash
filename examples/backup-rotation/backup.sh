#!/usr/bin/env bash
# ============================================================================
# examples/backup-rotation/backup.sh — create timestamped backups, keep N
# Run:  bash examples/backup-rotation/backup.sh [TARGET_FILE] [KEEP_COUNT]
# ============================================================================
set -euo pipefail

AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT}/astrabash.sh" 2>/dev/null
ab::import file log fmt str

# Where backups go and how many to keep (defaults power the demo)
KEEP="${2:-3}"
if ! ab::str::is_numeric "${KEEP}"; then KEEP=3; fi

# ---------------------------------------------------------------------------
# 1. Resolve the target file. No argument? Create a demo payload file.
# ---------------------------------------------------------------------------
if [[ $# -ge 1 && -n "${1}" ]]; then
  TARGET="${1}"
else
  DEMO_DIR="$(ab::file::temp_dir ab_backup_demo)"
  TARGET="${DEMO_DIR}/payload.txt"
  ab::file::write "${TARGET}" "line-1: demo payload
line-2: edits change this checksum"
  ab::log::warn "No target given — using demo file: ${TARGET}"
fi

BACKUP_DIR="${TARGET}.backups"
echo "Target      : ${TARGET}"
echo "Backups dir : ${BACKUP_DIR} (keeping last ${KEEP})"

# ---------------------------------------------------------------------------
# 2. Create 5 successive backups (demo) — ab::file::backup appends a
#    timestamp: payload.txt.20261211120500.bak
# ---------------------------------------------------------------------------
for i in 1 2 3 4 5; do
  sleep 1
  ab::file::append "${TARGET}" "revision ${i}
"
  BAK="$(ab::file::backup "${TARGET}" "${BACKUP_DIR}")"
  ab::log::info "backup ${i}/5 -> $(ab::file::basename "${BAK}") ($(ab::fmt::bytes "$(ab::file::size "${BAK}")"))"
done

# ---------------------------------------------------------------------------
# 3. Rotate: keep the KEEP newest, delete the rest (oldest first)
# ---------------------------------------------------------------------------
ROTATED=0
while IFS= read -r victim; do
  [[ -f "${victim}" ]] || continue
  ab::file::delete "${victim}"
  ab::log::warn "rotated out: $(ab::file::basename "${victim}")"
  ROTATED=$(( ROTATED + 1 ))
done < <(stat -c '%Y %n' "${BACKUP_DIR}"/*.bak 2>/dev/null | sort -n | cut -d' ' -f2- | head -n -"${KEEP}")

ab::log::info "rotation removed ${ROTATED} old backup(s)"

# ---------------------------------------------------------------------------
# 4. Final report: one table row per remaining backup
# ---------------------------------------------------------------------------
echo ""
echo "Remaining backups:"
for f in "${BACKUP_DIR}"/*.bak; do
  [[ -f "${f}" ]] || continue
  SUM="$(ab::file::checksum "${f}")"          # 64 hex chars
  printf '  %s  %s  sha256:%s\n' \
    "$(ab::file::basename "${f}")" \
    "$(ab::fmt::bytes "$(ab::file::size "${f}")")" \
    "$(ab::str::substr "${SUM}" 0 8)"          # substr STR START LEN (0-based)
done

ab::log::info "done — ${KEEP} most recent backups kept."
