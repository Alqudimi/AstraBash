#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Capability Detection & Backend Abstraction Layer
# =============================================================================
# Abstracts over system tool availability so modules never hardcode a
# specific binary. Each capability has an ordered preference list of backends;
# the first available binary is selected and stored in the registry.
#
# Example capabilities:
#   json      — jq, python3, node, python, shell_fallback
#   http      — curl, wget, python3, nc
#   hash_sha  — sha256sum, shasum, openssl
#   compress  — gzip, pigz, python3
#   regex     — grep, awk, sed, shell_builtin
#   b64       — base64, python3, openssl
#   yaml      — python3(pyyaml), ruby, perl
# =============================================================================

[[ -n "${_AB_CAPABILITY_LOADED:-}" ]] && return 0
readonly _AB_CAPABILITY_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"

# ---------------------------------------------------------------------------
# Capability definitions
# Each entry: "cap_name:backend1,backend2,..."
# Backends prefixed with "fn:" are functions, not binaries.
# ---------------------------------------------------------------------------
_AB_CAP_DEFS=(
  "json:jq,python3,node,python,fn:_ab_cap_json_shell"
  "http:curl,wget,python3,nc"
  "hash_sha256:sha256sum,fn:_ab_cap_sha256_shasum,openssl,python3"
  "hash_sha1:sha1sum,fn:_ab_cap_sha1_shasum,openssl,python3"
  "hash_md5:md5sum,fn:_ab_cap_md5_shasum,openssl,md5,python3"
  "compress_gzip:pigz,gzip,python3"
  "compress_zip:zip,python3"
  "compress_tar:gtar,tar"
  "base64:base64,openssl,python3"
  "ssl:openssl,libressl"
  "regex_engine:grep,ggrep"
  "yaml_parser:python3,ruby,perl"
  "csv_parser:python3,awk,gawk"
  "ssh:ssh"
  "git:git"
  "docker:docker,podman"
  "editor:vim,nvim,nano,vi"
  "pager:less,more,cat"
  "notify:notify-send,osascript,terminal-notifier"
  "clipboard:xclip,xsel,pbcopy,wl-copy"
  "process_list:ps"
  "port_check:nc,ncat,nmap,python3"
)

# ---------------------------------------------------------------------------
# Shell fallback backends (pure shell implementations)
# ---------------------------------------------------------------------------

_ab_cap_json_shell() {
  # Minimal JSON value extractor using parameter expansion (key only, no nesting)
  echo "shell_json_fallback"
}

_ab_cap_sha256_shasum() {
  command -v shasum &>/dev/null && shasum -a 256 "$@"
}

_ab_cap_sha1_shasum() {
  command -v shasum &>/dev/null && shasum -a 1 "$@"
}

_ab_cap_md5_shasum() {
  command -v shasum &>/dev/null && shasum -a 0 "$@"
}

# ---------------------------------------------------------------------------
# Detection engine
# ---------------------------------------------------------------------------

# Detect and register a single capability
# Usage: ab::capability::detect CAP_NAME "backend1,backend2,..."
ab::capability::detect() {
  local cap="$1" backends_str="$2"
  IFS=',' read -ra backends <<<"${backends_str}"

  local b
  for b in "${backends[@]}"; do
    if [[ "${b}" == fn:* ]]; then
      local fn_name="${b#fn:}"
      if ab::compat::function_exists "${fn_name}"; then
        ab::registry::set_capability "${cap}" "${fn_name}"
        ab::events::emit "CAPABILITY_SET" "${cap}" "${fn_name}" 2>/dev/null || true
        return 0
      fi
    else
      if command -v "${b}" &>/dev/null; then
        ab::registry::set_capability "${cap}" "${b}"
        ab::events::emit "CAPABILITY_SET" "${cap}" "${b}" 2>/dev/null || true
        return 0
      fi
    fi
  done

  # No backend found — register as "none"
  ab::registry::set_capability "${cap}" "none"
  return 1
}

# Detect all built-in capabilities
ab::capability::detect_all() {
  local def
  for def in "${_AB_CAP_DEFS[@]}"; do
    local cap="${def%%:*}"
    # shellcheck disable=SC2178,SC2128
    local backends="${def#*:}"
    # shellcheck disable=SC2128
    ab::capability::detect "${cap}" "${backends}" || true
  done
}

# ---------------------------------------------------------------------------
# Query API
# ---------------------------------------------------------------------------

# Get the selected backend for a capability
ab::capability::get() {
  local cap="$1"
  if ! ab::registry::has_capability "${cap}"; then
    ab::capability::detect "${cap}" "$(ab::capability::_get_def "${cap}")" || true
  fi
  local backend
  backend="$(ab::registry::get_capability "${cap}")"
  if [[ "${backend}" == "none" || -z "${backend}" ]]; then
    return 1
  fi
  printf '%s' "${backend}"
}

# Check if a capability is available
ab::capability::available() {
  local backend
  backend="$(ab::capability::get "$1" 2>/dev/null)" && [[ "${backend}" != "none" ]]
}

# Require a capability or throw
ab::capability::require() {
  local cap="$1"
  if ! ab::capability::available "${cap}"; then
    if ab::compat::function_exists "ab::error::throw"; then
      ab::error::throw "${AB_ERR_UNSUPPORTED:-ERR_UNSUPPORTED}" \
        "Capability '${cap}' is not available on this system"
    else
      printf '[capability] ERROR: capability "%s" is not available\n' "${cap}" >&2
      return 1
    fi
  fi
}

# Run a command through a capability backend
# Usage: ab::capability::run CAP_NAME [ARGS...]
ab::capability::run() {
  local cap="$1"
  shift
  local backend
  backend="$(ab::capability::get "${cap}")" || {
    printf '[capability] ERROR: no backend for capability: %s\n' "${cap}" >&2
    return 1
  }
  if [[ "${backend}" == fn:* ]]; then
    "${backend#fn:}" "$@"
  else
    "${backend}" "$@"
  fi
}

# Internal: look up def string for a capability name
ab::capability::_get_def() {
  local cap="$1"
  local def
  for def in "${_AB_CAP_DEFS[@]}"; do
    if [[ "${def%%:*}" == "${cap}" ]]; then
      printf '%s' "${def#*:}"
      return 0
    fi
  done
  printf ''
}

# ---------------------------------------------------------------------------
# High-level backend dispatch helpers (used by modules)
# ---------------------------------------------------------------------------

# JSON: parse a key from a JSON string
# Usage: ab::cap::json_get JSON_STRING KEY
ab::cap::json_get() {
  local json="$1" key="$2"
  local backend
  # || printf '': capability::get returns 1 when no backend exists — without
  # the rescue the assignment aborts the whole script under set -e; an empty
  # backend falls through to the case's * branch, which is the intended path.
  backend="$(ab::capability::get "json" 2>/dev/null || printf '')"
  case "${backend}" in
    jq)
      printf '%s' "${json}" | jq -r ".${key}" 2>/dev/null
      ;;
    python3 | python)
      printf '%s' "${json}" | "${backend}" -c "import sys,json; d=json.load(sys.stdin); print(d.get('${key}',''))" 2>/dev/null
      ;;
    node)
      printf '%s' "${json}" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); process.stdout.write(String(d['${key}']??''))" 2>/dev/null
      ;;
    *)
      # Shell-only naive extraction (no nesting, no arrays)
      printf '%s' "${json}" | grep -o "\"${key}\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" 2>/dev/null | sed 's/.*:[[:space:]]*"\([^"]*\)".*/\1/'
      ;;
  esac
}

# HTTP GET
# Usage: ab::cap::http_get URL [OUTPUT_VAR]
ab::cap::http_get() {
  local url="$1"
  local backend
  backend="$(ab::capability::get "http" 2>/dev/null || printf '')"  # no backend: empty -> case * fallback
  case "${backend}" in
    curl) curl -fsSL "${url}" 2>/dev/null ;;
    wget) wget -qO- "${url}" 2>/dev/null ;;
    python3 | python)
      "${backend}" -c "import urllib.request; print(urllib.request.urlopen('${url}').read().decode())" 2>/dev/null
      ;;
    *)
      printf '[capability] ERROR: no HTTP backend\n' >&2
      return 1
      ;;
  esac
}

# SHA-256 hash of a string
ab::cap::sha256() {
  local input="$1"
  local backend
  backend="$(ab::capability::get "hash_sha256" 2>/dev/null || printf '')"  # no backend: empty -> case * fallback
  case "${backend}" in
    sha256sum) printf '%s' "${input}" | sha256sum | cut -c1-64 ;;
    openssl) printf '%s' "${input}" | openssl dgst -sha256 | awk '{print $NF}' ;;
    python3) printf '%s' "${input}" | python3 -c "import sys,hashlib; print(hashlib.sha256(sys.stdin.read().encode()).hexdigest())" ;;
    shasum) printf '%s' "${input}" | shasum -a 256 | cut -c1-64 ;;
    *)
      printf '[capability] ERROR: no sha256 backend\n' >&2
      return 1
      ;;
  esac
}

# Base64 encode
ab::cap::b64_encode() {
  local input="$1"
  local backend
  backend="$(ab::capability::get "base64" 2>/dev/null || printf '')"  # no backend: empty -> case * fallback
  case "${backend}" in
    base64) printf '%s' "${input}" | base64 ;;
    openssl) printf '%s' "${input}" | openssl base64 ;;
    python3) printf '%s' "${input}" | python3 -c "import sys,base64; print(base64.b64encode(sys.stdin.buffer.read()).decode())" ;;
    *)
      printf '[capability] ERROR: no base64 backend\n' >&2
      return 1
      ;;
  esac
}

ab::cap::b64_decode() {
  local input="$1"
  local backend
  backend="$(ab::capability::get "base64" 2>/dev/null || printf '')"  # no backend: empty -> case * fallback
  case "${backend}" in
    base64) printf '%s' "${input}" | base64 -d ;;
    openssl) printf '%s' "${input}" | openssl base64 -d ;;
    python3) printf '%s' "${input}" | python3 -c "import sys,base64; sys.stdout.buffer.write(base64.b64decode(sys.stdin.read()))" ;;
    *)
      printf '[capability] ERROR: no base64 backend\n' >&2
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------
ab::capability::report() {
  printf '\n\033[1;36m── Capability Report ──\033[0m\n'
  printf '  %-25s  %-20s  %s\n' "Capability" "Backend" "Status"
  printf '  %s\n' "$(printf '%0.s─' {1..60})"

  local def
  for def in "${_AB_CAP_DEFS[@]}"; do
    local cap="${def%%:*}"
    local backend
    backend="$(ab::registry::get_capability "${cap}" 2>/dev/null)"
    if [[ -z "${backend}" ]]; then
      backend="not detected"
    fi
    local status_color="\033[0;32m"
    [[ "${backend}" == "none" || "${backend}" == "not detected" ]] && status_color="\033[0;31m"
    printf "  %-25s  ${status_color}%-20s\033[0m\n" "${cap}" "${backend}"
  done
  printf '\n'
}
