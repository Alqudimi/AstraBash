#!/usr/bin/env bash
# =============================================================================
# Test Suite: format module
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
_t_ne() { [[ "$2" != "$3" ]] && _t_ok "$1" || _t_fail "$1" "not:$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  if "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_nonempty() { [[ -n "$2" ]] && _t_ok "$1" || _t_fail "$1" "non-empty" "empty"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import format

# ---------------------------------------------------------------------------
_t_hdr "Bytes Formatting"

_t_eq "bytes: 0" "0B" "$(ab::format::bytes 0)"
_t_eq "bytes: 512" "512B" "$(ab::format::bytes 512)"
_t_eq "bytes: 1023" "1023B" "$(ab::format::bytes 1023)"
_t_eq "bytes: 1KB" "1.0KB" "$(ab::format::bytes 1024)"
_t_eq "bytes: 1.5KB" "1.5KB" "$(ab::format::bytes 1536)"
_t_eq "bytes: 1MB" "1.0MB" "$(ab::format::bytes 1048576)"
_t_eq "bytes: 1.5MB" "1.5MB" "$(ab::format::bytes 1572864)"
_t_eq "bytes: 1GB" "1.0GB" "$(ab::format::bytes 1073741824)"
_t_eq "bytes: 1TB" "1.0TB" "$(ab::format::bytes 1099511627776)"
_t_eq "bytes: 0 dec" "1KB" "$(ab::format::bytes 1024 0)"
_t_eq "bytes: 2 dec" "1.50KB" "$(ab::format::bytes 1536 2)"

# ---------------------------------------------------------------------------
_t_hdr "Duration Formatting"

_t_eq "duration_s: 0" "0s" "$(ab::format::duration_s 0)"
_t_eq "duration_s: 45" "45s" "$(ab::format::duration_s 45)"
_t_eq "duration_s: 60" "1m 0s" "$(ab::format::duration_s 60)"
_t_eq "duration_s: 61" "1m 1s" "$(ab::format::duration_s 61)"
_t_eq "duration_s: 3661" "1h 1m 1s" "$(ab::format::duration_s 3661)"
_t_eq "duration_s: 1d" "1d 0s" "$(ab::format::duration_s 86400)"

_t_eq "duration_ms: 0" "0ms" "$(ab::format::duration_ms 0)"
_t_eq "duration_ms: 999" "999ms" "$(ab::format::duration_ms 999)"
_t_eq "duration_ms: 1000" "1.000s" "$(ab::format::duration_ms 1000)"
_t_eq "duration_ms: 1234" "1.234s" "$(ab::format::duration_ms 1234)"
_t_eq "duration_ms: 60000" "1m 0s" "$(ab::format::duration_ms 60000)"
_t_eq "duration_ms: 62000" "1m 2s" "$(ab::format::duration_ms 62000)"

# ---------------------------------------------------------------------------
_t_hdr "Number Formatting"

_t_eq "number: 0" "0" "$(ab::format::number 0)"
_t_eq "number: 999" "999" "$(ab::format::number 999)"
_t_eq "number: 1000" "1,000" "$(ab::format::number 1000)"
_t_eq "number: 1000000" "1,000,000" "$(ab::format::number 1000000)"
_t_eq "number: 1234567" "1,234,567" "$(ab::format::number 1234567)"
_t_eq "number: sep=." "1.234.567" "$(ab::format::number 1234567 '.')"
_t_eq "number: sep=_" "1_234_567" "$(ab::format::number 1234567 '_')"

# ---------------------------------------------------------------------------
_t_hdr "Percent Formatting"

_t_eq "percent: 0/100" "0.0%" "$(ab::format::percent 0 100)"
_t_eq "percent: 50/100" "50.0%" "$(ab::format::percent 50 100)"
_t_eq "percent: 100/100" "100.0%" "$(ab::format::percent 100 100)"
_t_eq "percent: 1/3" "33.3%" "$(ab::format::percent 1 3)"
_t_eq "percent: 2/3" "66.6%" "$(ab::format::percent 2 3)"
_t_eq "percent: 0 total" "0%" "$(ab::format::percent 5 0)"
_t_eq "percent: 0 dec" "50%" "$(ab::format::percent 50 100 0)"
_t_eq "percent: 2 dec" "33.33%" "$(ab::format::percent 1 3 2)"

# ---------------------------------------------------------------------------
_t_hdr "String Formatting"

_t_eq "truncate: no-op" "hello" "$(ab::format::truncate 'hello' 10)"
_t_eq "truncate: exact" "hello" "$(ab::format::truncate 'hello' 5)"
_t_eq "truncate: long" "hel…" "$(ab::format::truncate 'hello world' 4)"
_t_eq "truncate: custom" "hel..." "$(ab::format::truncate 'hello world' 6 '...')"
_t_eq "truncate: 0" "" "$(ab::format::truncate 'abc' 0)"

_t_eq "pad_right: basic" "hi   " "$(ab::format::pad_right 'hi' 5)"
_t_eq "pad_right: char" "hi---" "$(ab::format::pad_right 'hi' 5 '-')"
_t_eq "pad_right: exact" "hello" "$(ab::format::pad_right 'hello' 5)"
_t_eq "pad_right: shorter" "hello" "$(ab::format::pad_right 'hello' 3)"

_t_eq "pad_left: basic" "   hi" "$(ab::format::pad_left 'hi' 5)"
_t_eq "pad_left: char" "---hi" "$(ab::format::pad_left 'hi' 5 '-')"
_t_eq "pad_left: exact" "hello" "$(ab::format::pad_left 'hello' 5)"

_t_eq "center: even" "  hi  " "$(ab::format::center 'hi' 6)"
_t_eq "center: odd" "  hi   " "$(ab::format::center 'hi' 7)"
_t_eq "center: char" "--hi--" "$(ab::format::center 'hi' 6 '-')"
_t_eq "center: exact" "hi" "$(ab::format::center 'hi' 2)"

# ---------------------------------------------------------------------------
_t_hdr "CSV / TSV / JSON"

_t_eq "csv: simple" "a,b,c" "$(ab::format::csv_row a b c | tr -d $'\n')"
_t_eq "csv: quoted comma" '"a,b",c' "$(ab::format::csv_row 'a,b' c | tr -d $'\n')"
_t_eq "csv: quoted dquote" '"say ""hi""",' "$(ab::format::csv_row 'say "hi"' '' | tr -d $'\n')"
_t_eq "csv: single" "hello" "$(ab::format::csv_row hello | tr -d $'\n')"

_t_eq "tsv: simple" $'a\tb\tc' "$(ab::format::tsv_row a b c | tr -d $'\n')"
_t_eq "tsv: tab in val" $'a b\tc' "$(ab::format::tsv_row $'a\tb' c | tr -d $'\n')"

_t_eq "json_str: simple" '"hello"' "$(ab::format::json_str 'hello')"
_t_eq "json_str: quotes" '"say \"hi\""' "$(ab::format::json_str 'say "hi"')"
_t_eq "json_str: newline" '"line1\nline2"' "$(ab::format::json_str $'line1\nline2')"
_t_eq "json_str: tab" '"a\tb"' "$(ab::format::json_str $'a\tb')"
_t_eq "json_str: backsl" '"a\\\\b"' "$(ab::format::json_str 'a\\b')"
_t_eq "json_str: empty" '""' "$(ab::format::json_str '')"

# ---------------------------------------------------------------------------
_t_hdr "Table / Banner / HR"

table_out="$(ab::format::table 'Name|Version|Status' \
  'str|1.0.0|active' \
  'net|2.1.0|active' \
  'mutex|1.0.0|active')"
[[ "${table_out}" == *"Name"* ]] && _t_ok "table: header present" || _t_fail "table: header" "contains Name" "-"
[[ "${table_out}" == *"str"* ]] && _t_ok "table: row1 present" || _t_fail "table: row1" "contains str" "-"
[[ "${table_out}" == *"mutex"* ]] && _t_ok "table: row3 present" || _t_fail "table: row3" "contains mutex" "-"
[[ "${table_out}" == *"+"* ]] && _t_ok "table: box chars" || _t_fail "table: box" "contains +" "-"

banner_out="$(ab::format::banner 'AstraBash v2.3.0' '#' 40)"
_t_eq "banner: width" "40" "${#banner_out}"
[[ "${banner_out}" == *"AstraBash"* ]] && _t_ok "banner: text present" || _t_fail "banner: text" "contains AstraBash" "-"

hr_out="$(ab::format::hr '-' 30)"
_t_eq "hr: width" "30" "${#hr_out}"
[[ "${hr_out}" == *"-"* ]] && _t_ok "hr: char present" || _t_fail "hr: char" "contains -" "-"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
