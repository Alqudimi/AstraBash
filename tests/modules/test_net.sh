#!/usr/bin/env bash
# =============================================================================
# Test Suite: net module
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
  ("$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }

# Load runtime + net module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import net

# ---------------------------------------------------------------------------
_t_hdr "IPv4 Validation"

_t_true "is_ipv4: valid 192.168.1.1" ab::net::is_ipv4 "192.168.1.1"
_t_true "is_ipv4: valid 0.0.0.0" ab::net::is_ipv4 "0.0.0.0"
_t_true "is_ipv4: valid 255.255.255.255" ab::net::is_ipv4 "255.255.255.255"
_t_true "is_ipv4: valid 10.0.0.1" ab::net::is_ipv4 "10.0.0.1"
_t_false "is_ipv4: alpha chars" ab::net::is_ipv4 "abc.def.ghi.jkl"
_t_false "is_ipv4: octet > 255" ab::net::is_ipv4 "256.0.0.1"
_t_false "is_ipv4: too few octets" ab::net::is_ipv4 "192.168.1"
_t_false "is_ipv4: empty string" ab::net::is_ipv4 ""
_t_false "is_ipv4: IPv6 address" ab::net::is_ipv4 "::1"

# ---------------------------------------------------------------------------
_t_hdr "IPv6 Validation"

_t_true "is_ipv6: loopback ::1" ab::net::is_ipv6 "::1"
_t_true "is_ipv6: full form" ab::net::is_ipv6 "2001:0db8:85a3:0000:0000:8a2e:0370:7334"
_t_true "is_ipv6: compressed" ab::net::is_ipv6 "2001:db8::1"
_t_false "is_ipv6: plain IPv4" ab::net::is_ipv6 "192.168.1.1"
_t_false "is_ipv6: empty string" ab::net::is_ipv6 ""

# ---------------------------------------------------------------------------
_t_hdr "URL Parsing"

_t_eq "parse_url: proto" "https" "$(ab::net::parse_url "https://example.com/path" "proto")"
_t_eq "parse_url: host" "example.com" "$(ab::net::parse_url "https://example.com/path" "host")"
_t_eq "parse_url: path" "/path" "$(ab::net::parse_url "https://example.com/path" "path")"
_t_eq "parse_url: port" "8080" "$(ab::net::parse_url "http://example.com:8080/api" "port")"
_t_eq "parse_url: no port" "" "$(ab::net::parse_url "https://example.com/" "port")"
_t_eq "parse_url: http" "http" "$(ab::net::parse_url "http://example.com" "proto")"
_t_eq "parse_url: root path" "/" "$(ab::net::parse_url "https://example.com" "path")"

# ---------------------------------------------------------------------------
_t_hdr "URL Building"

_t_eq "build_url: https no port" \
  "https://example.com/api" "$(ab::net::build_url "https" "example.com" "" "/api")"
_t_eq "build_url: http with port" \
  "http://localhost:8080/v1" "$(ab::net::build_url "http" "localhost" "8080" "/v1")"
_t_eq "build_url: ftp" \
  "ftp://files.example.com/" "$(ab::net::build_url "ftp" "files.example.com" "" "/")"

# ---------------------------------------------------------------------------
_t_hdr "Hostname"

HOST="$(ab::net::hostname 2>/dev/null)"
_t_true "hostname: non-empty" test -n "${HOST}"

# ---------------------------------------------------------------------------
_t_hdr "Local IP"

MY_IP="$(ab::net::my_ip 2>/dev/null)"
_t_true "my_ip: non-empty" test -n "${MY_IP}"

# ---------------------------------------------------------------------------
_t_hdr "Port Open (localhost checks)"

# Port 22 (ssh) - may or may not be open; just test the function runs
if ab::net::port_open "127.0.0.1" "65534" 1 2>/dev/null; then
  _t_skip "port_open: port 65534 unexpectedly open (skip)"
else
  _t_ok "port_open: port 65534 closed on localhost"
fi

# ---------------------------------------------------------------------------
_t_hdr "DNS Lookup"

if command -v dig &>/dev/null || command -v nslookup &>/dev/null || command -v host &>/dev/null || command -v getent &>/dev/null; then
  DNS_RESULT="$(ab::net::dns_lookup "localhost" "A" 2>/dev/null)"
  _t_true "dns_lookup: localhost resolves" test -n "${DNS_RESULT:-}"
else
  _t_skip "dns_lookup: no DNS tools available"
fi

# ---------------------------------------------------------------------------
_t_hdr "Interfaces"

if command -v ip &>/dev/null || command -v ifconfig &>/dev/null; then
  IFACES="$(ab::net::interfaces 2>/dev/null)"
  _t_true "interfaces: returns at least one" test -n "${IFACES}"
else
  _t_skip "interfaces: ip/ifconfig not available in this environment"
fi

# ---------------------------------------------------------------------------
_t_hdr "Module Registration"

_t_true "net module is loaded" ab::registry::is_loaded "net"
_t_true "ab::net::is_ipv4 registered" ab::registry::func_registered "ab::net::is_ipv4"
_t_true "ab::net::parse_url registered" ab::registry::func_registered "ab::net::parse_url"
_t_true "ab::net::build_url registered" ab::registry::func_registered "ab::net::build_url"
_t_true "ab::net::hostname registered" ab::registry::func_registered "ab::net::hostname"
_t_true "ab::net::port_open registered" ab::registry::func_registered "ab::net::port_open"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  Passed:  %d\n' "${TESTS_PASSED}"
printf '  Failed:  %d\n' "${TESTS_FAILED}"
printf '\n'

[[ "${TESTS_FAILED}" -eq 0 ]]
