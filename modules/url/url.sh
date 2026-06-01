#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: url — URL Utilities
# =============================================================================
# Pure-shell URL parsing, encoding, decoding, and building.
# Handles RFC 3986 URLs: scheme://[user:pass@]host[:port]/path[?query][#frag]
#
# Quick start:
#   ab::import url
#   encoded="$(ab::url::encode "hello world & more")"
#   host="$(ab::url::get_host "https://example.com:8080/path?q=1")"
#   ab::url::parse "https://user:pass@host:8080/path?q=1#frag"
# =============================================================================

[[ -n "${_AB_MOD_URL_LOADED:-}" ]] && return 0
readonly _AB_MOD_URL_LOADED=1

# ---------------------------------------------------------------------------
# ab::url::encode STRING
# Percent-encode all non-unreserved characters (RFC 3986 §2.3).
# Unreserved: A-Z a-z 0-9 - _ . ~
# ---------------------------------------------------------------------------
ab::url::encode() {
  local string="$1"
  local encoded=""
  local i c hex

  for ((i = 0; i < ${#string}; i++)); do
    c="${string:$i:1}"
    case "${c}" in
      [A-Za-z0-9\-_.~])
        encoded+="${c}"
        ;;
      *)
        # Use printf to get hex code
        hex="$(printf '%%%02X' "'${c}")"
        encoded+="${hex}"
        ;;
    esac
  done

  printf '%s' "${encoded}"
}

# ---------------------------------------------------------------------------
# ab::url::decode STRING
# Percent-decode a URL-encoded string.
# ---------------------------------------------------------------------------
ab::url::decode() {
  local string="$1"

  # Replace + with space first (application/x-www-form-urlencoded)
  string="${string//+/ }"

  # Use printf to interpret %XX sequences
  printf '%b' "${string//%/\\x}"
}

# ---------------------------------------------------------------------------
# ab::url::parse URL
# Parse a URL and print its components (one KEY=VALUE per line).
# Components: scheme, user, password, host, port, path, query, fragment
# ---------------------------------------------------------------------------
ab::url::parse() {
  local url="$1"
  local scheme="" userinfo="" user="" password="" host="" port="" path="" query="" fragment=""

  local rest="${url}"

  # Fragment
  if [[ "${rest}" == *#* ]]; then
    fragment="${rest##*#}"
    rest="${rest%%#*}"
  fi

  # Query
  if [[ "${rest}" == *\?* ]]; then
    query="${rest##*\?}"
    rest="${rest%%\?*}"
  fi

  # Scheme
  if [[ "${rest}" =~ ^([a-zA-Z][a-zA-Z0-9+\-.]*)://(.*)$ ]]; then
    scheme="${BASH_REMATCH[1]}"
    rest="${BASH_REMATCH[2]}"
  fi

  # Authority (user@host:port)
  if [[ "${rest}" =~ ^([^/]*)(/.*)?$ ]]; then
    local authority="${BASH_REMATCH[1]}"
    path="${BASH_REMATCH[2]:-}"

    # Userinfo
    if [[ "${authority}" == *@* ]]; then
      userinfo="${authority%%@*}"
      authority="${authority#*@}"
      if [[ "${userinfo}" == *:* ]]; then
        user="${userinfo%%:*}"
        password="${userinfo#*:}"
      else
        user="${userinfo}"
      fi
    fi

    # Host and port
    if [[ "${authority}" =~ ^\[([^\]]+)\](:([0-9]+))?$ ]]; then
      # IPv6
      host="[${BASH_REMATCH[1]}]"
      port="${BASH_REMATCH[3]:-}"
    elif [[ "${authority}" =~ ^([^:]+)(:([0-9]+))?$ ]]; then
      host="${BASH_REMATCH[1]}"
      port="${BASH_REMATCH[3]:-}"
    fi
  fi

  printf 'scheme=%s\n' "${scheme}"
  printf 'user=%s\n' "${user}"
  printf 'password=%s\n' "${password}"
  printf 'host=%s\n' "${host}"
  printf 'port=%s\n' "${port}"
  printf 'path=%s\n' "${path}"
  printf 'query=%s\n' "${query}"
  printf 'fragment=%s\n' "${fragment}"
}

# ---------------------------------------------------------------------------
# ab::url::get_scheme URL
# ---------------------------------------------------------------------------
ab::url::get_scheme() {
  local url="$1"
  if [[ "${url}" =~ ^([a-zA-Z][a-zA-Z0-9+\-.]*):// ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

# ---------------------------------------------------------------------------
# ab::url::get_host URL
# ---------------------------------------------------------------------------
ab::url::get_host() {
  local url="$1"
  # Strip scheme
  local rest="${url#*://}"
  # Strip userinfo
  [[ "${rest}" == *@* ]] && rest="${rest#*@}"
  # Strip path/query/fragment
  rest="${rest%%/*}"
  rest="${rest%%\?*}"
  rest="${rest%%#*}"
  # Strip port
  if [[ "${rest}" =~ ^\[([^\]]+)\] ]]; then
    printf '[%s]' "${BASH_REMATCH[1]}"
  else
    printf '%s' "${rest%%:*}"
  fi
}

# ---------------------------------------------------------------------------
# ab::url::get_port URL
# Returns the explicit port, or default port for scheme if not specified.
# ---------------------------------------------------------------------------
ab::url::get_port() {
  local url="$1"
  local rest="${url#*://}"
  [[ "${rest}" == *@* ]] && rest="${rest#*@}"
  rest="${rest%%/*}"
  rest="${rest%%\?*}"
  rest="${rest%%#*}"

  if [[ "${rest}" =~ :([0-9]+)$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return
  fi

  # Return default port
  local scheme
  scheme="$(ab::url::get_scheme "${url}")"
  case "${scheme,,}" in
    http) printf '80' ;;
    https) printf '443' ;;
    ftp) printf '21' ;;
    ssh) printf '22' ;;
    smtp) printf '25' ;;
    *) printf '' ;;
  esac
}

# ---------------------------------------------------------------------------
# ab::url::get_path URL
# ---------------------------------------------------------------------------
ab::url::get_path() {
  local url="$1"
  local rest="${url#*://}"
  rest="${rest#*/}"
  rest="/${rest}"
  rest="${rest%%\?*}"
  rest="${rest%%#*}"
  printf '%s' "${rest}"
}

# ---------------------------------------------------------------------------
# ab::url::get_query URL
# Returns the raw query string (without leading ?).
# ---------------------------------------------------------------------------
ab::url::get_query() {
  local url="${1%%#*}"
  if [[ "${url}" == *\?* ]]; then
    printf '%s' "${url##*\?}"
  fi
}

# ---------------------------------------------------------------------------
# ab::url::get_fragment URL
# ---------------------------------------------------------------------------
ab::url::get_fragment() {
  local url="$1"
  if [[ "${url}" == *#* ]]; then
    printf '%s' "${url##*#}"
  fi
}

# ---------------------------------------------------------------------------
# ab::url::query_get QUERY_STRING KEY
# Extract a specific parameter from a query string.
# ---------------------------------------------------------------------------
ab::url::query_get() {
  local query="$1" key="$2"
  local IFS_BAK="${IFS}"
  IFS='&'
  local pair
  for pair in ${query}; do
    local k="${pair%%=*}" v="${pair#*=}"
    if [[ "${k}" == "${key}" ]]; then
      ab::url::decode "${v}"
      return 0
    fi
  done
  IFS="${IFS_BAK}"
  return 1
}

# ---------------------------------------------------------------------------
# ab::url::query_set QUERY_STRING KEY VALUE
# Add or update a query parameter. Prints new query string.
# ---------------------------------------------------------------------------
ab::url::query_set() {
  local query="$1" key="$2" value="$3"
  local encoded_val
  encoded_val="$(ab::url::encode "${value}")"

  local found=0 result="" pair
  local IFS_BAK="${IFS}"
  IFS='&'
  local pairs=""
  for pair in ${query}; do
    local k="${pair%%=*}"
    if [[ "${k}" == "${key}" ]]; then
      pairs+="${key}=${encoded_val}&"
      found=1
    else
      pairs+="${pair}&"
    fi
  done
  IFS="${IFS_BAK}"

  if [[ "${found}" -eq 0 ]]; then
    pairs+="${key}=${encoded_val}&"
  fi

  # Strip trailing &
  printf '%s' "${pairs%&}"
}

# ---------------------------------------------------------------------------
# ab::url::query_encode KEY=VALUE [KEY=VALUE ...]
# Encode a set of key=value pairs as a URL query string.
# ---------------------------------------------------------------------------
ab::url::query_encode() {
  local result="" pair key value
  for pair in "$@"; do
    key="${pair%%=*}"
    value="${pair#*=}"
    local ek ev
    ek="$(ab::url::encode "${key}")"
    ev="$(ab::url::encode "${value}")"
    [[ -n "${result}" ]] && result+="&"
    result+="${ek}=${ev}"
  done
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::url::build SCHEME HOST [PATH] [QUERY_STRING] [FRAGMENT] [PORT]
# Construct a URL from components.
# ---------------------------------------------------------------------------
ab::url::build() {
  local scheme="$1" host="$2" path="${3:-/}" query="${4:-}" fragment="${5:-}" port="${6:-}"

  local result="${scheme}://${host}"
  [[ -n "${port}" ]] && result+=":${port}"
  [[ "${path}" != /* ]] && path="/${path}"
  result+="${path}"
  [[ -n "${query}" ]] && result+="?${query}"
  [[ -n "${fragment}" ]] && result+="#${fragment}"

  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::url::join BASE_URL RELATIVE_URL
# Join a base URL with a relative path.
# ---------------------------------------------------------------------------
ab::url::join() {
  local base="$1" rel="$2"

  # If rel is absolute, return as-is
  if [[ "${rel}" =~ ^[a-zA-Z][a-zA-Z0-9+\-.]*:// ]]; then
    printf '%s' "${rel}"
    return
  fi

  # If rel starts with /, attach to base authority
  if [[ "${rel}" == /* ]]; then
    local scheme host port
    scheme="$(ab::url::get_scheme "${base}")"
    host="$(ab::url::get_host "${base}")"
    port="$(ab::url::get_port "${base}" 2>/dev/null)"
    local authority="${host}"
    case "${scheme}" in
      http) [[ "${port}" != "80" && -n "${port}" ]] && authority+=":${port}" ;;
      https) [[ "${port}" != "443" && -n "${port}" ]] && authority+=":${port}" ;;
      *) [[ -n "${port}" ]] && authority+=":${port}" ;;
    esac
    printf '%s://%s%s' "${scheme}" "${authority}" "${rel}"
    return
  fi

  # Relative path — append to base path directory
  local base_path
  base_path="$(ab::url::get_path "${base}")"
  local base_dir="${base_path%/*}"
  local scheme host
  scheme="$(ab::url::get_scheme "${base}")"
  host="$(ab::url::get_host "${base}")"
  printf '%s://%s%s/%s' "${scheme}" "${host}" "${base_dir}" "${rel}"
}

# ---------------------------------------------------------------------------
# ab::url::validate URL
# Returns 0 if the URL looks valid, 1 otherwise.
# ---------------------------------------------------------------------------
ab::url::validate() {
  local url="$1"
  # Must have scheme://host
  if [[ "${url}" =~ ^[a-zA-Z][a-zA-Z0-9+\-.]*://[^/\?#]+ ]]; then
    return 0
  fi
  return 1
}
