#!/usr/bin/env bash
# =============================================================================
# Tests: url module
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_PASS=0
_FAIL=0
_ok() {
  printf "\033[0;32m  ✔ %s\033[0m\n" "$*"
  _PASS=$((_PASS + 1))
}
_fail() {
  printf "\033[0;31m  ✖ %s\033[0m\n" "$*"
  _FAIL=$((_FAIL + 1))
}
_sect() { printf "\n\033[1;36m── %s ──\033[0m\n" "$*"; }

AB_BOOT_MODE=minimal source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/modules/url/url.sh"

_sect "URL: encode"
result="$(ab::url::encode "hello world")"
[[ "${result}" == "hello%20world" ]] && _ok "encode space → %20" || _fail "encode failed: ${result}"

result="$(ab::url::encode "hello&world=test")"
[[ "${result}" == "hello%26world%3Dtest" ]] && _ok "encode & and = correctly" || _fail "encode special chars failed: ${result}"

result="$(ab::url::encode "unreserved-._~")"
[[ "${result}" == "unreserved-._~" ]] && _ok "unreserved chars pass through unchanged" || _fail "unreserved encode wrong: ${result}"

_sect "URL: decode"
result="$(ab::url::decode "hello%20world")"
[[ "${result}" == "hello world" ]] && _ok "decode %20 → space" || _fail "decode failed: ${result}"

result="$(ab::url::decode "hello%26world%3Dtest")"
[[ "${result}" == "hello&world=test" ]] && _ok "decode & and = correctly" || _fail "decode failed: ${result}"

_sect "URL: get_scheme"
scheme="$(ab::url::get_scheme "https://example.com/path")"
[[ "${scheme}" == "https" ]] && _ok "get_scheme = https" || _fail "scheme wrong: ${scheme}"

scheme="$(ab::url::get_scheme "ftp://files.example.com")"
[[ "${scheme}" == "ftp" ]] && _ok "get_scheme = ftp" || _fail "ftp scheme wrong: ${scheme}"

_sect "URL: get_host"
host="$(ab::url::get_host "https://example.com/path?q=1")"
[[ "${host}" == "example.com" ]] && _ok "get_host = example.com" || _fail "host wrong: ${host}"

host="$(ab::url::get_host "https://user:pass@api.example.com:8080/v1")"
[[ "${host}" == "api.example.com" ]] && _ok "get_host strips userinfo and port" || _fail "host with user wrong: ${host}"

_sect "URL: get_port"
port="$(ab::url::get_port "https://example.com:8443/path")"
[[ "${port}" == "8443" ]] && _ok "get_port = 8443" || _fail "port wrong: ${port}"

port="$(ab::url::get_port "http://example.com/path")"
[[ "${port}" == "80" ]] && _ok "get_port default http = 80" || _fail "default http port wrong: ${port}"

port="$(ab::url::get_port "https://example.com/")"
[[ "${port}" == "443" ]] && _ok "get_port default https = 443" || _fail "default https port wrong: ${port}"

_sect "URL: get_path"
path="$(ab::url::get_path "https://example.com/api/v1/users?id=5")"
[[ "${path}" == "/api/v1/users" ]] && _ok "get_path strips query" || _fail "path wrong: ${path}"

_sect "URL: get_query"
q="$(ab::url::get_query "https://example.com/path?foo=bar&baz=qux")"
[[ "${q}" == "foo=bar&baz=qux" ]] && _ok "get_query returns raw query string" || _fail "query wrong: ${q}"

_sect "URL: get_fragment"
frag="$(ab::url::get_fragment "https://example.com/page#section-2")"
[[ "${frag}" == "section-2" ]] && _ok "get_fragment = section-2" || _fail "fragment wrong: ${frag}"

_sect "URL: query_get"
val="$(ab::url::query_get "foo=bar&baz=hello%20world&n=42" "baz")"
[[ "${val}" == "hello world" ]] && _ok "query_get decodes %20 in value" || _fail "query_get failed: ${val}"

val="$(ab::url::query_get "a=1&b=2&c=3" "b")"
[[ "${val}" == "2" ]] && _ok "query_get b = 2" || _fail "query_get failed: ${val}"

_sect "URL: query_set"
new_q="$(ab::url::query_set "a=1&b=2" "c" "hello world")"
[[ "${new_q}" == *"c=hello%20world"* ]] && _ok "query_set encodes new param" || _fail "query_set failed: ${new_q}"

new_q="$(ab::url::query_set "a=1&b=2&c=old" "c" "new")"
[[ "${new_q}" == *"c=new"* && "${new_q}" != *"c=old"* ]] && _ok "query_set updates existing param" || _fail "query_set update failed: ${new_q}"

_sect "URL: query_encode"
qs="$(ab::url::query_encode "name=John Doe" "city=New York" "code=A&B")"
[[ "${qs}" == *"name=John%20Doe"* ]] && _ok "query_encode encodes space in key=value" || _fail "query_encode failed: ${qs}"

_sect "URL: build"
built="$(ab::url::build "https" "example.com" "/api/v1" "q=test" "" "8443")"
[[ "${built}" == "https://example.com:8443/api/v1?q=test" ]] && _ok "build constructs correct URL" || _fail "build failed: ${built}"

built="$(ab::url::build "http" "localhost" "/path")"
[[ "${built}" == "http://localhost/path" ]] && _ok "build minimal URL" || _fail "build minimal failed: ${built}"

_sect "URL: validate"
ab::url::validate "https://example.com/path" && _ok "validate: valid https URL" || _fail "validate rejected valid URL"
ab::url::validate "http://localhost:3000" && _ok "validate: localhost URL valid" || _fail "validate rejected localhost"
ab::url::validate "not-a-url" && _fail "validate: should reject non-URL" || _ok "validate: correctly rejects non-URL"
ab::url::validate "ftp://" && _fail "validate: should reject empty host" || _ok "validate: rejects empty host"

_sect "URL: parse"
parsed="$(ab::url::parse "https://user:pass@api.example.com:8080/v1/items?q=test#anchor")"
[[ "${parsed}" == *"scheme=https"* ]] && _ok "parse extracts scheme" || _fail "parse scheme failed"
[[ "${parsed}" == *"host=api.example.com"* ]] && _ok "parse extracts host" || _fail "parse host failed: ${parsed}"
[[ "${parsed}" == *"port=8080"* ]] && _ok "parse extracts port" || _fail "parse port failed"
[[ "${parsed}" == *"path=/v1/items"* ]] && _ok "parse extracts path" || _fail "parse path failed"
[[ "${parsed}" == *"query=q=test"* ]] && _ok "parse extracts query" || _fail "parse query failed"
[[ "${parsed}" == *"fragment=anchor"* ]] && _ok "parse extracts fragment" || _fail "parse fragment failed"
[[ "${parsed}" == *"user=user"* ]] && _ok "parse extracts user" || _fail "parse user failed"

printf "\n  Tests: %d passed, %d failed\n\n" "${_PASS}" "${_FAIL}"
exit $((_FAIL > 0 ? 1 : 0))
