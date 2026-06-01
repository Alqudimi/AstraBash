#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/integration/test_integration.sh
# =============================================================================
# Cross-module integration tests — verifies that modules work correctly
# together: logging to files, config + export, http + json, str + file, etc.
# =============================================================================
set -euo pipefail
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT_DIR}/astrabash.sh"

_t_pass=0
_t_fail=0
_t_ok() {
  _t_pass=$((_t_pass + 1))
  printf "  ✔ %s\n" "$*"
}
_t_fail() {
  _t_fail=$((_t_fail + 1))
  printf "  ✖ %s\n" "$*"
}
_t_eq() { if [[ "${1}" == "${2}" ]]; then _t_ok "${3:-eq}"; else _t_fail "${3:-eq}: expected='${2}' got='${1}'"; fi; }
_t_contains() { if [[ "${1}" == *"${2}"* ]]; then _t_ok "${3:-contains}"; else _t_fail "${3:-contains}: '${2}' not in '${1}'"; fi; }
_t_true() { if "$@" &>/dev/null; then _t_ok "$1"; else _t_fail "$1 returned non-zero"; fi; }
_t_section() { printf "\n── %s ──\n" "$*"; }

_INT_TMP="$(mktemp -d)"
trap 'rm -rf "${_INT_TMP}"' EXIT

# ────────────────────────────────────────────────────────────────────────────
_t_section "log + file — write log then read it back"
ab::import log
ab::import file

ab::log::set_file "${_INT_TMP}/app.log"
ab::log::info "integration test started"
ab::log::warn "this is a warning"
ab::log::error "this is an error"
ab::log::set_file ""

[[ -f "${_INT_TMP}/app.log" ]] &&
  _t_ok "log file created" ||
  _t_fail "log file not found"

log_content="$(cat "${_INT_TMP}/app.log")"
_t_contains "${log_content}" "integration test started" "log: info line"
_t_contains "${log_content}" "this is a warning" "log: warn line"
_t_contains "${log_content}" "this is an error" "log: error line"

line_count="$(ab::file::lines "${_INT_TMP}/app.log")"
_t_eq "${line_count}" "3" "log: 3 lines written"

# ────────────────────────────────────────────────────────────────────────────
_t_section "str + file — template rendering to disk"
ab::import str

template='Hello, {{NAME}}! You are running {{SHELL}}.'
rendered="$(NAME="AstraBash" SHELL="bash" ab::str::template "${template}")"
ab::file::write "${_INT_TMP}/rendered.txt" "${rendered}"

file_content="$(ab::file::read "${_INT_TMP}/rendered.txt")"
_t_contains "${file_content}" "Hello, AstraBash!" "template + file: name"
_t_contains "${file_content}" "running bash" "template + file: shell"

slug="$(ab::str::slug "Hello World from AstraBash")"
_t_eq "${slug}" "hello-world-from-astrabash" "str::slug"

upper="$(ab::str::upper "hello")"
fname="${_INT_TMP}/${upper}.txt"
ab::file::write "${fname}" "${upper}"
_t_true ab::file::exists "${fname}"
_t_eq "$(ab::file::read "${fname}")" "HELLO" "str::upper → file"

# ────────────────────────────────────────────────────────────────────────────
_t_section "config + str — load .env then use values in string ops"
ab::import config

cat >"${_INT_TMP}/app.env" <<'EOF'
APP_NAME=my application
APP_VERSION=2.0.0
APP_ENV=production
EOF

ab::config::clear
ab::config::load_env "${_INT_TMP}/app.env"

app_name="$(ab::config::get APP_NAME)"
app_slug="$(ab::str::slug "${app_name}")"
_t_eq "${app_slug}" "my-application" "config→str::slug"

app_upper="$(ab::str::upper "$(ab::config::get APP_ENV)")"
_t_eq "${app_upper}" "PRODUCTION" "config→str::upper"

ver="$(ab::config::get APP_VERSION)"
major="${ver%%.*}"
_t_eq "${major}" "2" "config version major"

# ────────────────────────────────────────────────────────────────────────────
_t_section "config + file — write config then reload"
ab::config::clear
ab::config::set DB_HOST "localhost"
ab::config::set DB_PORT "5432"
ab::config::set APP_KEY "abc123"
ab::config::write_env "${_INT_TMP}/written.env"

ab::config::clear
ab::config::load_env "${_INT_TMP}/written.env"
_t_eq "$(ab::config::get DB_HOST)" "localhost" "reload: DB_HOST"
_t_eq "$(ab::config::get DB_PORT)" "5432" "reload: DB_PORT"
_t_eq "$(ab::config::get APP_KEY)" "abc123" "reload: APP_KEY"

# ────────────────────────────────────────────────────────────────────────────
_t_section "math + arr — compute stats on array"
ab::import math
ab::import arr

declare -a _int_numbers=(3 1 4 1 5 9 2 6 5 3)
joined="$(ab::arr::join "_int_numbers" ",")"
_t_contains "${joined}" "3,1,4" "arr::join numbers"

declare -a _int_sorted=("${_int_numbers[@]}")
ab::arr::sort "_int_sorted"
sorted_first="${_int_sorted[0]}"
_t_eq "${sorted_first}" "1" "arr::sort first=1"

sum=0
for n in "${_int_numbers[@]}"; do sum=$(ab::math::add "${sum}" "${n}"); done
_t_eq "${sum}" "39" "math::add cumulative sum"

_t_eq "$(ab::math::max 9 7)" "9" "math::max"
_t_eq "$(ab::math::min 1 3)" "1" "math::min"
_t_eq "$(ab::math::abs -42)" "42" "math::abs"

# ────────────────────────────────────────────────────────────────────────────
_t_section "crypto + str — hash computed value"
ab::import crypto

input="$(ab::str::slug "Hello AstraBash World")"
_t_eq "${input}" "hello-astrabash-world" "str::slug before hash"

hash="$(ab::crypto::sha256 "${input}")"
_t_eq "${#hash}" "64" "sha256 of slug: 64 chars"

b64="$(ab::crypto::base64_encode "${input}")"
decoded="$(ab::crypto::base64_decode "${b64}")"
_t_eq "${decoded}" "${input}" "crypto: base64 roundtrip of slug"

# ────────────────────────────────────────────────────────────────────────────
_t_section "time + log — structured timestamp logging"
ab::import time

ts="$(ab::time::iso8601)"
_t_contains "${ts}" "T" "time::iso8601 has T separator"
[[ "${ts}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T ]] &&
  _t_ok "time::iso8601 format valid" ||
  _t_fail "time::iso8601 format invalid: ${ts}"

t0="$(ab::time::now_ms)"
sleep 0.05
t1="$(ab::time::now_ms)"
elapsed=$((t1 - t0))
[[ "${elapsed}" -ge 0 ]] &&
  _t_ok "time::now_ms elapsed >= 0" ||
  _t_fail "time::now_ms elapsed: ${elapsed}"

# ────────────────────────────────────────────────────────────────────────────
_t_section "json + str — parse and transform"
ab::import json

json_str='{"name":"AstraBash","version":"2.0","tags":["bash","shell","lib"]}'
name="$(ab::json::get "${json_str}" "name")"
_t_eq "${name}" "AstraBash" "json::get name"

ver="$(ab::json::get "${json_str}" "version")"
upper_ver="$(ab::str::upper "${ver/./}")"
_t_eq "${upper_ver}" "20" "json→str: version number upper"

is_valid="$(ab::json::validate "${json_str}" && echo yes || echo no)"
_t_eq "${is_valid}" "yes" "json::validate"

# ────────────────────────────────────────────────────────────────────────────
_t_section "sys + log — log system info"
ab::import sys

os="$(ab::sys::os)"
[[ -n "${os}" ]] && _t_ok "sys::os non-empty" || _t_fail "sys::os empty"

cpu_count="$(ab::sys::cpu_count)"
[[ "${cpu_count}" =~ ^[0-9]+$ ]] &&
  _t_ok "sys::cpu_count is integer" ||
  _t_fail "sys::cpu_count: ${cpu_count}"

uptime_str="$(ab::sys::uptime)"
[[ -n "${uptime_str}" ]] &&
  _t_ok "sys::uptime non-empty" ||
  _t_fail "sys::uptime empty"

# ────────────────────────────────────────────────────────────────────────────
_t_section "proc + file — run job and capture output"
ab::import proc

result_file="${_INT_TMP}/proc_result.txt"
ab::proc::run_with_timeout 5 bash -c 'echo "proc ok"' >"${result_file}"
content="$(ab::file::read "${result_file}")"
_t_eq "${content}" "proc ok" "proc::run_with_timeout + file"

exit_code=0
ab::proc::run_with_timeout 2 bash -c 'exit 0' || exit_code=$?
_t_eq "${exit_code}" "0" "proc::run_with_timeout exit 0"

# ────────────────────────────────────────────────────────────────────────────
printf "\n── Results ──\n"
printf "  Passed:  %d\n" "${_t_pass}"
printf "  Failed:  %d\n" "${_t_fail}"
[[ "${_t_fail}" -eq 0 ]]
