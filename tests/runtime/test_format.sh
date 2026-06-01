#!/usr/bin/env bash
# =============================================================================
# Tests: modules/format — formatting utilities
# =============================================================================
set -euo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../../runtime/compat.sh
source "${AB_ROOT_DIR}/runtime/compat.sh"
# shellcheck source=../../modules/format/format.sh
source "${AB_ROOT_DIR}/modules/format/format.sh"

_PASS=0 _FAIL=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    printf '  \033[0;32mPASS\033[0m  %s\n' "${desc}"
    ((_PASS++)) || true
  else
    printf '  \033[0;31mFAIL\033[0m  %s\n        expected: %q\n        actual:   %q\n' \
      "${desc}" "${expected}" "${actual}"
    ((_FAIL++)) || true
  fi
}

printf '\n\033[1;34m── format module tests ──\033[0m\n\n'

# ab::format::bytes
assert_eq "bytes: 0" "0B" "$(ab::format::bytes 0)"
assert_eq "bytes: 512" "512B" "$(ab::format::bytes 512)"
assert_eq "bytes: 1KB" "1.0KB" "$(ab::format::bytes 1024)"
assert_eq "bytes: 1.5KB" "1.5KB" "$(ab::format::bytes 1536)"
assert_eq "bytes: 1MB" "1.0MB" "$(ab::format::bytes 1048576)"
assert_eq "bytes: 1GB" "1.0GB" "$(ab::format::bytes 1073741824)"
assert_eq "bytes: no dec" "1KB" "$(ab::format::bytes 1024 0)"

# ab::format::duration_s
assert_eq "dur_s: 0s" "0s" "$(ab::format::duration_s 0)"
assert_eq "dur_s: 45s" "45s" "$(ab::format::duration_s 45)"
assert_eq "dur_s: 1m0s" "1m 0s" "$(ab::format::duration_s 60)"
assert_eq "dur_s: 1h1m1s" "1h 1m 1s" "$(ab::format::duration_s 3661)"
assert_eq "dur_s: 1d" "1d 0s" "$(ab::format::duration_s 86400)"

# ab::format::duration_ms
assert_eq "dur_ms: 0ms" "0ms" "$(ab::format::duration_ms 0)"
assert_eq "dur_ms: 500ms" "500ms" "$(ab::format::duration_ms 500)"
assert_eq "dur_ms: 1.234s" "1.234s" "$(ab::format::duration_ms 1234)"
assert_eq "dur_ms: 60s+" "1m 2s" "$(ab::format::duration_ms 62000)"

# ab::format::number
assert_eq "number: 0" "0" "$(ab::format::number 0)"
assert_eq "number: 999" "999" "$(ab::format::number 999)"
assert_eq "number: 1000" "1,000" "$(ab::format::number 1000)"
assert_eq "number: 1234567" "1,234,567" "$(ab::format::number 1234567)"
assert_eq "number: custom sep" "1.234.567" "$(ab::format::number 1234567 '.')"

# ab::format::percent
assert_eq "percent: 0/100" "0.0%" "$(ab::format::percent 0 100)"
assert_eq "percent: 50/100" "50.0%" "$(ab::format::percent 50 100)"
assert_eq "percent: 100/100" "100.0%" "$(ab::format::percent 100 100)"
assert_eq "percent: 1/3" "33.3%" "$(ab::format::percent 1 3)"
assert_eq "percent: 0 total" "0%" "$(ab::format::percent 5 0)"
assert_eq "percent: no dec" "50%" "$(ab::format::percent 50 100 0)"

# ab::format::truncate
assert_eq "truncate: short" "hello" "$(ab::format::truncate 'hello' 10)"
assert_eq "truncate: exact" "hello" "$(ab::format::truncate 'hello' 5)"
assert_eq "truncate: long" "hel…" "$(ab::format::truncate 'hello world' 4)"
assert_eq "truncate: custom" "hel..." "$(ab::format::truncate 'hello world' 6 '...')"

# ab::format::pad_right
assert_eq "pad_right: basic" "hi   " "$(ab::format::pad_right 'hi' 5)"
assert_eq "pad_right: char" "hi---" "$(ab::format::pad_right 'hi' 5 '-')"
assert_eq "pad_right: exact" "hello" "$(ab::format::pad_right 'hello' 5)"

# ab::format::pad_left
assert_eq "pad_left: basic" "   hi" "$(ab::format::pad_left 'hi' 5)"
assert_eq "pad_left: char" "---hi" "$(ab::format::pad_left 'hi' 5 '-')"

# ab::format::center
assert_eq "center: even" "  hi  " "$(ab::format::center 'hi' 6)"
assert_eq "center: odd" "  hi   " "$(ab::format::center 'hi' 7)"

# ab::format::csv_row  ($() strips trailing newlines — compare without \n)
assert_eq "csv: simple" "a,b,c" "$(ab::format::csv_row a b c | tr -d $'\n')"
assert_eq "csv: quoted" '"a,b",c' "$(ab::format::csv_row 'a,b' c | tr -d $'\n')"
assert_eq "csv: dquote" '"say ""hi""",' "$(ab::format::csv_row 'say "hi"' '' | tr -d $'\n')"

# ab::format::tsv_row
assert_eq "tsv: simple" $'a\tb\tc' "$(ab::format::tsv_row a b c | tr -d $'\n')"
assert_eq "tsv: tab->sp" $'a b\tc' "$(ab::format::tsv_row $'a\tb' c | tr -d $'\n')"

# ab::format::json_str
assert_eq "json_str: simple" '"hello"' "$(ab::format::json_str 'hello')"
assert_eq "json_str: quote" '"say \"hi\""' "$(ab::format::json_str 'say "hi"')"
assert_eq "json_str: newline" '"line1\nline2"' "$(ab::format::json_str $'line1\nline2')"
assert_eq "json_str: tab" '"a\tb"' "$(ab::format::json_str $'a\tb')"
assert_eq "json_str: backsl" '"a\\\\b"' "$(ab::format::json_str 'a\\b')"

# ab::format::banner and hr (just check they produce output)
[[ -n "$(ab::format::banner 'AstraBash')" ]] && {
  printf '  \033[0;32mPASS\033[0m  banner: produces output\n'
  ((_PASS++)) || true
}
[[ -n "$(ab::format::hr)" ]] && {
  printf '  \033[0;32mPASS\033[0m  hr: produces output\n'
  ((_PASS++)) || true
}

# ab::format::table
table_out="$(ab::format::table 'Name|Version' 'str|1.0.0' 'net|2.1.0')"
[[ "${table_out}" == *"Name"* && "${table_out}" == *"str"* ]] &&
  {
    printf '  \033[0;32mPASS\033[0m  table: renders correctly\n'
    ((_PASS++)) || true
  } ||
  {
    printf '  \033[0;31mFAIL\033[0m  table: unexpected output\n'
    ((_FAIL++)) || true
  }

printf '\n  Tests: \033[0;32m%d passed\033[0m, \033[0;31m%d failed\033[0m\n\n' "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
