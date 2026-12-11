#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Dual-Tier Cache Subsystem
# =============================================================================
# Provides two cache tiers:
#   L1 — In-memory (associative arrays). Zero I/O. Process-scoped.
#   L2 — Filesystem (AB_CACHE_DIR). Persists across runs. TTL-aware.
#
# Unified API (ab::cache::*) tries L1 first, falls through to L2.
#
# TTL semantics:
#   0  = no expiry (live forever)
#   >0 = expiry in seconds from time of set
#
# Public API:
#   ab::cache::set KEY VALUE [TTL]
#   ab::cache::get KEY
#   ab::cache::has KEY
#   ab::cache::delete KEY
#   ab::cache::flush
#   ab::cache::stats
#   ab::cache::memoize KEY TTL FUNC [ARGS...]
#
# L1-only API:
#   ab::cache::l1::set KEY VALUE [TTL]
#   ab::cache::l1::get KEY
#   ab::cache::l1::has KEY
#   ab::cache::l1::delete KEY
#   ab::cache::l1::flush
#   ab::cache::l1::count
#
# L2-only API:
#   ab::cache::l2::set KEY VALUE [TTL]
#   ab::cache::l2::get KEY
#   ab::cache::l2::has KEY
#   ab::cache::l2::delete KEY
#   ab::cache::l2::flush
#   ab::cache::l2::count
# =============================================================================

[[ -n "${_AB_CACHE_LOADED:-}" ]] && return 0
readonly _AB_CACHE_LOADED=1

# ---------------------------------------------------------------------------
# L1 Storage — associative arrays (in-memory)
# ---------------------------------------------------------------------------
# _AB_CACHE_L1_DATA[key]   = value
# _AB_CACHE_L1_EXPIRY[key] = unix epoch of expiry (0 = never)

ab::compat::declare_assoc _AB_CACHE_L1_DATA
ab::compat::declare_assoc _AB_CACHE_L1_EXPIRY

# ---------------------------------------------------------------------------
# Internal: current epoch seconds
# ---------------------------------------------------------------------------
_ab_cache_now() {
  if [[ "${AB_SHELL}" == "bash" ]] && ((BASH_VERSINFO[0] >= 5)); then
    printf '%d' "${EPOCHSECONDS}"
  else
    date +%s 2>/dev/null || printf '0'
  fi
}

# ---------------------------------------------------------------------------
# Internal: safe key → filename mapping (replace non-alnum with _)
# ---------------------------------------------------------------------------
_ab_cache_l2_file() {
  local key="$1"
  local safe_key="${key//[^a-zA-Z0-9._-]/_}"
  printf '%s/%s' "${AB_CACHE_DIR}" "${safe_key}"
}

# ---------------------------------------------------------------------------
# L1 Cache — in-memory
# ---------------------------------------------------------------------------

ab::cache::l1::set() {
  local key="$1" value="$2" ttl="${3:-0}"
  local expiry=0
  if ((ttl > 0)); then
    expiry=$(($(_ab_cache_now) + ttl))
  fi
  ab::compat::assoc_set _AB_CACHE_L1_DATA "${key}" "${value}"
  ab::compat::assoc_set _AB_CACHE_L1_EXPIRY "${key}" "${expiry}"
}

ab::cache::l1::get() {
  local key="$1"
  local expiry
  expiry="$(ab::compat::assoc_get _AB_CACHE_L1_EXPIRY "${key}")"

  if [[ -z "${expiry}" ]]; then
    return 1
  fi

  if ((expiry > 0)) && (($(_ab_cache_now) > expiry)); then
    ab::cache::l1::delete "${key}"
    return 1
  fi

  ab::compat::assoc_get _AB_CACHE_L1_DATA "${key}"
}

ab::cache::l1::has() {
  local key="$1"
  local expiry
  expiry="$(ab::compat::assoc_get _AB_CACHE_L1_EXPIRY "${key}")"

  if [[ -z "${expiry}" ]]; then
    return 1
  fi

  if ((expiry > 0)) && (($(_ab_cache_now) > expiry)); then
    ab::cache::l1::delete "${key}"
    return 1
  fi

  return 0
}

ab::cache::l1::delete() {
  local key="$1"
  ab::compat::assoc_unset _AB_CACHE_L1_DATA "${key}"
  ab::compat::assoc_unset _AB_CACHE_L1_EXPIRY "${key}"
}

ab::cache::l1::flush() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_CACHE_L1_DATA=()
    typeset -gA _AB_CACHE_L1_EXPIRY=()
  else
    declare -gA _AB_CACHE_L1_DATA=()
    declare -gA _AB_CACHE_L1_EXPIRY=()
  fi
}

ab::cache::l1::count() {
  # fork-free: use assoc_count instead of wc -w subshell
  ab::compat::assoc_count _AB_CACHE_L1_DATA
}

# ---------------------------------------------------------------------------
# L2 Cache — filesystem
# ---------------------------------------------------------------------------
# File format (single file per key):
#   Line 1: expiry (epoch, 0 = never)
#   Line 2+: value (may be multiline)

ab::cache::l2::set() {
  local key="$1" value="$2" ttl="${3:-0}"
  local expiry=0

  if ((ttl > 0)); then
    expiry=$(($(_ab_cache_now) + ttl))
  fi

  local file
  file="$(_ab_cache_l2_file "${key}")"
  mkdir -p "${AB_CACHE_DIR}" 2>/dev/null || return 1
  printf '%s\n%s' "${expiry}" "${value}" >"${file}" 2>/dev/null
}

ab::cache::l2::get() {
  local key="$1"
  local file
  file="$(_ab_cache_l2_file "${key}")"

  [[ ! -f "${file}" ]] && return 1

  local expiry
  expiry="$(head -1 "${file}" 2>/dev/null || printf '')"

  if [[ -z "${expiry}" ]]; then
    return 1
  fi

  if ((expiry > 0)) && (($(_ab_cache_now) > expiry)); then
    rm -f "${file}" 2>/dev/null
    return 1
  fi

  tail -n +2 "${file}" 2>/dev/null
}

ab::cache::l2::has() {
  local key="$1"
  local file
  file="$(_ab_cache_l2_file "${key}")"

  [[ ! -f "${file}" ]] && return 1

  local expiry
  # || printf '': the file can be evicted concurrently between the -f check
  # and this read (TOCTOU) — an empty expiry is already handled as a miss
  # below; aborting the caller's script under set -e was never intended.
  expiry="$(head -1 "${file}" 2>/dev/null || printf '')"

  if [[ -z "${expiry}" ]]; then
    return 1
  fi

  if ((expiry > 0)) && (($(_ab_cache_now) > expiry)); then
    rm -f "${file}" 2>/dev/null
    return 1
  fi

  return 0
}

ab::cache::l2::delete() {
  local key="$1"
  local file
  file="$(_ab_cache_l2_file "${key}")"
  rm -f "${file}" 2>/dev/null
}

ab::cache::l2::flush() {
  [[ -d "${AB_CACHE_DIR}" ]] && rm -f "${AB_CACHE_DIR}"/* 2>/dev/null || true
}

ab::cache::l2::count() {
  [[ ! -d "${AB_CACHE_DIR}" ]] && {
    printf '0'
    return
  }
  local n
  n="$(find "${AB_CACHE_DIR}" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')"
  printf '%d' "${n:-0}"
}

# ---------------------------------------------------------------------------
# Unified Cache API — L1 first, fall through to L2
# ---------------------------------------------------------------------------

ab::cache::set() {
  local key="$1" value="$2" ttl="${3:-0}"
  ab::cache::l1::set "${key}" "${value}" "${ttl}"
  ab::cache::l2::set "${key}" "${value}" "${ttl}"
}

ab::cache::get() {
  local key="$1"
  local val

  if ab::cache::l1::has "${key}"; then
    ab::cache::l1::get "${key}"
    return $?
  fi

  if ab::cache::l2::has "${key}"; then
    # || printf '': l2::get also returns 1 when the entry is evicted
    # concurrently between l2::has and this read — treat as a cache miss.
    val="$(ab::cache::l2::get "${key}" || printf '')"
    if [[ -z "${val}" ]]; then
      return 1
    fi
    ab::cache::l1::set "${key}" "${val}" 0
    printf '%s' "${val}"
    return 0
  fi

  return 1
}

ab::cache::has() {
  local key="$1"
  ab::cache::l1::has "${key}" || ab::cache::l2::has "${key}"
}

ab::cache::delete() {
  local key="$1"
  ab::cache::l1::delete "${key}"
  ab::cache::l2::delete "${key}"
}

ab::cache::flush() {
  ab::cache::l1::flush
  ab::cache::l2::flush
}

# ---------------------------------------------------------------------------
# Memoize — cache the output of a function call
# Usage: ab::cache::memoize KEY TTL FUNC [ARGS...]
# ---------------------------------------------------------------------------
ab::cache::memoize() {
  local key="$1" ttl="$2" func="$3"
  shift 3

  if ab::cache::has "${key}"; then
    ab::cache::get "${key}"
    return 0
  fi

  local result
  # The wrapped function may legitimately fail; a failing producer must NOT
  # abort the caller's script under set -e, and its (possibly partial) output
  # must NOT be cached. Print the output and propagate the status instead.
  local _rc=0
  result="$("${func}" "$@" )" || _rc=$?
  if (( _rc != 0 )); then
    printf '%s' "${result}"
    return "${_rc}"
  fi
  ab::cache::set "${key}" "${result}" "${ttl}"
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------
ab::cache::stats() {
  local l1_count l2_count
  l1_count="$(ab::cache::l1::count)"
  l2_count="$(ab::cache::l2::count)"
  printf 'L1: %d entries  L2: %d entries' "${l1_count}" "${l2_count}"
}

# Evict all expired L2 entries (maintenance)
ab::cache::evict_expired() {
  [[ ! -d "${AB_CACHE_DIR}" ]] && return 0
  local now
  now="$(_ab_cache_now)"
  local f expiry
  while IFS= read -r -d '' f; do
    # || printf '': concurrent eviction can remove the file between the
    # find listing and this read; empty expiry is skipped by the -n guard.
    expiry="$(head -1 "${f}" 2>/dev/null || printf '')"
    if [[ -n "${expiry}" ]] && ((expiry > 0)) && ((now > expiry)); then
      rm -f "${f}" 2>/dev/null
    fi
  done < <(find "${AB_CACHE_DIR}" -maxdepth 1 -type f -print0 2>/dev/null)
}
