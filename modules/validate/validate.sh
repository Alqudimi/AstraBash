#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: validate — Input Validation
# =============================================================================
# Provides composable, typed validators for user input, config values,
# and runtime assertions.
#
# All validators return 0 (pass) or 1 (fail) — they do NOT print error
# messages by default. Use ab::validate::assert to throw on failure.
#
# Design:
#   - Pure shell regex (=~) — zero external tools
#   - Fail-fast: cheap checks first
#   - Named errors with descriptive messages via ab::validate::assert
# =============================================================================

[[ -n "${_AB_MOD_VALIDATE_LOADED:-}" ]] && return 0
readonly _AB_MOD_VALIDATE_LOADED=1

# ---------------------------------------------------------------------------
# Format validators
# ---------------------------------------------------------------------------

# ab::validate::is_email STRING
ab::validate::is_email() {
  [[ "$1" =~ ^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$ ]]
}

# ab::validate::is_url STRING
# Matches http/https/ftp URLs.
ab::validate::is_url() {
  local url_re
  url_re='^(https?|ftp)://[A-Za-z0-9._~:/?#@!$&()*+,;=%[:space:]-]+'
  [[ "$1" =~ ${url_re} ]]
}

# ab::validate::is_ipv4 STRING
ab::validate::is_ipv4() {
  local ip="$1"
  [[ "${ip}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local o
  for o in "${BASH_REMATCH[@]:1}"; do
    ((o > 255)) && return 1
  done
  return 0
}

# ab::validate::is_ipv6 STRING
# Accepts full and compressed forms (does not validate all corner cases).
ab::validate::is_ipv6() {
  local ip="$1"
  # Compressed: must contain ::
  if [[ "${ip}" == *::* ]]; then
    [[ "${ip}" =~ ^[0-9A-Fa-f:]+$ ]] &&
      [[ "${ip}" =~ ^[0-9A-Fa-f]{0,4}(:[0-9A-Fa-f]{0,4})*::([0-9A-Fa-f]{0,4}(:[0-9A-Fa-f]{0,4})*)?$ ]]
    return $?
  fi
  # Full form: 8 groups of 4 hex digits
  [[ "${ip}" =~ ^[0-9A-Fa-f]{1,4}(:[0-9A-Fa-f]{1,4}){7}$ ]]
}

# ab::validate::is_cidr STRING (IPv4 CIDR notation)
ab::validate::is_cidr() {
  local cidr="$1"
  [[ "${cidr}" == */* ]] || return 1
  local ip="${cidr%/*}" prefix="${cidr#*/}"
  ab::validate::is_ipv4 "${ip}" || return 1
  [[ "${prefix}" =~ ^[0-9]+$ ]] && ((prefix >= 0 && prefix <= 32))
}

# ab::validate::is_port STRING
# Valid TCP/UDP port: 1-65535
ab::validate::is_port() {
  [[ "$1" =~ ^[0-9]+$ ]] && (($1 >= 1 && $1 <= 65535))
}

# ---------------------------------------------------------------------------
# Type validators
# ---------------------------------------------------------------------------

# ab::validate::is_integer STRING
# True if STRING is a decimal integer (optionally negative).
ab::validate::is_integer() {
  [[ "$1" =~ ^-?[0-9]+$ ]]
}

# ab::validate::is_positive_integer STRING
ab::validate::is_positive_integer() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# ab::validate::is_float STRING
ab::validate::is_float() {
  [[ "$1" =~ ^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$ ]]
}

# ab::validate::is_numeric STRING
# True for integers and floats.
ab::validate::is_numeric() {
  ab::validate::is_integer "$1" || ab::validate::is_float "$1"
}

# ab::validate::is_alpha STRING
# True if STRING contains only [A-Za-z].
ab::validate::is_alpha() {
  [[ "$1" =~ ^[A-Za-z]+$ ]]
}

# ab::validate::is_alphanumeric STRING
ab::validate::is_alphanumeric() {
  [[ "$1" =~ ^[A-Za-z0-9]+$ ]]
}

# ab::validate::is_hex STRING
# True if STRING is a valid hexadecimal number (with or without 0x prefix).
ab::validate::is_hex() {
  [[ "$1" =~ ^(0[xX])?[0-9A-Fa-f]+$ ]]
}

# ab::validate::is_base64 STRING
ab::validate::is_base64() {
  [[ "$1" =~ ^[A-Za-z0-9+/]*={0,2}$ ]] &&
    ((${#1} % 4 == 0))
}

# ab::validate::is_uuid STRING
# Matches UUID v1-v5 (case-insensitive).
ab::validate::is_uuid() {
  [[ "$1" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]
}

# ab::validate::is_semver STRING
ab::validate::is_semver() {
  local v="${1#v}"
  [[ "${v}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9._-]+)?(\+[a-zA-Z0-9._-]+)?$ ]]
}

# ab::validate::is_date STRING [FORMAT]
# FORMAT: iso (default) | us | eu
ab::validate::is_date() {
  local str="$1" fmt="${2:-iso}"
  case "${fmt}" in
    iso) [[ "${str}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] ;;
    us) [[ "${str}" =~ ^[0-9]{2}/[0-9]{2}/[0-9]{4}$ ]] ;;
    eu) [[ "${str}" =~ ^[0-9]{2}\.[0-9]{2}\.[0-9]{4}$ ]] ;;
    *) [[ "${str}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] ;;
  esac
}

# ab::validate::is_time STRING
# Matches HH:MM and HH:MM:SS (24h).
ab::validate::is_time() {
  [[ "$1" =~ ^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$ ]]
}

# ab::validate::is_slug STRING
# URL/filename-safe slug: lowercase alphanumeric and hyphens.
ab::validate::is_slug() {
  [[ "$1" =~ ^[a-z0-9][a-z0-9-]*[a-z0-9]$|^[a-z0-9]$ ]]
}

# ab::validate::is_hostname STRING
# Matches valid hostnames (RFC 1123).
ab::validate::is_hostname() {
  local h="$1"
  [[ "${#h}" -le 253 ]] || return 1
  [[ "${h}" =~ ^[A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?)*$ ]]
}

# ---------------------------------------------------------------------------
# Length and content guards
# ---------------------------------------------------------------------------

# ab::validate::not_empty STRING [FIELD_NAME]
ab::validate::not_empty() {
  [[ -n "$1" ]]
}

# ab::validate::min_len STRING MIN [FIELD_NAME]
ab::validate::min_len() {
  local str="$1" min="$2"
  ((${#str} >= min))
}

# ab::validate::max_len STRING MAX [FIELD_NAME]
ab::validate::max_len() {
  local str="$1" max="$2"
  ((${#str} <= max))
}

# ab::validate::exact_len STRING LEN
ab::validate::exact_len() {
  local str="$1" len="$2"
  ((${#str} == len))
}

# ab::validate::matches STRING REGEX [FLAGS]
# Test STRING against an ERE regex.
ab::validate::matches() {
  [[ "$1" =~ $2 ]]
}

# ab::validate::not_matches STRING REGEX
ab::validate::not_matches() {
  ! [[ "$1" =~ $2 ]]
}

# ab::validate::one_of STRING VALUE [VALUE...]
# True if STRING equals any of the given VALUES.
ab::validate::one_of() {
  local str="$1"
  shift
  local v
  for v in "$@"; do
    [[ "${str}" == "${v}" ]] && return 0
  done
  return 1
}

# ab::validate::not_one_of STRING VALUE [VALUE...]
ab::validate::not_one_of() {
  ! ab::validate::one_of "$@"
}

# ab::validate::in_range NUMBER MIN MAX
# True if NUMBER (integer or float, via awk) is between MIN and MAX inclusive.
ab::validate::in_range() {
  local n="$1" lo="$2" hi="$3"
  ab::validate::is_numeric "${n}" || return 1
  awk "BEGIN { exit (${n} >= ${lo} && ${n} <= ${hi}) ? 0 : 1 }" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Filesystem validators
# ---------------------------------------------------------------------------

ab::validate::is_file() {
  [[ -f "$1" ]]
}

ab::validate::is_dir() {
  [[ -d "$1" ]]
}

ab::validate::is_executable() {
  [[ -x "$1" ]]
}

# ---------------------------------------------------------------------------
# ab::validate::assert VALUE VALIDATOR [ARGS...] [--msg MESSAGE]
# Run a validator and throw a typed error on failure.
# ---------------------------------------------------------------------------
ab::validate::assert() {
  local value="$1" validator="$2"
  shift 2
  local custom_msg=""
  local validator_args=()

  # Parse --msg flag
  local arg
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--msg" && -n "${2:-}" ]]; then
      custom_msg="$2"
      shift 2
    elif [[ "$1" == --msg=* ]]; then
      custom_msg="${1#--msg=}"
      shift
    else
      validator_args+=("$1")
      shift
    fi
  done

  if ! "ab::validate::${validator}" "${value}" "${validator_args[@]:-}"; then
    local msg="${custom_msg:-Validation failed: '${value}' failed ab::validate::${validator}}"
    if ab::compat::function_exists "ab::error::throw"; then
      ab::error::throw "${AB_ERR_INVALID_ARGS:-ERR_INVALID_ARGS}" "${msg}"
    else
      printf '[validate] ERROR: %s\n' "${msg}" >&2
    fi
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::validate::all VALUE VALIDATOR1 VALIDATOR2 ...
# Returns 0 only if ALL validators pass.
# ---------------------------------------------------------------------------
ab::validate::all() {
  local value="$1"
  shift
  local v
  for v in "$@"; do
    "ab::validate::${v}" "${value}" || return 1
  done
  return 0
}

# ---------------------------------------------------------------------------
# ab::validate::any VALUE VALIDATOR1 VALIDATOR2 ...
# Returns 0 if ANY validator passes.
# ---------------------------------------------------------------------------
ab::validate::any() {
  local value="$1"
  shift
  local v
  for v in "$@"; do
    "ab::validate::${v}" "${value}" && return 0
  done
  return 1
}
