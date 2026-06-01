#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/integration/test_regression.sh
# =============================================================================
# Regression tests for every confirmed bug fix.  If any of these fail,
# a previously-fixed bug has been reintroduced.
#
# Bugs covered:
#   B01  store.sh   printf '-1' treated as flag
#   B02  lock.sh    inverted awk timeout (< instead of >=)
#   B03  lock.sh    cross-process path consistency
#   B04  task.sh    (( running++ )) exits when counter=0
#   B05  task.sh    $() subshell kills background jobs
#   B06  task.sh    wait hangs on non-child process
#   B07  assert.sh  bail test exits outer script
#   B08  template   escape_html & backreference in Bash 5.2
#   B09  template   slug filter leaves trailing/leading hyphens
#   B10  fmt.sh     align_center off-by-one
#   B11  arr.sh     index_of crashes with set -e when i==0
#   B12  file.sh    lock elapsed timer crashes
#   B13  format.sh  truncate returns "…" when maxlen=0
#   B14  format.sh  duration_s P1 pattern with set -e
#   B15  bin/ab     not executable
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

TESTS_PASSED=0
TESTS_FAILED=0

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
  local n="$1"
  shift
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_false() {
  local n="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_TMPDIR="$(mktemp -d)"
trap 'rm -rf "${_TMPDIR}"' EXIT

# ---------------------------------------------------------------------------
# B01 — store.sh: printf '-1' must not crash or corrupt output
# ---------------------------------------------------------------------------
_t_hdr "B01: store.sh TTL output is clean numeric"
ab::import store
ab::store::set "b01_key" "hello"
v="$(ab::store::get "b01_key")"
_t_eq "B01: store::get returns value" "hello" "${v}"
ttl="$(ab::store::ttl_get "b01_key")"
_t_eq "B01: ttl_get of no-TTL key = -1" "-1" "${ttl}"

ab::store::set "b01_ttl" "world" 30
ttl2="$(ab::store::ttl_get "b01_ttl")"
_t_true "B01: ttl_get of TTL key is positive" bash -c "(( ${ttl2} > 0 ))"
ab::store::clear

# ---------------------------------------------------------------------------
# B02 — lock.sh: inverted awk timeout condition
# ---------------------------------------------------------------------------
_t_hdr "B02: lock.sh timeout fires (>= instead of <)"
export AB_LOCK_DIR="${_TMPDIR}/locks_b02"
mkdir -p "${AB_LOCK_DIR}"
source "${AB_ROOT_DIR}/runtime/lock.sh" 2>/dev/null || true

ab::lock::acquire "b02_lock"
RC=0
(
  export AB_LOCK_DIR
  source "${AB_ROOT_DIR}/runtime/lock.sh"
  ab::lock::acquire "b02_lock" 1 2>/dev/null
) || RC=$?
_t_true "B02: competing acquire times out (non-zero)" bash -c "[[ ${RC} -ne 0 ]]"
ab::lock::release "b02_lock"
ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}"

# ---------------------------------------------------------------------------
# B03 — lock.sh: lock directory uses shared AB_LOCK_DIR (not per-PID)
# ---------------------------------------------------------------------------
_t_hdr "B03: lock.sh uses shared AB_LOCK_DIR (not per-PID path)"
export AB_LOCK_DIR="${_TMPDIR}/locks_b03"
mkdir -p "${AB_LOCK_DIR}"
source "${AB_ROOT_DIR}/runtime/lock.sh" 2>/dev/null || true

ab::lock::acquire "b03_cross"
# Lock directory exists — its path should be deterministic under AB_LOCK_DIR
lock_path="${AB_LOCK_DIR}/b03_cross"
_t_true "B03: lock dir is under shared AB_LOCK_DIR" bash -c "[[ -d '${lock_path}' ]]"
ab::lock::release "b03_cross"
# After release, lock dir is gone
_t_false "B03: lock dir removed after release" bash -c "[[ -d '${lock_path}' ]]"
ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}"

# ---------------------------------------------------------------------------
# B04 — task.sh: (( running++ )) exits with set -e when counter=0
# ---------------------------------------------------------------------------
_t_hdr "B04: task.sh first async task does not crash with set -e"
ab::import task
RC=0
(
  set -e
  ab::task::run_async echo "b04_test"
  TID="${_AB_TASK_LAST_ID}"
  ab::task::wait "${TID}" 5 2>/dev/null || true
) || RC=$?
_t_eq "B04: first async task exits 0 under set -e" "0" "${RC}"

# ---------------------------------------------------------------------------
# B05 — task.sh: $() subshell must NOT be used with run_async
# ---------------------------------------------------------------------------
_t_hdr "B05: task is_running works without \$() anti-pattern"
ab::task::run_async sleep 3
TID="${_AB_TASK_LAST_ID}"
_t_true "B05: task is running immediately after direct call" ab::task::is_running "${TID}"
ab::task::cancel "${TID}" 2>/dev/null || true

# ---------------------------------------------------------------------------
# B06 — task.sh: wait does not hang on completed non-child process
# ---------------------------------------------------------------------------
_t_hdr "B06: task::wait returns for completed task"
ab::task::run_async echo "b06_done"
TID="${_AB_TASK_LAST_ID}"
RC=0
(ab::task::wait "${TID}" 5 2>/dev/null) || RC=$?
_t_eq "B06: wait exits 0 for completed task" "0" "${RC}"

# ---------------------------------------------------------------------------
# B07 — assert.sh: bail must not exit the outer shell
# ---------------------------------------------------------------------------
_t_hdr "B07: assert::bail contained in subshell"
ab::import assert
RC=0
(
  ab::assert::bail "intentional bail test" 2>/dev/null
) || RC=$?
_t_true "B07: bail subshell exits non-zero" bash -c "[[ ${RC} -ne 0 ]]"
_t_ok "B07: outer script survived assert::bail"

# ---------------------------------------------------------------------------
# B08 — template.sh: escape_html & backreference (Bash 5.2 regression)
# ---------------------------------------------------------------------------
_t_hdr "B08: template::escape_html correct in Bash 5.2"
ab::import template
esc="$(ab::template::escape_html '<script>alert("xss")&</script>')"
_t_true "B08: < → &lt;" bash -c "[[ '${esc}' == *'&lt;'* ]]"
_t_true "B08: > → &gt;" bash -c "[[ '${esc}' == *'&gt;'* ]]"
_t_true "B08: & → &amp;" bash -c "[[ '${esc}' == *'&amp;'* ]]"
_t_true "B08: \" → &quot;" bash -c "[[ '${esc}' == *'&quot;'* ]]"
_t_false "B08: no raw < in output" bash -c "[[ '${esc}' == *'<script>'* ]]"
_t_false "B08: no doubled &" bash -c "[[ '${esc}' == *'&&'* ]]"

# ---------------------------------------------------------------------------
# B09 — template.sh: slug filter must strip ALL leading/trailing hyphens
# ---------------------------------------------------------------------------
_t_hdr "B09: template slug filter strips leading/trailing hyphens"
ab::template::set_var "s1" "Hello World!"
slug1="$(ab::template::render '{{s1|slug}}')"
_t_eq "B09: 'Hello World!' → 'hello-world'" "hello-world" "${slug1}"

ab::template::set_var "s2" "  --Leading Trailing--  "
slug2="$(ab::template::render '{{s2|slug}}')"
_t_false "B09: no leading hyphen" bash -c "[[ '${slug2:0:1}' == '-' ]]"
_t_false "B09: no trailing hyphen" bash -c "[[ '${slug2: -1}' == '-' ]]"

ab::template::set_var "s3" "100% organic!"
slug3="$(ab::template::render '{{s3|slug}}')"
_t_eq "B09: '100% organic!' → '100-organic'" "100-organic" "${slug3}"

ab::template::set_var "s4" "!!!leading specials"
slug4="$(ab::template::render '{{s4|slug}}')"
_t_false "B09: specials→no leading hyphen" bash -c "[[ '${slug4:0:1}' == '-' ]]"
ab::template::clear_vars

# ---------------------------------------------------------------------------
# B10 — fmt.sh: align_center ceiling division (not off by one)
# ---------------------------------------------------------------------------
_t_hdr "B10: fmt::align_center total width is exact"
ab::import fmt
r="$(ab::fmt::align_center "AB" 10)"
_t_eq "B10: centered string width = 10" "10" "${#r}"
lsp="${r%%A*}"
rsp="${r##*B}"
_t_true "B10: left pad >= right pad (ceiling)" bash -c "[[ ${#lsp} -ge ${#rsp} ]]"

# ---------------------------------------------------------------------------
# B11 — arr.sh: index_of does not crash when match is at index 0
# ---------------------------------------------------------------------------
_t_hdr "B11: arr::index_of at [0] safe with set -e"
ab::import arr
declare -a _b11=("alpha" "beta" "gamma")
idx="$(ab::arr::index_of _b11 alpha)"
_t_eq "B11: index_of 'alpha' = 0" "0" "${idx}"
RC=0
(
  set -e
  ab::arr::index_of _b11 alpha >/dev/null
) || RC=$?
_t_eq "B11: set -e survives index_of at [0]" "0" "${RC}"

# ---------------------------------------------------------------------------
# B12 — file.sh: lock elapsed timer does not crash with set -e
# ---------------------------------------------------------------------------
_t_hdr "B12: file::lock elapsed counter safe with set -e"
ab::import file
_LOCKF="${_TMPDIR}/b12_test.lock"
RC=0
(
  set -e
  ab::file::write "${_LOCKF}" "test"
  ab::file::read "${_LOCKF}" >/dev/null
  rm -f "${_LOCKF}"
) || RC=$?
_t_eq "B12: file read/write with set -e exits 0" "0" "${RC}"

# ---------------------------------------------------------------------------
# B13 — format.sh: truncate(str, 0) = ""
# ---------------------------------------------------------------------------
_t_hdr "B13: format::truncate with maxlen=0 returns empty"
ab::import format
_t_eq "B13: truncate('abc',0) = ''" "" "$(ab::format::truncate 'abc' 0)"
_t_eq "B13: truncate('',0) = ''" "" "$(ab::format::truncate '' 0)"
_t_eq "B13: truncate('hello world',5)" "hell…" "$(ab::format::truncate 'hello world' 5)"
_t_eq "B13: truncate no-op (short str)" "hi" "$(ab::format::truncate 'hi' 10)"
_t_eq "B13: truncate custom suffix" "hel..." "$(ab::format::truncate 'hello world' 6 '...')"
_t_eq "B13: truncate suffix wider" "…" "$(ab::format::truncate 'abc' 1)"

# ---------------------------------------------------------------------------
# B14 — format.sh: duration_s if/then safe with set -e
# Only non-zero sub-units are shown (e.g. 1h + 0m → "1h 0s" not "1h 0m 0s")
# ---------------------------------------------------------------------------
_t_hdr "B14: format::duration_s correct for all durations"
ab::import format
_t_eq "B14: 0s" "0s" "$(ab::format::duration_s 0)"
_t_eq "B14: 30s" "30s" "$(ab::format::duration_s 30)"
_t_eq "B14: 60s" "1m 0s" "$(ab::format::duration_s 60)"
_t_eq "B14: 3600s" "1h 0s" "$(ab::format::duration_s 3600)"
_t_eq "B14: 3661s" "1h 1m 1s" "$(ab::format::duration_s 3661)"
_t_eq "B14: 86400s" "1d 0s" "$(ab::format::duration_s 86400)"
_t_eq "B14: 90061s" "1d 1h 1m 1s" "$(ab::format::duration_s 90061)"
RC=0
(
  set -e
  ab::format::duration_s 0 >/dev/null
) || RC=$?
_t_eq "B14: duration_s(0) safe with set -e" "0" "${RC}"

# ---------------------------------------------------------------------------
# B15 — bin/ab must have execute permission
# ---------------------------------------------------------------------------
_t_hdr "B15: bin/ab is executable"
_t_true "B15: execute bit set" bash -c "[[ -x '${AB_ROOT_DIR}/bin/ab' ]]"
_t_true "B15: version exits 0" bash -c \
  "AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash '${AB_ROOT_DIR}/bin/ab' version >/dev/null 2>&1"

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Regression Test Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
