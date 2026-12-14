#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: http — HTTP Client
# =============================================================================
# Capability-aware HTTP client. Automatically selects curl or wget.
# Supports headers, auth, timeouts, retry, download, upload.
# =============================================================================

[[ -n "${_AB_MOD_HTTP_LOADED:-}" ]] && return 0
readonly _AB_MOD_HTTP_LOADED=1

# ---------------------------------------------------------------------------
# Per-session configuration (reset with ab::http::reset)
# ---------------------------------------------------------------------------
_AB_HTTP_HEADERS=()
_AB_HTTP_AUTH=""
_AB_HTTP_TIMEOUT=30
_AB_HTTP_RETRY=0
_AB_HTTP_RETRY_DELAY=1
_AB_HTTP_USER_AGENT="AstraBash/${AB_VERSION:-2.0.0}"
_AB_HTTP_FOLLOW_REDIRECTS=1
_AB_HTTP_VERBOSE=0
_AB_HTTP_LAST_STATUS=0
# v2.3.7: the status is ALSO mirrored to a per-script file keyed by $$ ($$ is
# invariant across subshells, so the file written inside a \$(...) capture is
# readable by the parent shell). Without it, body="\$(ab::http::get URL)"
# — the natural usage — loses the status entirely: the variable assignment
# happens in the substitution subshell and dies with it.
readonly _AB_HTTP_STATUS_DIR="${AB_CACHE_DIR:-/tmp/astrabash.cache}/http"
_ab_http_status_file() {
  printf '%s/.status.%s' "${_AB_HTTP_STATUS_DIR}" "${$}"
}
_ab_http_record_status() {
  _AB_HTTP_LAST_STATUS="${1}"
  mkdir -p "${_AB_HTTP_STATUS_DIR}" 2>/dev/null || true
  printf '%s' "${1}" > "$(_ab_http_status_file)" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

ab::http::set_header() { _AB_HTTP_HEADERS+=("$1: $2"); }
ab::http::set_auth() { _AB_HTTP_AUTH="$1"; }
ab::http::set_timeout() { _AB_HTTP_TIMEOUT="$1"; }
ab::http::set_retry() {
  _AB_HTTP_RETRY="$1"
  _AB_HTTP_RETRY_DELAY="${2:-1}"
}
ab::http::set_user_agent() { _AB_HTTP_USER_AGENT="$1"; }

ab::http::reset() {
  _AB_HTTP_HEADERS=()
  _AB_HTTP_AUTH=""
  _AB_HTTP_TIMEOUT=30
  _AB_HTTP_RETRY=0
  _AB_HTTP_RETRY_DELAY=1
  _AB_HTTP_USER_AGENT="AstraBash/${AB_VERSION:-2.0.0}"
  _AB_HTTP_FOLLOW_REDIRECTS=1
  _AB_HTTP_VERBOSE=0
}

ab::http::status_code() {
  # The live variable is authoritative for direct (non-\$()) calls. After a
  # body="\$(ab::http::get URL)" capture the caller's copy is still 0 — the
  # assignment died with the substitution subshell — so fall back to the
  # per-script status file.
  if [[ "${_AB_HTTP_LAST_STATUS:-0}" != "0" ]]; then
    printf '%d' "${_AB_HTTP_LAST_STATUS}"
    return
  fi
  local st_file st
  st_file="$(_ab_http_status_file)"
  if [[ -s "${st_file}" ]]; then
    st="$(cat "${st_file}" 2>/dev/null || printf '')"
    if [[ "${st}" =~ ^[0-9]+$ ]]; then
      printf '%d' "${st}"
      return
    fi
  fi
  printf '%d' "${_AB_HTTP_LAST_STATUS:-0}"
}
ab::http::response_headers() { printf '%s' "${_AB_HTTP_LAST_HEADERS:-}"; }

# ---------------------------------------------------------------------------
# Internal: build curl/wget command arrays
# ---------------------------------------------------------------------------

_ab_http_do() {
  local method="$1" url="$2" data="$3"
  local backend
  backend="$(ab::capability::get "http" 2>/dev/null)" || {
    ab::error::throw "${AB_ERR_UNSUPPORTED}" "No HTTP backend available"
    return 1
  }

  local attempt=0 max_attempts=$((_AB_HTTP_RETRY + 1)) rc=0

  while ((attempt < max_attempts)); do
    case "${backend}" in
      curl)
        _ab_http_curl "${method}" "${url}" "${data}"
        rc=$?
        ;;
      wget)
        _ab_http_wget "${method}" "${url}" "${data}"
        rc=$?
        ;;
      python3 | python)
        _ab_http_python "${method}" "${url}" "${data}" "${backend}"
        rc=$?
        if [[ "${rc}" == "0" ]]; then
          _ab_http_record_status "200"
        else
          _ab_http_record_status "000"
        fi
        ;;
      *)
        ab::error::throw "${AB_ERR_UNSUPPORTED}" "Unsupported HTTP backend: ${backend}"
        return 1
        ;;
    esac

    [[ "${rc}" == "0" ]] && return 0
    attempt=$((attempt + 1))
    if ((attempt < max_attempts)); then
      sleep "${_AB_HTTP_RETRY_DELAY}"
    fi
  done

  ab::error::throw "${AB_ERR_HTTP_ERROR}" "HTTP ${method} failed after ${max_attempts} attempt(s): ${url}"
  return "${rc}"
}

_ab_http_curl() {
  local method="$1" url="$2" data="$3"
  local args=()
  args+=(-s -o /dev/stdout -w "\n__STATUS__%{http_code}__")
  args+=(-X "${method}")
  args+=(-A "${_AB_HTTP_USER_AGENT}")
  args+=(--connect-timeout "${_AB_HTTP_TIMEOUT}")
  args+=(--max-time $((_AB_HTTP_TIMEOUT * 3)))
  [[ "${_AB_HTTP_FOLLOW_REDIRECTS}" == "1" ]] && args+=(-L)
  [[ "${_AB_HTTP_VERBOSE}" == "1" ]] && args+=(-v)
  [[ -n "${_AB_HTTP_AUTH}" ]] && args+=(-u "${_AB_HTTP_AUTH}")

  local hdr
  for hdr in "${_AB_HTTP_HEADERS[@]:-}"; do
    args+=(-H "${hdr}")
  done

  [[ -n "${data}" ]] && args+=(--data-raw "${data}")

  local raw
  # || _rc: curl fails on network/DNS/timeout errors — that rc MUST keep
  # propagating (callers retry and throw on it), but a bare assignment
  # aborts the user's whole script under set -e BEFORE the status
  # bookkeeping and body output happen. Same pattern as cache::memoize.
  local _rc=0
  raw="$(curl "${args[@]}" "${url}" 2>/dev/null)" || _rc=$?
  local status="${raw##*__STATUS__}"
  status="${status%%__}"
  # No marker at all means curl never got a response (000 is the curl
  # convention for "no HTTP code").
  [[ -z "${status}" ]] && status="000"
  _ab_http_record_status "${status}"
  printf '%s' "${raw%%$'\n'__STATUS__*}"
  return "${_rc}"
}

_ab_http_wget() {
  local method="$1" url="$2" data="$3"
  local args=()
  args+=(--quiet -O -)
  args+=(--method="${method}")
  args+=(--timeout="${_AB_HTTP_TIMEOUT}")
  args+=(--user-agent="${_AB_HTTP_USER_AGENT}")
  [[ -n "${_AB_HTTP_AUTH}" ]] && args+=(--user="${_AB_HTTP_AUTH%%:*}" --password="${_AB_HTTP_AUTH##*:}")
  [[ -n "${data}" ]] && args+=(--body-data="${data}")

  local hdr
  for hdr in "${_AB_HTTP_HEADERS[@]:-}"; do
    args+=(--header="${hdr}")
  done

  wget "${args[@]}" "${url}" 2>/dev/null
  _ab_http_record_status "$?"
}

_ab_http_python() {
  local method="$1" url="$2" data="$3" py="${4:-python3}"
  "${py}" - <<PYEOF 2>/dev/null
import urllib.request, urllib.error, json, sys
req = urllib.request.Request("${url}", method="${method}")
req.add_header("User-Agent", "${_AB_HTTP_USER_AGENT}")
try:
    with urllib.request.urlopen(req, timeout=${_AB_HTTP_TIMEOUT}) as resp:
        print(resp.read().decode('utf-8', errors='replace'))
except urllib.error.HTTPError as e:
    print(e.read().decode('utf-8', errors='replace'))
    sys.exit(1)
PYEOF
}

# ---------------------------------------------------------------------------
# Public HTTP methods
# ---------------------------------------------------------------------------

ab::http::get() { _ab_http_do "GET" "$1" ""; }
ab::http::delete() { _ab_http_do "DELETE" "$1" ""; }
ab::http::head() { _ab_http_do "HEAD" "$1" ""; }
ab::http::post() { _ab_http_do "POST" "$1" "${2:-}"; }
ab::http::put() { _ab_http_do "PUT" "$1" "${2:-}"; }
ab::http::patch() { _ab_http_do "PATCH" "$1" "${2:-}"; }

# Download file to path
ab::http::download() {
  local url="$1" dest="$2"
  local backend
  # || printf '': capability::get returns 1 BY DESIGN when no backend exists
  # — without the rescue the assignment aborts the user's script under
  # set -e; an empty backend falls through to the case's * fallback.
  backend="$(ab::capability::get "http" 2>/dev/null || printf '')"
  mkdir -p "$(dirname "${dest}")" 2>/dev/null
  case "${backend}" in
    curl) curl -fsSL --connect-timeout "${_AB_HTTP_TIMEOUT}" -o "${dest}" "${url}" ;;
    wget) wget -q -O "${dest}" "${url}" ;;
    *) ab::http::get "${url}" >"${dest}" ;;
  esac
}

# Upload file via POST multipart
ab::http::upload() {
  local url="$1" file="$2" field="${3:-file}"
  ab::error::require_cmd "curl"
  curl -fsSL -F "${field}=@${file}" "${url}"
}

# ---------------------------------------------------------------------------
# URL utilities (pure shell — zero subprocess)
# ---------------------------------------------------------------------------

ab::http::url_encode() {
  local str="$1" encoded="" i byte
  # Byte-wise iteration under LC_ALL=C so multi-byte UTF-8 characters encode
  # to their correct %XX byte sequence. The previous codepoint-wise loop fed
  # whole codepoints to printf %02X and emitted malformed %XXX tokens for any
  # non-ASCII character (confirmed: "ab-arabic" -> %623%628 instead of
  # %D8%A3%D8%A8) — fixed in 2.3.7.
  local LC_ALL=C
  for ((i = 0; i < ${#str}; i++)); do
    byte="${str:$i:1}"
    case "${byte}" in
      [a-zA-Z0-9._~-]) encoded+="${byte}" ;;
      # SC1102 (fixed 2.3.13): the previous token was `$((printf ...)` — an
      # ambiguous `$((` that only bash's fallback parse treats as a command
      # substitution of a subshell. Other shells (and future bash parsers)
      # may read it as arithmetic. Verified byte-identical on ASCII, Arabic,
      # control chars and emoji before switching to the explicit `$( )` form.
      *) encoded+="$(printf '%%%02X' "'${byte}" 2>/dev/null)"
    esac
  done
  printf '%s' "${encoded}"
}

ab::http::url_decode() {
  local str="${1//+/ }"
  printf '%b' "${str//%/\\x}"
}

ab::http::build_query() {
  local result="" kv
  for kv in "$@"; do
    local k="${kv%%=*}" v="${kv#*=}"
    local ev
    ev="$(ab::http::url_encode "${v}")"
    [[ -n "${result}" ]] && result+="&"
    result+="${k}=${ev}"
  done
  printf '%s' "${result}"
}
