#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: store — Persistent Typed Key-Value Store
# =============================================================================
# Features:
#   - Multiple named stores (namespaces)
#   - L1 (memory) + L2 (filesystem) dual tier
#   - TTL per key
#   - Atomic writes using temp file + rename
#   - Increment/decrement for numeric values
#   - Snapshot/restore
#   - Simple transaction support (begin/commit/rollback)
#   - Import/export (shell-sourceable format)
#
# Store directory: ${AB_CACHE_DIR}/store/<store_name>/
# File format (per key): "<expiry_epoch>\n<value>" (same as cache.sh L2)
# =============================================================================

[[ -n "${_AB_MOD_STORE_LOADED:-}" ]] && return 0
readonly _AB_MOD_STORE_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
_AB_STORE_DEFAULT="default"
_AB_STORE_CURRENT="${_AB_STORE_DEFAULT}"
_AB_STORE_BASE_DIR="${AB_CACHE_DIR:-/tmp/astrabash.cache}/store"

# In-memory L1 for all open stores: _AB_STORE_L1[store:key] = value
ab::compat::declare_assoc _AB_STORE_L1
ab::compat::declare_assoc _AB_STORE_L1_EXP # expiry epochs

# Transaction state
_AB_STORE_TX_ACTIVE=0
ab::compat::declare_assoc _AB_STORE_TX_BUF
ab::compat::declare_assoc _AB_STORE_TX_DEL

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

_ab_store_dir() {
  printf '%s/%s' "${_AB_STORE_BASE_DIR}" "${1:-${_AB_STORE_CURRENT}}"
}

_ab_store_key_file() {
  local store="${1}" key="${2}"
  local safe_key="${key//[^a-zA-Z0-9._-]/_}"
  printf '%s/%s' "$(_ab_store_dir "${store}")" "${safe_key}"
}

_ab_store_now() {
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf '%d' "${EPOCHSECONDS}"
  else
    date +%s 2>/dev/null || printf '0'
  fi
}

# ---------------------------------------------------------------------------
# ab::store::open [STORE_NAME]
# Create/open a store (mkdir). Sets current store if name given.
# ---------------------------------------------------------------------------
ab::store::open() {
  local name="${1:-${_AB_STORE_DEFAULT}}"
  _AB_STORE_CURRENT="${name}"
  local dir
  dir="$(_ab_store_dir "${name}")"
  mkdir -p "${dir}" 2>/dev/null || {
    printf '[store] ERROR: cannot create store directory: %s\n' "${dir}" >&2
    return 1
  }
}

ab::store::close() {
  ab::store::flush "${_AB_STORE_CURRENT}"
}

# ---------------------------------------------------------------------------
# ab::store::set KEY VALUE [TTL_SECONDS] [STORE]
# ---------------------------------------------------------------------------
ab::store::set() {
  local key="$1" value="$2" ttl="${3:-0}" store="${4:-${_AB_STORE_CURRENT}}"

  if [[ "${_AB_STORE_TX_ACTIVE}" == "1" ]]; then
    ab::compat::assoc_set _AB_STORE_TX_BUF "${store}:${key}" "${value}"
    ab::compat::assoc_unset _AB_STORE_TX_DEL "${store}:${key}"
    return 0
  fi

  local expiry=0
  ((ttl > 0)) && expiry=$(($(_ab_store_now) + ttl))

  # L1
  ab::compat::assoc_set _AB_STORE_L1 "${store}:${key}" "${value}"
  ab::compat::assoc_set _AB_STORE_L1_EXP "${store}:${key}" "${expiry}"

  # L2: atomic write
  local file
  file="$(_ab_store_key_file "${store}" "${key}")"
  local dir
  dir="$(dirname "${file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null || return 1

  # Per-process tmp name (BASHPID) prevents collisions between concurrent
  # subshells of the same shell writing the same key.
  local tmp="${file}.tmp.${BASHPID:-${$}}"
  printf '%s\n%s' "${expiry}" "${value}" >"${tmp}" 2>/dev/null &&
    mv "${tmp}" "${file}" 2>/dev/null || {
    rm -f "${tmp}" 2>/dev/null
    return 1
  }
}

# ---------------------------------------------------------------------------
# ab::store::get KEY [STORE]
# ---------------------------------------------------------------------------
ab::store::get() {
  local key="$1" store="${2:-${_AB_STORE_CURRENT}}"
  local now
  now="$(_ab_store_now)"

  # Check L1
  if ab::compat::assoc_has _AB_STORE_L1 "${store}:${key}"; then
    local exp
    exp="$(ab::compat::assoc_get _AB_STORE_L1_EXP "${store}:${key}")"
    if [[ -z "${exp}" || "${exp}" == "0" ]] || ((now < exp)); then
      ab::compat::assoc_get _AB_STORE_L1 "${store}:${key}"
      return 0
    else
      # Expired in L1
      ab::compat::assoc_unset _AB_STORE_L1 "${store}:${key}"
      ab::compat::assoc_unset _AB_STORE_L1_EXP "${store}:${key}"
    fi
  fi

  # Check L2
  local file
  file="$(_ab_store_key_file "${store}" "${key}")"
  [[ -f "${file}" ]] || return 1

  local expiry
  # TOCTOU guard: the L2 file can vanish/unreadable between the -f check
  # above and this read (concurrent eviction) — degrade to "no expiry"
  # instead of aborting the caller under set -e.
  expiry="$(head -1 "${file}" 2>/dev/null || printf '')"
  if [[ -n "${expiry}" && "${expiry}" != "0" ]] && ((now > expiry)); then
    rm -f "${file}" 2>/dev/null
    return 1
  fi

  local value
  value="$(tail -n +2 "${file}" 2>/dev/null || printf '')"
  # Populate L1
  ab::compat::assoc_set _AB_STORE_L1 "${store}:${key}" "${value}"
  ab::compat::assoc_set _AB_STORE_L1_EXP "${store}:${key}" "${expiry}"
  printf '%s' "${value}"
}

# ---------------------------------------------------------------------------
# ab::store::has KEY [STORE]
# ---------------------------------------------------------------------------
ab::store::has() {
  local key="$1" store="${2:-${_AB_STORE_CURRENT}}"
  ab::store::get "${key}" "${store}" &>/dev/null
}

# ---------------------------------------------------------------------------
# ab::store::delete KEY [STORE]
# ---------------------------------------------------------------------------
ab::store::delete() {
  local key="$1" store="${2:-${_AB_STORE_CURRENT}}"

  if [[ "${_AB_STORE_TX_ACTIVE}" == "1" ]]; then
    ab::compat::assoc_set _AB_STORE_TX_DEL "${store}:${key}" "1"
    ab::compat::assoc_unset _AB_STORE_TX_BUF "${store}:${key}"
    return 0
  fi

  ab::compat::assoc_unset _AB_STORE_L1 "${store}:${key}"
  ab::compat::assoc_unset _AB_STORE_L1_EXP "${store}:${key}"

  local file
  file="$(_ab_store_key_file "${store}" "${key}")"
  rm -f "${file}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# ab::store::keys [STORE] — list all non-expired keys
# ---------------------------------------------------------------------------
ab::store::keys() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  local dir
  dir="$(_ab_store_dir "${store}")"
  [[ -d "${dir}" ]] || return 0

  local now
  now="$(_ab_store_now)"
  local f key expiry
  for f in "${dir}"/*; do
    [[ -f "${f}" ]] || continue
    key="$(basename "${f}")"
    # TOCTOU guard for the head read (file may be evicted concurrently).
    expiry="$(head -1 "${f}" 2>/dev/null || printf '')"
    if [[ -z "${expiry}" || "${expiry}" == "0" ]] || ((now < expiry)); then
      printf '%s\n' "${key}"
    fi
  done
}

# ---------------------------------------------------------------------------
# ab::store::values [STORE]
# ---------------------------------------------------------------------------
ab::store::values() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  local key
  while IFS= read -r key; do
    # get() fails when the key expires/vanishes between keys() and get()
    # — print nothing for that key instead of aborting under set -e.
    if [[ -n "${key}" ]]; then
      ab::store::get "${key}" "${store}" || printf ''
    fi
  done < <(ab::store::keys "${store}")
}

# ---------------------------------------------------------------------------
# ab::store::count [STORE]
# ---------------------------------------------------------------------------
ab::store::count() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  ab::store::keys "${store}" | wc -l | tr -d ' '
}

# ---------------------------------------------------------------------------
# ab::store::clear [STORE]
# ---------------------------------------------------------------------------
ab::store::clear() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  # Clear L1 for this store
  local k
  for k in $(ab::compat::assoc_keys _AB_STORE_L1 | tr ' ' '\n'); do
    [[ "${k}" == "${store}:"* ]] && {
      ab::compat::assoc_unset _AB_STORE_L1 "${k}"
      ab::compat::assoc_unset _AB_STORE_L1_EXP "${k}"
    }
  done
  # Clear L2
  local dir
  dir="$(_ab_store_dir "${store}")"
  [[ -d "${dir}" ]] && rm -f "${dir}"/* 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# ab::store::flush [STORE] — write all L1 entries to L2
# ---------------------------------------------------------------------------
ab::store::flush() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  local k
  for k in $(ab::compat::assoc_keys _AB_STORE_L1 | tr ' ' '\n'); do
    [[ "${k}" != "${store}:"* ]] && continue
    local key="${k#${store}:}"
    local value exp
    value="$(ab::compat::assoc_get _AB_STORE_L1 "${k}")"
    exp="$(ab::compat::assoc_get _AB_STORE_L1_EXP "${k}")"
    local file
    file="$(_ab_store_key_file "${store}" "${key}")"
    local dir
    dir="$(dirname "${file}")"
    [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null || continue
    printf '%s\n%s' "${exp:-0}" "${value}" >"${file}" 2>/dev/null || true
  done
}

# ---------------------------------------------------------------------------
# ab::store::dump [STORE] — pretty print all key-value pairs
# ---------------------------------------------------------------------------
ab::store::dump() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  printf '\n\033[1;36m── Store: %s ──\033[0m\n' "${store}"
  local key
  while IFS= read -r key; do
    [[ -z "${key}" ]] && continue
    local value
    # Rescue: get() fails on racing expiry/eviction — degraded ""
    # beats aborting the user's script under set -e.
    value="$(ab::store::get "${key}" "${store}" || printf '')"
    printf '  \033[1;33m%-30s\033[0m = %s\n' "${key}" "${value}"
  done < <(ab::store::keys "${store}")
  printf '\n'
}

# ---------------------------------------------------------------------------
# ab::store::incr KEY [AMOUNT] [STORE] — atomic increment
# ab::store::decr KEY [AMOUNT] [STORE] — atomic decrement
# ---------------------------------------------------------------------------
ab::store::incr() {
  local key="$1" amount="${2:-1}" store="${3:-${_AB_STORE_CURRENT}}"
  local current
  current="$(ab::store::get "${key}" "${store}" 2>/dev/null || printf '0')"
  [[ "${current}" =~ ^-?[0-9]+$ ]] || current=0
  ab::store::set "${key}" $((current + amount)) 0 "${store}"
  printf '%d' $((current + amount))
}

ab::store::decr() {
  local key="$1" amount="${2:-1}" store="${3:-${_AB_STORE_CURRENT}}"
  ab::store::incr "${key}" $((-amount)) "${store}"
}

# ---------------------------------------------------------------------------
# ab::store::append KEY VALUE [SEPARATOR] [STORE]
# ---------------------------------------------------------------------------
ab::store::append() {
  local key="$1" value="$2" sep="${3:- }" store="${4:-${_AB_STORE_CURRENT}}"
  local current
  current="$(ab::store::get "${key}" "${store}" 2>/dev/null || printf '')"
  if [[ -z "${current}" ]]; then
    ab::store::set "${key}" "${value}" 0 "${store}"
  else
    ab::store::set "${key}" "${current}${sep}${value}" 0 "${store}"
  fi
}

# ---------------------------------------------------------------------------
# ab::store::ttl_set KEY TTL [STORE] — update TTL for existing key
# ab::store::ttl_get KEY [STORE] — get remaining TTL in seconds
# ---------------------------------------------------------------------------
ab::store::ttl_set() {
  local key="$1" ttl="$2" store="${3:-${_AB_STORE_CURRENT}}"
  local value
  value="$(ab::store::get "${key}" "${store}")" || return 1
  ab::store::set "${key}" "${value}" "${ttl}" "${store}"
}

ab::store::ttl_get() {
  local key="$1" store="${2:-${_AB_STORE_CURRENT}}"
  local file
  file="$(_ab_store_key_file "${store}" "${key}")"
  [[ -f "${file}" ]] || {
    printf '%s' '-1'
    return 1
  }
  local expiry
  # TOCTOU guard (same as get()): file may vanish between -f and head.
  expiry="$(head -1 "${file}" 2>/dev/null || printf '')"
  if [[ -z "${expiry}" || "${expiry}" == "0" ]]; then
    printf '%s' '-1' # no TTL
    return 0
  fi
  local now
  now="$(_ab_store_now)"
  local remaining=$((expiry - now))
  ((remaining < 0)) && remaining=0
  printf '%d' "${remaining}"
}

# ---------------------------------------------------------------------------
# ab::store::evict_expired [STORE]
# ---------------------------------------------------------------------------
ab::store::evict_expired() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  local dir
  dir="$(_ab_store_dir "${store}")"
  [[ -d "${dir}" ]] || return 0
  local now
  now="$(_ab_store_now)"
  local f expiry
  for f in "${dir}"/*; do
    [[ -f "${f}" ]] || continue
    expiry="$(head -1 "${f}" 2>/dev/null || printf '')"
    [[ -n "${expiry}" && "${expiry}" != "0" ]] && ((now > expiry)) && rm -f "${f}" 2>/dev/null || true
  done
}

# ---------------------------------------------------------------------------
# ab::store::list_stores — list all store namespaces
# ---------------------------------------------------------------------------
ab::store::list_stores() {
  [[ -d "${_AB_STORE_BASE_DIR}" ]] || return 0
  local d
  for d in "${_AB_STORE_BASE_DIR}"/*/; do
    [[ -d "${d}" ]] && printf '%s\n' "$(basename "${d}")"
  done
  # Explicit rc=0: a dir removed between the glob and the -d check made the
  # loop return 1 (scan_trailing_and 2026-12-15).
  return 0
}

# ---------------------------------------------------------------------------
# ab::store::destroy [STORE] — permanently delete store and all data
# ---------------------------------------------------------------------------
ab::store::destroy() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  ab::store::clear "${store}"
  local dir
  dir="$(_ab_store_dir "${store}")"
  rm -rf "${dir}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# ab::store::snapshot SNAPSHOT_NAME [STORE]
# ab::store::restore  SNAPSHOT_NAME [STORE]
# ---------------------------------------------------------------------------
ab::store::snapshot() {
  local snap_name="$1" store="${2:-${_AB_STORE_CURRENT}}"
  local snap_dir="${_AB_STORE_BASE_DIR}/__snapshots__/${snap_name}"
  mkdir -p "${snap_dir}" 2>/dev/null || return 1
  local src
  src="$(_ab_store_dir "${store}")"
  [[ -d "${src}" ]] && cp -r "${src}/." "${snap_dir}/" 2>/dev/null || true
  printf '[store] Snapshot saved: %s\n' "${snap_name}" >&2
}

ab::store::restore() {
  local snap_name="$1" store="${2:-${_AB_STORE_CURRENT}}"
  local snap_dir="${_AB_STORE_BASE_DIR}/__snapshots__/${snap_name}"
  [[ -d "${snap_dir}" ]] || {
    printf '[store] ERROR: snapshot not found: %s\n' "${snap_name}" >&2
    return 1
  }
  ab::store::clear "${store}"
  local dst
  dst="$(_ab_store_dir "${store}")"
  mkdir -p "${dst}" 2>/dev/null
  cp -r "${snap_dir}/." "${dst}/" 2>/dev/null || true
  printf '[store] Snapshot restored: %s\n' "${snap_name}" >&2
}

# ---------------------------------------------------------------------------
# ab::store::export [STORE] — print as sourceable shell key=value pairs
# ab::store::import FILE [STORE] — read from exported file
# ---------------------------------------------------------------------------
ab::store::export() {
  local store="${1:-${_AB_STORE_CURRENT}}"
  local key
  while IFS= read -r key; do
    [[ -z "${key}" ]] && continue
    local value
    # Rescue: racing expiry/eviction between keys() and get().
    value="$(ab::store::get "${key}" "${store}" || printf '')"
    printf '%s=%q\n' "${key}" "${value}"
  done < <(ab::store::keys "${store}")
}

ab::store::import() {
  local file="$1" store="${2:-${_AB_STORE_CURRENT}}"
  [[ -f "${file}" ]] || {
    printf '[store] ERROR: file not found: %s\n' "${file}" >&2
    return 1
  }
  ab::store::open "${store}"
  local line key value
  while IFS= read -r line; do
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    # Trim leading whitespace, then an optional "export " prefix
    line="${line#"${line%%[![:space:]]*}"}"
    [[ "${line}" == export\ * ]] && line="${line#export }"
    key="${line%%=*}"
    value="${line#*=}"
    # Trim trailing whitespace from the key
    key="${key%"${key##*[![:space:]]}"}"
    [[ -z "${key}" ]] && continue
    # Strip ONE pair of matching surrounding quotes from the value.
    # NO eval here: file content is untrusted input — the previous
    # `eval "ab::store::set \"${key}\" ${value} …"` executed command
    # substitutions and backticks embedded in the file (CVE-class bug).
    if [[ "${value}" == '"'*'"' && "${#value}" -ge 2 ]]; then
      value="${value#\"}"
      value="${value%\"}"
    elif [[ "${value}" == "'"*"'" && "${#value}" -ge 2 ]]; then
      value="${value#\'}"
      value="${value%\'}"
    fi
    ab::store::set "${key}" "${value}" 0 "${store}"
  done <"${file}"
}

# ---------------------------------------------------------------------------
# Transaction support
# ---------------------------------------------------------------------------
ab::store::transaction_begin() {
  if [[ "${_AB_STORE_TX_ACTIVE}" == "1" ]]; then
    printf '[store] WARN: transaction already active\n' >&2
    return 1
  fi
  _AB_STORE_TX_ACTIVE=1
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_STORE_TX_BUF=()
    typeset -gA _AB_STORE_TX_DEL=()
  else
    _AB_STORE_TX_BUF=()
    _AB_STORE_TX_DEL=()
  fi
}

ab::store::transaction_commit() {
  [[ "${_AB_STORE_TX_ACTIVE}" != "1" ]] && return 1
  _AB_STORE_TX_ACTIVE=0

  # Apply buffered sets
  local k
  for k in $(ab::compat::assoc_keys _AB_STORE_TX_BUF | tr ' ' '\n'); do
    local store="${k%%:*}" key="${k#*:}" value
    value="$(ab::compat::assoc_get _AB_STORE_TX_BUF "${k}")"
    _AB_STORE_TX_ACTIVE=0
    ab::store::set "${key}" "${value}" 0 "${store}"
  done

  # Apply buffered deletes
  for k in $(ab::compat::assoc_keys _AB_STORE_TX_DEL | tr ' ' '\n'); do
    local store="${k%%:*}" key="${k#*:}"
    _AB_STORE_TX_ACTIVE=0
    ab::store::delete "${key}" "${store}"
  done

  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_STORE_TX_BUF=()
    typeset -gA _AB_STORE_TX_DEL=()
  else
    _AB_STORE_TX_BUF=()
    _AB_STORE_TX_DEL=()
  fi
}

ab::store::transaction_rollback() {
  _AB_STORE_TX_ACTIVE=0
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_STORE_TX_BUF=()
    typeset -gA _AB_STORE_TX_DEL=()
  else
    _AB_STORE_TX_BUF=()
    _AB_STORE_TX_DEL=()
  fi
  printf '[store] Transaction rolled back\n' >&2
}
