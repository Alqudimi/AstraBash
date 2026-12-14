#!/usr/bin/env bash
# =============================================================================
# Test Suite: file module
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  if "$@"; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@"; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_is_nonempty() { test -n "$1"; }
_is_gt0() { test "${1}" -gt 0; }
_is_gt() { test "${1}" -gt "${2}"; }
_has_ext() { [[ "$1" == *"$2" ]]; }
_is_dir() { test -d "$1"; }
_is_file() { test -f "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import file

_TMP_DIR="$(mktemp -d /tmp/ab_test_file.XXXXXX)"
_cleanup() { rm -rf "${_TMP_DIR}" 2>/dev/null; }
trap _cleanup EXIT

# ---------------------------------------------------------------------------
_t_hdr "exists / is_readable / is_writable"

_TF="${_TMP_DIR}/test.txt"
printf 'hello world\n' >"${_TF}"

_t_true "exists: real file" ab::file::exists "${_TF}"
_t_false "exists: missing file" ab::file::exists "${_TMP_DIR}/noexist.txt"
_t_true "is_readable: real file" ab::file::is_readable "${_TF}"
_t_true "is_writable: real file" ab::file::is_writable "${_TF}"

# ---------------------------------------------------------------------------
_t_hdr "read / write / append"

ab::file::write "${_TMP_DIR}/rw.txt" "line1"
_t_eq "write + read" "line1" "$(ab::file::read "${_TMP_DIR}/rw.txt")"

ab::file::append "${_TMP_DIR}/rw.txt" "line2"
CONTENT="$(ab::file::read "${_TMP_DIR}/rw.txt")"
_t_true "append: file contains line2" grep -q "line2" "${_TMP_DIR}/rw.txt"

_t_false "read: missing file returns error" ab::file::read "${_TMP_DIR}/no_such_file.txt"

# ---------------------------------------------------------------------------
_t_hdr "copy / move / delete"

printf 'copy me\n' >"${_TMP_DIR}/src.txt"
ab::file::copy "${_TMP_DIR}/src.txt" "${_TMP_DIR}/dst.txt"
_t_true "copy: dst exists" ab::file::exists "${_TMP_DIR}/dst.txt"
_t_eq "copy: dst content correct" "copy me" "$(ab::file::read "${_TMP_DIR}/dst.txt")"

printf 'move me\n' >"${_TMP_DIR}/mv_src.txt"
ab::file::move "${_TMP_DIR}/mv_src.txt" "${_TMP_DIR}/mv_dst.txt"
_t_true "move: dst exists" ab::file::exists "${_TMP_DIR}/mv_dst.txt"
_t_false "move: src gone" ab::file::exists "${_TMP_DIR}/mv_src.txt"

ab::file::delete "${_TMP_DIR}/dst.txt"
_t_false "delete: file gone" ab::file::exists "${_TMP_DIR}/dst.txt"

# ---------------------------------------------------------------------------
_t_hdr "size / lines / extension / basename / dirname"

printf 'abc\n' >"${_TMP_DIR}/sized.txt"
SIZE="$(ab::file::size "${_TMP_DIR}/sized.txt")"
_t_true "size: returns positive int" _is_gt0 "${SIZE}"

printf 'line1\nline2\nline3\n' >"${_TMP_DIR}/lines.txt"
_t_eq "lines: 3 lines" "3" "$(ab::file::lines "${_TMP_DIR}/lines.txt")"
_t_eq "lines: 0 for empty" "0" "$(ab::file::lines "${_TMP_DIR}/noexist_lines.txt")"

_t_eq "extension: txt" "txt" "$(ab::file::extension "/path/to/file.txt")"
_t_eq "extension: sh" "sh" "$(ab::file::extension "script.sh")"
_t_eq "extension: no ext" "" "$(ab::file::extension "Makefile")"

_t_eq "basename: with path" "file.txt" "$(ab::file::basename "/some/path/file.txt")"
_t_eq "dirname: result" "/some/path" "$(ab::file::dirname "/some/path/file.txt")"

# ---------------------------------------------------------------------------
_t_hdr "temp file / temp dir"

TMPF="$(ab::file::temp "ab_test")"
_t_true "temp: file created" test -f "${TMPF}"
rm -f "${TMPF}"

TMPD="$(ab::file::temp_dir "ab_test")"
_t_true "temp_dir: dir created" test -d "${TMPD}"
rmdir "${TMPD}" 2>/dev/null || true

# ---------------------------------------------------------------------------
_t_hdr "checksum"

printf 'hello\n' >"${_TMP_DIR}/cs.txt"
if command -v sha256sum &>/dev/null; then
  CS="$(ab::file::checksum "${_TMP_DIR}/cs.txt" "sha256")"
  _t_true "checksum sha256: non-empty" test -n "${CS}"
  _t_eq "checksum sha256: correct length" "64" "$(printf '%d' ${#CS})"
else
  printf '  \033[0;33m○ SKIP\033[0m  checksum (sha256sum not available)\n'
fi

# ---------------------------------------------------------------------------
_t_hdr "backup"

printf 'backup me\n' >"${_TMP_DIR}/orig.txt"
BAK="$(ab::file::backup "${_TMP_DIR}/orig.txt" "${_TMP_DIR}/backups")"
_t_true "backup: backup file exists" test -f "${BAK}"
_t_true "backup: original still exists" test -f "${_TMP_DIR}/orig.txt"
_has_bak_ext() { case "$1" in *.bak) return 0 ;; *) return 1 ;; esac }
_t_true "backup: .bak extension" _has_bak_ext "${BAK}"

# 2.3.9: an unusable backup_dir must fail clean (rc=1, typed error)
# instead of aborting the caller via mkdir/cp under set -e. The parent
# here is an existing FILE, so mkdir -p fails deterministically (even
# as root, where a chmod-500 directory would still be writable).
_backup_rc=0
_BAK2="$(ab::file::backup "${_TMP_DIR}/orig.txt" "${_TMP_DIR}/orig.txt/under" 2>/dev/null)" || _backup_rc=$?
_t_eq "backup: unusable dir -> rc 1 (caller survives)" "1" "${_backup_rc}"
_t_eq "backup: unusable dir -> no partial output" "" "${_BAK2:-}"

# ---------------------------------------------------------------------------
_t_hdr "find / glob / head / tail / grep"

mkdir -p "${_TMP_DIR}/find_dir"
printf 'a\n' >"${_TMP_DIR}/find_dir/a.txt"
printf 'b\n' >"${_TMP_DIR}/find_dir/b.txt"

FOUND="$(ab::file::find "${_TMP_DIR}/find_dir" "*.txt")"
_t_true "find: returns results" test -n "${FOUND}"
[[ "${FOUND}" == *"a.txt"* ]] && _t_ok "find: finds a.txt" || _t_fail "find: finds a.txt" "contains 'a.txt'" "not found in: ${FOUND:0:60}"

printf 'line1\nline2\nline3\nline4\nline5\n' >"${_TMP_DIR}/multi.txt"
_t_eq "head: 2 lines" "2" "$(ab::file::head "${_TMP_DIR}/multi.txt" 2 | wc -l | tr -d ' ')"
_t_eq "tail: 2 lines" "2" "$(ab::file::tail "${_TMP_DIR}/multi.txt" 2 | wc -l | tr -d ' ')"

GREP_RES="$(ab::file::grep "line3" "${_TMP_DIR}/multi.txt")"
_t_eq "grep: finds match" "line3" "${GREP_RES}"

# ---------------------------------------------------------------------------
_t_hdr "Lock ownership (BASHPID)"

# file::lock records the real current-process PID (BASHPID). When locking
# from a subshell the record must differ from the parent's $$.
_lock_target="${_TMP_DIR}/lockme.dat"
( ab::file::lock "${_lock_target}" ) 2>/dev/null || true
_lock_pid_written="$(cat "${_lock_target}.lock" 2>/dev/null || printf '')"
[[ "${_lock_pid_written}" =~ ^[0-9]+$ ]] && _t_ok "file::lock: writes numeric owner pid" || _t_fail "file::lock: numeric pid" "numeric" "${_lock_pid_written:-empty}"
[[ "${_lock_pid_written}" != "$$" ]] && _t_ok "file::lock: records subshell BASHPID (not $$)" || _t_fail "file::lock: subshell pid" "BASHPID of subshell (!= $$)" "${_lock_pid_written}"
rm -f "${_lock_target}.lock"

# ---------------------------------------------------------------------------
# set -e bare-call contract (2.3.11 regression): delete() on a missing path
# is idempotent success (rm -f semantics) — must NOT return 1.
# ---------------------------------------------------------------------------
_bare_rc=0
bash -c 'set -euo pipefail
  AB_ROOT='"${AB_ROOT_DIR}"'
  AB_BOOT_MODE=minimal source "${AB_ROOT}/astrabash.sh" >/dev/null 2>&1 || true
  source "${AB_ROOT}/modules/file/file.sh"
  ab::file::delete /tmp/definitely_missing_2dot3dot11 || exit 99' || _bare_rc=$?
[[ "${_bare_rc}" == "0" ]] && _t_ok "file::delete: missing path rc=0 (was rc=1)" || _t_fail "file::delete: missing path rc" "0" "${_bare_rc}"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
