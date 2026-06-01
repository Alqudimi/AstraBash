#!/usr/bin/env bash
# =============================================================================
# Test Suite: validate module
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
  "$@" 2>/dev/null && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Load runtime + validate module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import validate

# ---------------------------------------------------------------------------
_t_hdr "is_email"

_t_true "email: simple" ab::validate::is_email "user@example.com"
_t_true "email: with dots" ab::validate::is_email "first.last@sub.domain.org"
_t_true "email: with plus" ab::validate::is_email "user+tag@example.com"
_t_true "email: with hyphen domain" ab::validate::is_email "user@my-domain.co.uk"
_t_false "email: no @" ab::validate::is_email "userexample.com"
_t_false "email: no domain" ab::validate::is_email "user@"
_t_false "email: no TLD" ab::validate::is_email "user@domain"
_t_false "email: empty" ab::validate::is_email ""

# ---------------------------------------------------------------------------
_t_hdr "is_url"

_t_true "url: http" ab::validate::is_url "http://example.com"
_t_true "url: https" ab::validate::is_url "https://example.com/path"
_t_true "url: with query" ab::validate::is_url "https://example.com/path?q=1&r=2"
_t_true "url: ftp" ab::validate::is_url "ftp://files.example.com/file.txt"
_t_false "url: no scheme" ab::validate::is_url "example.com"
_t_false "url: empty" ab::validate::is_url ""

# ---------------------------------------------------------------------------
_t_hdr "is_ipv4"

_t_true "ipv4: typical" ab::validate::is_ipv4 "192.168.1.1"
_t_true "ipv4: all zeros" ab::validate::is_ipv4 "0.0.0.0"
_t_true "ipv4: broadcast" ab::validate::is_ipv4 "255.255.255.255"
_t_true "ipv4: loopback" ab::validate::is_ipv4 "127.0.0.1"
_t_false "ipv4: octet >255" ab::validate::is_ipv4 "256.0.0.1"
_t_false "ipv4: only 3 octets" ab::validate::is_ipv4 "192.168.1"
_t_false "ipv4: letters" ab::validate::is_ipv4 "192.168.a.1"
_t_false "ipv4: empty" ab::validate::is_ipv4 ""

# ---------------------------------------------------------------------------
_t_hdr "is_ipv6"

_t_true "ipv6: full form" ab::validate::is_ipv6 "2001:0db8:85a3:0000:0000:8a2e:0370:7334"
_t_true "ipv6: compressed" ab::validate::is_ipv6 "2001:db8::1"
_t_true "ipv6: loopback" ab::validate::is_ipv6 "::1"
_t_false "ipv6: too many groups" ab::validate::is_ipv6 "2001:db8:85a3:0:0:8a2e:370:7334:extra"
_t_false "ipv6: invalid chars" ab::validate::is_ipv6 "2001:xyz8::1"
_t_false "ipv6: empty" ab::validate::is_ipv6 ""

# ---------------------------------------------------------------------------
_t_hdr "is_cidr"

_t_true "cidr: /24" ab::validate::is_cidr "192.168.1.0/24"
_t_true "cidr: /32" ab::validate::is_cidr "10.0.0.1/32"
_t_true "cidr: /0" ab::validate::is_cidr "0.0.0.0/0"
_t_false "cidr: prefix >32" ab::validate::is_cidr "10.0.0.0/33"
_t_false "cidr: no prefix" ab::validate::is_cidr "192.168.1.1"
_t_false "cidr: invalid IP" ab::validate::is_cidr "999.0.0.0/24"

# ---------------------------------------------------------------------------
_t_hdr "is_port"

_t_true "port: 80" ab::validate::is_port "80"
_t_true "port: 443" ab::validate::is_port "443"
_t_true "port: 1" ab::validate::is_port "1"
_t_true "port: 65535" ab::validate::is_port "65535"
_t_false "port: 0" ab::validate::is_port "0"
_t_false "port: 65536" ab::validate::is_port "65536"
_t_false "port: negative" ab::validate::is_port "-1"
_t_false "port: non-numeric" ab::validate::is_port "http"

# ---------------------------------------------------------------------------
_t_hdr "numeric types"

_t_true "is_integer: positive" ab::validate::is_integer "42"
_t_true "is_integer: negative" ab::validate::is_integer "-42"
_t_true "is_integer: zero" ab::validate::is_integer "0"
_t_false "is_integer: float" ab::validate::is_integer "3.14"
_t_false "is_integer: alpha" ab::validate::is_integer "abc"
_t_false "is_integer: empty" ab::validate::is_integer ""

_t_true "is_positive_integer: 1" ab::validate::is_positive_integer "1"
_t_true "is_positive_integer: 100" ab::validate::is_positive_integer "100"
_t_false "is_positive_integer: 0" ab::validate::is_positive_integer "0"
_t_false "is_positive_integer: neg" ab::validate::is_positive_integer "-5"

_t_true "is_float: 3.14" ab::validate::is_float "3.14"
_t_true "is_float: -0.5" ab::validate::is_float "-0.5"
_t_true "is_float: 1e10" ab::validate::is_float "1e10"
_t_true "is_float: 1.5E-3" ab::validate::is_float "1.5E-3"
_t_false "is_float: alpha" ab::validate::is_float "abc"
_t_false "is_float: empty" ab::validate::is_float ""

_t_true "is_numeric: int" ab::validate::is_numeric "42"
_t_true "is_numeric: float" ab::validate::is_numeric "3.14"
_t_false "is_numeric: alpha" ab::validate::is_numeric "abc"

# ---------------------------------------------------------------------------
_t_hdr "character class validators"

_t_true "is_alpha: abc" ab::validate::is_alpha "abc"
_t_true "is_alpha: ABC" ab::validate::is_alpha "ABC"
_t_false "is_alpha: abc1" ab::validate::is_alpha "abc1"
_t_false "is_alpha: empty" ab::validate::is_alpha ""

_t_true "is_alphanumeric: abc123" ab::validate::is_alphanumeric "abc123"
_t_true "is_alphanumeric: ABC" ab::validate::is_alphanumeric "ABC"
_t_false "is_alphanumeric: space" ab::validate::is_alphanumeric "abc 123"
_t_false "is_alphanumeric: hyphen" ab::validate::is_alphanumeric "abc-123"

_t_true "is_hex: 0xDEAD" ab::validate::is_hex "0xDEADBEEF"
_t_true "is_hex: plain hex" ab::validate::is_hex "deadbeef"
_t_true "is_hex: uppercase" ab::validate::is_hex "DEADBEEF"
_t_false "is_hex: has g" ab::validate::is_hex "deadgood"
_t_false "is_hex: empty" ab::validate::is_hex ""

_t_true "is_base64: valid" ab::validate::is_base64 "SGVsbG8gV29ybGQ="
_t_true "is_base64: no padding" ab::validate::is_base64 "YWJj"
_t_false "is_base64: invalid char" ab::validate::is_base64 "SGVs@G8="

# ---------------------------------------------------------------------------
_t_hdr "is_uuid"

_t_true "uuid: v4 typical" ab::validate::is_uuid "550e8400-e29b-41d4-a716-446655440000"
_t_true "uuid: all lowercase" ab::validate::is_uuid "6ba7b810-9dad-11d1-80b4-00c04fd430c8"
_t_true "uuid: uppercase" ab::validate::is_uuid "6BA7B810-9DAD-11D1-80B4-00C04FD430C8"
_t_false "uuid: missing group" ab::validate::is_uuid "550e8400-e29b-41d4-a716"
_t_false "uuid: no hyphens" ab::validate::is_uuid "550e8400e29b41d4a716446655440000"
_t_false "uuid: too short" ab::validate::is_uuid "550e8400-e29b"
_t_false "uuid: empty" ab::validate::is_uuid ""

# ---------------------------------------------------------------------------
_t_hdr "is_semver"

_t_true "semver: core" ab::validate::is_semver "1.2.3"
_t_true "semver: with pre" ab::validate::is_semver "1.2.3-alpha.1"
_t_true "semver: with build" ab::validate::is_semver "1.2.3+build.20"
_t_true "semver: v-prefix" ab::validate::is_semver "v1.2.3"
_t_false "semver: missing patch" ab::validate::is_semver "1.2"
_t_false "semver: empty" ab::validate::is_semver ""

# ---------------------------------------------------------------------------
_t_hdr "is_date / is_time"

_t_true "date: ISO 2024-01-15" ab::validate::is_date "2024-01-15"
_t_true "date: ISO year boundary" ab::validate::is_date "2000-12-31"
_t_false "date: US format w/iso fmt" ab::validate::is_date "01/15/2024"
_t_true "date: US format specified" ab::validate::is_date "01/15/2024" "us"
_t_false "date: missing dashes" ab::validate::is_date "20240115"
_t_false "date: empty" ab::validate::is_date ""

_t_true "time: HH:MM" ab::validate::is_time "14:30"
_t_true "time: HH:MM:SS" ab::validate::is_time "23:59:59"
_t_true "time: midnight" ab::validate::is_time "00:00:00"
_t_false "time: 24:00" ab::validate::is_time "24:00"
_t_false "time: seconds overflow" ab::validate::is_time "12:30:60"
_t_false "time: empty" ab::validate::is_time ""

# ---------------------------------------------------------------------------
_t_hdr "is_slug / is_hostname"

_t_true "slug: simple" ab::validate::is_slug "my-slug"
_t_true "slug: with numbers" ab::validate::is_slug "my-slug-123"
_t_true "slug: single char" ab::validate::is_slug "a"
_t_false "slug: uppercase" ab::validate::is_slug "My-Slug"
_t_false "slug: spaces" ab::validate::is_slug "my slug"
_t_false "slug: leading hyphen" ab::validate::is_slug "-slug"
_t_false "slug: trailing hyphen" ab::validate::is_slug "slug-"
_t_false "slug: empty" ab::validate::is_slug ""

_t_true "hostname: simple" ab::validate::is_hostname "example.com"
_t_true "hostname: subdomain" ab::validate::is_hostname "my.server.example.com"
_t_true "hostname: with hyphen" ab::validate::is_hostname "my-server.example.com"
_t_false "hostname: starts hyphen" ab::validate::is_hostname "-example.com"
_t_false "hostname: empty" ab::validate::is_hostname ""

# ---------------------------------------------------------------------------
_t_hdr "length / content guards"

_t_true "not_empty: hello" ab::validate::not_empty "hello"
_t_false "not_empty: empty string" ab::validate::not_empty ""

_t_true "min_len: 5 >= 3" ab::validate::min_len "hello" 3
_t_true "min_len: exact match" ab::validate::min_len "hi" 2
_t_false "min_len: too short" ab::validate::min_len "hi" 5

_t_true "max_len: 5 <= 10" ab::validate::max_len "hello" 10
_t_true "max_len: exact match" ab::validate::max_len "hello" 5
_t_false "max_len: too long" ab::validate::max_len "hello world" 5

_t_true "exact_len: matches" ab::validate::exact_len "hello" 5
_t_false "exact_len: short" ab::validate::exact_len "hi" 5
_t_false "exact_len: long" ab::validate::exact_len "hello world" 5

# ---------------------------------------------------------------------------
_t_hdr "matches / not_matches"

_t_true "matches: digit" ab::validate::matches "abc123" "[0-9]"
_t_true "matches: full string" ab::validate::matches "hello" "^hello$"
_t_false "matches: no match" ab::validate::matches "hello" "^[0-9]+$"

_t_true "not_matches: no digit" ab::validate::not_matches "abc" "[0-9]"
_t_false "not_matches: has digit" ab::validate::not_matches "abc1" "[0-9]"

# ---------------------------------------------------------------------------
_t_hdr "one_of / not_one_of"

_t_true "one_of: match first" ab::validate::one_of "red" "red" "green" "blue"
_t_true "one_of: match last" ab::validate::one_of "blue" "red" "green" "blue"
_t_false "one_of: no match" ab::validate::one_of "purple" "red" "green" "blue"
_t_false "one_of: empty list" ab::validate::one_of "red"

_t_true "not_one_of: not in list" ab::validate::not_one_of "purple" "red" "green"
_t_false "not_one_of: in list" ab::validate::not_one_of "red" "red" "green"

# ---------------------------------------------------------------------------
_t_hdr "in_range"

_t_true "in_range: 50 in 0-100" ab::validate::in_range "50" "0" "100"
_t_true "in_range: at lower bound" ab::validate::in_range "0" "0" "100"
_t_true "in_range: at upper bound" ab::validate::in_range "100" "0" "100"
_t_false "in_range: below lower" ab::validate::in_range "-1" "0" "100"
_t_false "in_range: above upper" ab::validate::in_range "101" "0" "100"
_t_true "in_range: float 3.14" ab::validate::in_range "3.14" "0" "10"
_t_false "in_range: non-numeric" ab::validate::in_range "abc" "0" "100"

# ---------------------------------------------------------------------------
_t_hdr "is_file / is_dir / is_executable"

_tmp_file="$(mktemp /tmp/ab_validate_test_XXXXXX)"
_tmp_dir="$(mktemp -d /tmp/ab_validate_dir_XXXXXX)"
chmod +x "${_tmp_file}"

_t_true "is_file: temp file" ab::validate::is_file "${_tmp_file}"
_t_false "is_file: directory" ab::validate::is_file "${_tmp_dir}"
_t_false "is_file: non-existent" ab::validate::is_file "/no_such_file_xyzabc"
_t_true "is_dir: temp dir" ab::validate::is_dir "${_tmp_dir}"
_t_false "is_dir: file" ab::validate::is_dir "${_tmp_file}"
_t_true "is_executable: chmod +x" ab::validate::is_executable "${_tmp_file}"

rm -f "${_tmp_file}"
rmdir "${_tmp_dir}"

# ---------------------------------------------------------------------------
_t_hdr "assert"

# Passing assertion must not exit
ab::validate::assert "user@example.com" is_email
_t_ok "assert: passing assertion does not throw"

# Failing assertion must return non-zero
_assert_fail_test() {
  ab::validate::assert "not-an-email" is_email 2>/dev/null
}
_t_false "assert: failing assertion returns non-zero" _assert_fail_test

# Custom message test (just confirm it returns non-zero)
_assert_custom_msg() {
  ab::validate::assert "" not_empty --msg "field cannot be empty" 2>/dev/null
}
_t_false "assert: custom --msg on failure returns non-zero" _assert_custom_msg

# ---------------------------------------------------------------------------
_t_hdr "all / any"

_t_true "all: both pass" ab::validate::all "hello123" is_alphanumeric not_empty
_t_false "all: one fails" ab::validate::all "hello 123" is_alphanumeric not_empty
_t_false "all: empty fails not_empty" ab::validate::all "" not_empty is_alphanumeric

_t_true "any: first passes" ab::validate::any "42" is_integer is_email
_t_true "any: second passes" ab::validate::any "user@x.com" is_integer is_email
_t_false "any: none pass" ab::validate::any "not either" is_integer is_email

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
