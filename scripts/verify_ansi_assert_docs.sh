#!/usr/bin/env bash
# verify_ansi_assert_docs.sh — execute every example claim that goes into
# docs/api/modules/ansi.md and docs/api/modules/assert.md (plus their Arabic
# twins). Each check prints VERIFY-OK / VERIFY-FAIL; exit code is 0 only when
# everything passed. Run from anywhere; output bytes are compared with od.
set -u
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILS=0

_v() {  # _v "claim" rc_expected rc_actual
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want rc=%s got rc=%s)\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_ve() {  # _ve "claim" expected actual (string equality)
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want [%s] got [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_vb() {  # _vb "claim" bytes_expected bytes_actual (escape-byte equality)
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want bytes [%s] got [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}

# ══ boot ══
AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import ansi
ab::import assert

ESC=$'\033'

echo "══ ansi: cursor movement (T-gated: AB_ANSI_FORCE=1 because this shell has no TTY) ══"
export AB_ANSI_FORCE=1
_vb "cursor_up default → ESC[1A" "$ESC[1A" "$(ab::ansi::cursor_up)"
_vb "cursor_up 3 → ESC[3A" "$ESC[3A" "$(ab::ansi::cursor_up 3)"
_vb "cursor_down 2 → ESC[2B" "$ESC[2B" "$(ab::ansi::cursor_down 2)"
_vb "cursor_right default → ESC[1C" "$ESC[1C" "$(ab::ansi::cursor_right)"
_vb "cursor_left 4 → ESC[4D" "$ESC[4D" "$(ab::ansi::cursor_left 4)"
_vb "cursor_pos 10 20 → ESC[10;20H" "$ESC[10;20H" "$(ab::ansi::cursor_pos 10 20)"
_vb "cursor_pos defaults → ESC[1;1H" "$ESC[1;1H" "$(ab::ansi::cursor_pos)"
_vb "cursor_save → ESC[s" "$ESC[s" "$(ab::ansi::cursor_save)"
_vb "cursor_restore → ESC[u" "$ESC[u" "$(ab::ansi::cursor_restore)"
_vb "cursor_hide → ESC[?25l" "$ESC[?25l" "$(ab::ansi::cursor_hide)"
_vb "cursor_show → ESC[?25h" "$ESC[?25h" "$(ab::ansi::cursor_show)"
_vb "erase_line → ESC[2K CR" "$ESC[2K"$'\r' "$(ab::ansi::erase_line)"
_vb "erase_to_eol → ESC[K" "$ESC[K" "$(ab::ansi::erase_to_eol)"
_vb "erase_screen → ESC[2J ESC[H" "$ESC[2J$ESC[H" "$(ab::ansi::erase_screen)"
_vb "scroll_up 2 → ESC[2S" "$ESC[2S" "$(ab::ansi::scroll_up 2)"
_vb "scroll_down default → ESC[1T" "$ESC[1T" "$(ab::ansi::scroll_down)"
AB_ANSI_FORCE=0

echo "══ ansi: emit gating without force on a non-TTY stdout ══"
_vb "cursor_up prints 0 bytes without force/non-TTY" "0" "$(ab::ansi::cursor_up | wc -c)"
_vb "bold still prints 4 bytes (styles are not gated)" "4" "$(ab::ansi::bold | wc -c)"

echo "══ ansi: text attributes ══"
_vb "reset → ESC[0m" "$ESC[0m" "$(ab::ansi::reset)"
_vb "bold → ESC[1m" "$ESC[1m" "$(ab::ansi::bold)"
_vb "dim → ESC[2m" "$ESC[2m" "$(ab::ansi::dim)"
_vb "italic → ESC[3m" "$ESC[3m" "$(ab::ansi::italic)"
_vb "underline → ESC[4m" "$ESC[4m" "$(ab::ansi::underline)"
_vb "blink → ESC[5m" "$ESC[5m" "$(ab::ansi::blink)"
_vb "inverse → ESC[7m" "$ESC[7m" "$(ab::ansi::inverse)"

echo "══ ansi: named colors ══"
_vb "fg red → ESC[31m" "$ESC[31m" "$(ab::ansi::fg red)"
_vb "fg green → ESC[32m" "$ESC[32m" "$(ab::ansi::fg green)"
_vb "fg blue → ESC[34m" "$ESC[34m" "$(ab::ansi::fg blue)"
_vb "fg magenta → ESC[35m" "$ESC[35m" "$(ab::ansi::fg magenta)"
_vb "fg cyan → ESC[36m" "$ESC[36m" "$(ab::ansi::fg cyan)"
_vb "fg white → ESC[37m" "$ESC[37m" "$(ab::ansi::fg white)"
_vb "fg black → ESC[30m" "$ESC[30m" "$(ab::ansi::fg black)"
_vb "fg yellow → ESC[33m" "$ESC[33m" "$(ab::ansi::fg yellow)"
_vb "fg bright_red → ESC[91m" "$ESC[91m" "$(ab::ansi::fg bright_red)"
_vb "fg bright_blue → ESC[94m" "$ESC[94m" "$(ab::ansi::fg bright_blue)"
_vb "fg default → ESC[39m" "$ESC[39m" "$(ab::ansi::fg default)"
_vb "fg (no arg) → ESC[39m" "$ESC[39m" "$(ab::ansi::fg)"
_vb "fg unknown color → ESC[39m" "$ESC[39m" "$(ab::ansi::fg nosuchcolor)"
_vb "fg MAGENTA is case-insensitive → ESC[35m" "$ESC[35m" "$(ab::ansi::fg MAGENTA)"
_vb "bg yellow → ESC[43m" "$ESC[43m" "$(ab::ansi::bg yellow)"
_vb "bg magenta → ESC[45m" "$ESC[45m" "$(ab::ansi::bg magenta)"
_vb "bg bright_white → ESC[107m" "$ESC[107m" "$(ab::ansi::bg bright_white)"
_vb "bg (no arg) → ESC[49m" "$ESC[49m" "$(ab::ansi::bg)"

echo "══ ansi: 256-color and truecolor ══"
_vb "fg256 208 → ESC[38;5;208m" "$ESC[38;5;208m" "$(ab::ansi::fg256 208)"
_vb "fg256 default 15" "$ESC[38;5;15m" "$(ab::ansi::fg256)"
_vb "bg256 17 → ESC[48;5;17m" "$ESC[48;5;17m" "$(ab::ansi::bg256 17)"
_vb "bg256 default 0" "$ESC[48;5;0m" "$(ab::ansi::bg256)"
_vb "fg_rgb 255 100 0" "$ESC[38;2;255;100;0m" "$(ab::ansi::fg_rgb 255 100 0)"
_vb "fg_rgb defaults 255 255 255" "$ESC[38;2;255;255;255m" "$(ab::ansi::fg_rgb)"
_vb "bg_rgb 10 20 30" "$ESC[48;2;10;20;30m" "$(ab::ansi::bg_rgb 10 20 30)"
_vb "bg_rgb defaults 0 0 0" "$ESC[48;2;0;0;0m" "$(ab::ansi::bg_rgb)"

echo "══ ansi: strip ══"
_ve "strip removes SGR codes" "red plain" "$(ab::ansi::strip "$ESC[31mred$ESC[0m plain")"
_ve "strip removes cursor/erase/pos codes" "xyz" "$(ab::ansi::strip "x${ESC}[2Ky${ESC}[10;20Hz")"
_ve "strip leaves plain text alone" "plain text" "$(ab::ansi::strip "plain text")"

echo "══ ansi: capability detection ══"
ab::ansi::supports_color 2>/dev/null; _v "supports_color on non-TTY stdout → rc1" 1 $?
_vb "color_depth on non-TTY stdout → 0" "0" "$(ab::ansi::color_depth)"
export AB_ANSI_FORCE=1
ab::ansi::supports_color; _v "supports_color with AB_ANSI_FORCE=1 → rc0" 0 $?
TERM=xterm-256color COLORTERM=truecolor ab::ansi::color_depth >/dev/null # warm
_vb "color_depth forced + COLORTERM=truecolor → 16777216" "16777216" "$(TERM=xterm-256color COLORTERM=truecolor ab::ansi::color_depth)"
_vb "color_depth forced + TERM 256color (empty COLORTERM) → 256" "256" "$(TERM=xterm-256color COLORTERM= ab::ansi::color_depth)"
_vb "color_depth forced + TERM vt100 → 8" "8" "$(TERM=vt100 COLORTERM= ab::ansi::color_depth)"
AB_ANSI_FORCE=0

echo "══ ansi: composed example (banner) ══"
_banner="$(printf '%s%s%s' "$(ab::ansi::fg_rgb 255 100 0)" "Orange" "$(ab::ansi::reset)")"
_vb "banner = fg_rgb bytes + text + reset" "$ESC[38;2;255;100;0mOrange$ESC[0m" "$_banner"
_vb "banner stripped → Orange" "Orange" "$(ab::ansi::strip "$_banner")"

echo "══ ansi: composed example (progress line redraw) ══"
export AB_ANSI_FORCE=1
_step1="$(ab::ansi::erase_line)50% done"
_vb "progress redraw starts with erase_line bytes" "$ESC[2K"$'\r'"50% done" "${_step1}"
AB_ANSI_FORCE=0

echo "══ assert: value assertions ══"
ab::assert::reset
ab::assert::eq "two equals two" "2" "2"; _v "eq pass → rc0" 0 $?
_ve "eq pass records 1" "1" "$(ab::assert::passed)"
ab::assert::reset
ab::assert::eq "mismatch" "a" "b" 2>/dev/null; _v "eq fail → rc1" 1 $?
_ve "eq fail records 1" "1" "$(ab::assert::failed)"
ab::assert::reset
ab::assert::ne "different" "a" "b"; _v "ne (a vs b) → rc0" 0 $?
ab::assert::null "empty" ""; _v "null on empty → rc0" 0 $?
ab::assert::not_null "value" "hello"; _v "not_null on value → rc0" 0 $?
ab::assert::empty "empty2" ""; _v "empty is alias of null → rc0" 0 $?
ab::assert::not_empty "value2" "hello"; _v "not_empty is alias of not_null → rc0" 0 $?
ab::assert::contains "has world" "hello world" "world"; _v "contains substring → rc0" 0 $?
ab::assert::not_contains "no xyz" "hello world" "xyz"; _v "not_contains absent → rc0" 0 $?
ab::assert::matches "id pattern" "user_123" '^[a-z]+_[0-9]+$'; _v "matches regex → rc0" 0 $?
ab::assert::not_matches "no digits" "hello" '^[0-9]+$'; _v "not_matches → rc0" 0 $?
ab::assert::gt "10>5" 10 5; _v "gt 10 5 → rc0" 0 $?
ab::assert::lt "3<7" 3 7; _v "lt 3 7 → rc0" 0 $?
ab::assert::gte "5>=5" 5 5; _v "gte equal → rc0" 0 $?
ab::assert::lte "5<=5" 5 5; _v "lte equal → rc0" 0 $?
_ve "assert counters at end: 13 passed 0 failed" "13/0" "$(ab::assert::passed)/$(ab::assert::failed)"

echo "══ assert: command assertions ══"
ab::assert::reset
ab::assert::true "hostname file" test -f /etc/hostname; _v "true with test -f existing → rc0" 0 $?
ab::assert::false "missing file" test -f /nonexistent-file-xyz; _v "false with test -f missing → rc0" 0 $?
touch "/tmp/ab_verify_doc_file"; mkdir -p "/tmp/ab_verify_doc_dir"
ab::assert::file_exists "tmp file" /tmp/ab_verify_doc_file; _v "file_exists → rc0" 0 $?
ab::assert::dir_exists "tmp dir" /tmp/ab_verify_doc_dir; _v "dir_exists → rc0" 0 $?
ab::assert::cmd_exists "bash" bash; _v "cmd_exists bash → rc0" 0 $?
ab::assert::cmd_exists "nope" nosuchcmd-verify-xyz 2>/dev/null; _v "cmd_exists missing → rc1" 1 $?
ab::assert::exits_ok "true" true; _v "exits_ok true → rc0" 0 $?
ab::assert::exits_fail "false" false; _v "exits_fail false → rc0" 0 $?
ab::assert::output_eq "echo hello" "hello" echo hello; _v "output_eq → rc0" 0 $?
ab::assert::output_contains "ell" ell echo hello; _v "output_contains → rc0" 0 $?
ab::assert::reset
ab::assert::output_eq "wrong" "hello" echo world 2>/dev/null; _v "output_eq mismatch → rc1" 1 $?

echo "══ assert: suite management ══"
ab::assert::reset
ab::assert::suite_begin "DB tests"
ab::assert::suite_begin "users table"
ab::assert::eq "row count" "5" "5"
ab::assert::suite_end
ab::assert::suite_end
_ve "nested suite runs assertion" "1" "$(ab::assert::passed)"
_suite_out="$(ab::assert::suite_begin "S")"
_vb "suite_begin prints ESC[1m bold" "$ESC[1m" "$(printf '%s' "${_suite_out}" | grep -o "$(printf '%b' '\033\[1m')" )"
_vb "suite_begin reset byte present" "$ESC[0m" "$(printf '%s' "${_suite_out}" | grep -o "$(printf '%b' '\033\[0m')")"
_vb "suite_begin has NO literal backslash-033 text" "no" "$( [[ "${_suite_out}" == *"\\033"* ]] && echo yes || echo no )"
ab::assert::suite_end
_nested="$(ab::assert::suite_begin "Outer"; ab::assert::suite_begin "Inner")"
_ve "nested: depth-1 flush-left, depth-2 indented two spaces" "yes" "$( [[ "${_nested}" == $'\n\033[1mOuter\033[0m\n\n  \033[1mInner\033[0m' ]] && echo yes || echo no )"
ab::assert::suite_end
ab::assert::suite_end
_ve "suite_end pops stack to 0" "0" "${#_AB_ASSERT_SUITE_STACK[@]}"

echo "══ assert: test blocks, skip, todo ══"
ab::assert::reset
(ab::assert::test "failing block" false) >/dev/null 2>&1 && _t_rc=0 || _t_rc=$?
_v "test propagates rc of false → 1" 1 "${_t_rc}"
_ve "test records nothing itself" "0/0" "$(ab::assert::passed)/$(ab::assert::failed)"
ab::assert::test "passing block" ab::assert::eq "inner" x x
_ve "test runs assertions that count" "1" "$(ab::assert::passed)"
ab::assert::reset
ab::assert::skip "slow network test" "not ready yet" >/dev/null
_ve "skip records 1" "1" "$(ab::assert::skipped)"
ab::assert::todo "planned feature" >/dev/null
_v "todo increments TEST_NUM" 2 "${_AB_ASSERT_TEST_NUM}"

echo "══ assert: reports ══"
ab::assert::reset
ab::assert::eq "a" x x; ab::assert::eq "b" y y; ab::assert::skip "s" "why" >/dev/null
_report="$(ab::assert::report)"
_ve "report rc = failed count" "0" "$?"
_ve "report shows Passed: 2" "yes" "$( [[ "${_report}" == *"Passed:  2"* ]] && echo yes || echo no )"
_ve "report shows Skipped: 1" "yes" "$( [[ "${_report}" == *"Skipped: 1"* ]] && echo yes || echo no )"
_tap="$(ab::assert::tap_report)"
_ve "tap_report header" "TAP version 13" "$(printf '%s\n' "${_tap}" | head -1)"
_ve "tap_report plan = 1..3" "1..3" "$(printf '%s\n' "${_tap}" | sed -n 2p)"
ab::assert::reset
ab::assert::eq "bad" a b 2>/dev/null
ab::assert::report >/dev/null; _v "report rc equals failures (1)" 1 $?

echo "══ assert: verbose and bail ══"
ab::assert::reset
ab::assert::set_verbose 1
_vp="$(ab::assert::eq "visible" x x)"
_ve "verbose PASS line printed" "yes" "$( [[ "${_vp}" == *"PASS"* ]] && echo yes || echo no )"
ab::assert::set_verbose 0
_vp2="$(ab::assert::eq "invisible" x x)"
_ve "non-verbose pass prints nothing" "" "${_vp2}"
ab::assert::reset
ab::assert::set_bail 1
(ab::assert::eq "bail" a b) >/dev/null 2>&1 && _b_rc=0 || _b_rc=$?
_v "bail=1 exits the shell with rc1 on first failure" 1 "${_b_rc}"
ab::assert::set_bail 0
ab::assert::reset

echo "══ assert: reset clears everything ══"
ab::assert::eq "x" 1 1; ab::assert::skip "s" "r" >/dev/null
ab::assert::reset >/dev/null
_ve "reset zeroes counters" "0/0/0" "$(ab::assert::passed)/$(ab::assert::failed)/$(ab::assert::skipped)"
_ve "reset zeroes TEST_NUM" "0" "${_AB_ASSERT_TEST_NUM}"

rm -f "/tmp/ab_verify_doc_file"; rmdir "/tmp/ab_verify_doc_dir" 2>/dev/null

echo
if [[ "${FAILS}" -eq 0 ]]; then
  printf 'ALL VERIFICATIONS PASSED\n'
  exit 0
fi
printf '%d VERIFICATIONS FAILED\n' "${FAILS}"
exit 1
