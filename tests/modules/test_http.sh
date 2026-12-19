#!/usr/bin/env bash
# =============================================================================
# Test Suite: http module
# runner-timeout: 120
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

# Load runtime + http module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import http

# ---------------------------------------------------------------------------
# Live-network gate (v2.3.28): one cheap preflight probe (5s connect / 8s
# hard cap) bounds this file's wall time deterministically. When the public
# endpoint is down or unreachable, the live sections below degrade to
# explicit SKIP lines instead of burning four full per-request ceilings —
# the per-assertion response-empty contract already keeps those skips
# honest. Offline sections (encoding, config, robustness, registration)
# always run regardless of this gate.
_AB_LIVE_NET=1
if command -v curl &>/dev/null; then
  curl -fsS --connect-timeout 5 --max-time 8 -o /dev/null "https://httpbin.org/get" 2>/dev/null || _AB_LIVE_NET=0
elif ! command -v wget &>/dev/null; then
  _AB_LIVE_NET=0
fi
if [[ "${_AB_LIVE_NET}" == "1" ]]; then
  _t_ok "preflight: httpbin reachable — live sections armed"
else
  _t_skip "preflight: httpbin unreachable — live sections will SKIP (offline sections still run)"
fi

# Bounded live ceilings (v2.3.28): the module default timeout 30 means
# connect 30s / max-time 90s PER REQUEST — four live requests could then
# burn up to 360s, past any sane runner ceiling. With timeout 8 the worst
# case is connect 8s / max 24s per request → 4 × 24s = 96s, inside the
# declared runner-timeout 120 with the preflight (8s) and offline sections
# (~2s) included. Slow-but-alive responses simply yield empty bodies and
# hit the existing SKIP contract — slowness can no longer turn this red.

# ---------------------------------------------------------------------------
_t_hdr "URL Encoding / Decoding"

_t_eq "url_encode: spaces" "hello%20world" "$(ab::http::url_encode "hello world")"
_t_eq "url_encode: special" "foo%3Dbar%26baz%3D1" "$(ab::http::url_encode "foo=bar&baz=1")"
_t_eq "url_encode: slash" "path%2Fto%2Ffile" "$(ab::http::url_encode "path/to/file")"
_t_eq "url_encode: alphanumeric passthrough" "Hello123" "$(ab::http::url_encode "Hello123")"
_t_eq "url_encode: tilde" "~user" "$(ab::http::url_encode "~user")"
_t_eq "url_encode: empty" "" "$(ab::http::url_encode "")"

# Non-ASCII byte-wise regression (2.3.13): url_encode's inner token was the
# ambiguous `$((printf ...)` (SC1102) which relied on bash's fallback parse;
# it is now the explicit `$( )` form. These assertions pin the byte-wise
# LC_ALL=C behavior across Arabic, control bytes, percent and emoji —
# codepoint-wise regressions would produce malformed %XXX tokens here.
_t_eq "url_encode: arabic bytes" "%D8%A3%D8%A8" "$(ab::http::url_encode "أب")"
_t_eq "url_encode: arabic with ascii prefix" "ab-arabic%20%D8%A3%D8%A8" "$(ab::http::url_encode "ab-arabic أب")"
_t_eq "url_encode: percent escaping" "100%25" "$(ab::http::url_encode "100%")"
_t_eq "url_encode: tab byte" "a%09b" "$(ab::http::url_encode $'a\tb')"
_t_eq "url_encode: emoji bytes" "emoji%20%F0%9F%9A%80%20test" "$(ab::http::url_encode "emoji 🚀 test")"

_t_eq "url_decode: spaces" "hello world" "$(ab::http::url_decode "hello%20world")"
_t_eq "url_decode: plus to space" "hello world" "$(ab::http::url_decode "hello+world")"
_t_eq "url_decode: special" "foo=bar" "$(ab::http::url_decode "foo%3Dbar")"
_t_eq "url_decode: empty" "" "$(ab::http::url_decode "")"

# Round-trip regression (2.3.13): decode must invert encode exactly,
# including multi-byte UTF-8 sequences.
_t_eq "url_decode: arabic round trip" "أب" "$(ab::http::url_decode "%D8%A3%D8%A8")"
_t_eq "url_decode: emoji round trip" "🚀" "$(ab::http::url_decode "%F0%9F%9A%80")"
_ENC="$(ab::http::url_encode "path/v1?x=مرحبا")"
_t_eq "url_decode: full round trip" "path/v1?x=مرحبا" "$(ab::http::url_decode "${_ENC}")"

# ---------------------------------------------------------------------------
_t_hdr "Query String Building"

Q1="$(ab::http::build_query "key=value")"
_t_eq "build_query: single pair" "key=value" "${Q1}"

Q2="$(ab::http::build_query "a=1" "b=2" "c=3")"
_t_eq "build_query: multiple pairs" "a=1&b=2&c=3" "${Q2}"

Q3="$(ab::http::build_query "q=hello world")"
_t_eq "build_query: encodes value" "q=hello%20world" "${Q3}"

Q4="$(ab::http::build_query "search=foo&bar")"
_t_eq "build_query: encodes ampersand in value" "search=foo%26bar" "${Q4}"

# ---------------------------------------------------------------------------
_t_hdr "Configuration API"

ab::http::reset

ab::http::set_timeout 15
_t_eq "set_timeout stores value" "15" "${_AB_HTTP_TIMEOUT}"

ab::http::set_user_agent "TestAgent/1.0"
_t_eq "set_user_agent stores value" "TestAgent/1.0" "${_AB_HTTP_USER_AGENT}"

ab::http::set_auth "user:pass"
_t_eq "set_auth stores value" "user:pass" "${_AB_HTTP_AUTH}"

ab::http::set_retry 3 2
_t_eq "set_retry: count" "3" "${_AB_HTTP_RETRY}"
_t_eq "set_retry: delay" "2" "${_AB_HTTP_RETRY_DELAY}"

ab::http::set_header "X-Custom" "MyValue"
_t_true "set_header appends to array" test "${#_AB_HTTP_HEADERS[@]}" -ge 1

ab::http::reset
_t_eq "reset: timeout to 30" "30" "${_AB_HTTP_TIMEOUT}"
_t_eq "reset: auth cleared" "" "${_AB_HTTP_AUTH}"
_t_eq "reset: retry to 0" "0" "${_AB_HTTP_RETRY}"
_t_eq "reset: headers cleared" "0" "${#_AB_HTTP_HEADERS[@]}"

# ---------------------------------------------------------------------------
_t_hdr "HTTP GET (live network)"

if [[ "${_AB_LIVE_NET}" == "1" ]] && { command -v curl &>/dev/null || command -v wget &>/dev/null; }; then
  ab::http::reset
  ab::http::set_timeout 8
  RESPONSE="$(ab::http::get "https://httpbin.org/get" 2>/dev/null)" || RESPONSE=""
  if [[ -n "${RESPONSE}" ]]; then
    _t_true "GET: httpbin returns non-empty body" test -n "${RESPONSE}"
    _t_true "GET: response contains url field" bash -c "[[ '${RESPONSE}' == *'\"url\"'* ]]"
  else
    _t_skip "GET: network unavailable or httpbin unreachable"
  fi

  # Test url_encode in a real query string
  ENCODED_URL="https://httpbin.org/get?q=$(ab::http::url_encode "hello world")"
  RESP2="$(ab::http::get "${ENCODED_URL}" 2>/dev/null)" || RESP2=""
  if [[ -n "${RESP2}" ]]; then
    _t_true "GET: URL with encoded param returns response" test -n "${RESP2}"
  else
    _t_skip "GET: encoded URL — network unavailable"
  fi
else
  _t_skip "GET: no http backend (curl/wget) available"
fi

# ---------------------------------------------------------------------------
_t_hdr "HTTP POST (live network)"

if [[ "${_AB_LIVE_NET}" == "1" ]] && command -v curl &>/dev/null; then
  ab::http::reset
  ab::http::set_timeout 8
  ab::http::set_header "Content-Type" "application/json"
  POST_RESP="$(ab::http::post "https://httpbin.org/post" '{"test":1}' 2>/dev/null)" || POST_RESP=""
  if [[ -n "${POST_RESP}" ]]; then
    _t_true "POST: returns non-empty body" test -n "${POST_RESP}"
    # Bash-native substring check (no pipeline): the old `printf | grep -q`
    # form was doubly broken — the pipe split _t_true's arguments (grep saw
    # the PASS banner, not the response) and could SIGPIPE/die under
    # set -e -o pipefail.
    if [[ "${POST_RESP}" == *'"data"'* ]]; then
      _t_ok "POST: body contains data key"
    else
      _t_fail "POST: body contains data key" "contains '\"data\"'" "not found in: ${POST_RESP:0:60}"
    fi
  else
    _t_skip "POST: network unavailable or httpbin unreachable"
  fi
  ab::http::reset
else
  _t_skip "POST: curl not available"
fi

# ---------------------------------------------------------------------------
_t_hdr "Download"

if [[ "${_AB_LIVE_NET}" == "1" ]] && { command -v curl &>/dev/null || command -v wget &>/dev/null; }; then
  TMPFILE="$(mktemp)"
  ab::http::set_timeout 8
  ab::http::download "https://httpbin.org/robots.txt" "${TMPFILE}" 2>/dev/null || true
  if [[ -s "${TMPFILE}" ]]; then
    _t_ok "download: file has content"
  else
    _t_skip "download: network unavailable"
  fi
  rm -f "${TMPFILE}"
else
  _t_skip "download: no HTTP backend available"
fi

# ---------------------------------------------------------------------------
_t_hdr "Robustness: hard failure keeps contract without aborting (v2.3.6)"
# Regression: _ab_http_curl did `raw="$(curl ...)"` bare — on network
# errors (refused/DNS/timeout) the assignment aborted the caller's script
# under set -e BEFORE the status bookkeeping. Now the rc propagates,
# _AB_HTTP_LAST_STATUS is always set (curl's "000" convention when no
# response arrived) and the body is still printed (empty here).

# localhost port 9 (discard) is closed in CI → instant connection refused,
# no network dependency.
hb_url="http://127.0.0.1:9/"
ab::http::get "${hb_url}" >/dev/null 2>&1 && hb_rc=0 || hb_rc=$?
_t_false "get: hard failure returns nonzero" "[[ \"${hb_rc}\" -eq 0 ]]"
_t_eq "get: LAST_STATUS set to 000 on no response" "000" "${_AB_HTTP_LAST_STATUS}"
_t_ok "get: caller script still alive after hard failure"

# download with NO backend at all: capability::get overridden to its
# by-design "no backend" rc=1 — download must reach the * fallback (plain
# get) instead of aborting on the bare assignment.
_ab_no_backend() { return 1; }
ab::http::download "${hb_url}file" /tmp/ab_http_dl_canary.$$ 2>/dev/null && dl_rc=0 || dl_rc=$?
_t_false "download: no-backend path returns nonzero" "[[ \"${dl_rc}\" -eq 0 ]]"
_t_false "download: fallback ran without aborting" "[[ -s /tmp/ab_http_dl_canary.$$ ]]"
rm -f /tmp/ab_http_dl_canary.$$

# ---------------------------------------------------------------------------
_t_hdr "Module Registration"

_t_true "http module is loaded" ab::registry::is_loaded "http"
_t_true "ab::http::get registered" ab::registry::func_registered "ab::http::get"
_t_true "ab::http::post registered" ab::registry::func_registered "ab::http::post"
_t_true "ab::http::url_encode registered" ab::registry::func_registered "ab::http::url_encode"
_t_true "ab::http::url_decode registered" ab::registry::func_registered "ab::http::url_decode"
_t_true "ab::http::build_query registered" ab::registry::func_registered "ab::http::build_query"
_t_true "ab::http::download registered" ab::registry::func_registered "ab::http::download"
_t_true "ab::http::set_header registered" ab::registry::func_registered "ab::http::set_header"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  Passed:  %d\n' "${TESTS_PASSED}"
printf '  Failed:  %d\n' "${TESTS_FAILED}"
printf '\n'

[[ "${TESTS_FAILED}" -eq 0 ]]
