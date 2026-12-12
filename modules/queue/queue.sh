#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: queue — FIFO / LIFO / priority queue
# =============================================================================
[[ -n "${_AB_MOD_QUEUE_LOADED:-}" ]] && return 0
_AB_MOD_QUEUE_LOADED=1

# ---------------------------------------------------------------------------
# Internal state  (declare -gA so state survives autoload function scope)
# ---------------------------------------------------------------------------
declare -gA _AB_Q_DATA=()
declare -gA _AB_Q_TYPE=()
declare -gA _AB_Q_PRIO=()

# Global result — set by pop/peek so callers avoid $() subshell traps
_AB_Q_RESULT=""

# ---------------------------------------------------------------------------
# ab::queue::new NAME [fifo|lifo]
# Create a named queue. Name is required; prefer short identifiers.
# ---------------------------------------------------------------------------
ab::queue::new() {
  local id="$1" type="${2:-fifo}"
  [[ -z "${id}" ]] && {
    printf '[queue::new] NAME is required\n' >&2
    return 1
  }
  _AB_Q_DATA["${id}"]=""
  _AB_Q_TYPE["${id}"]="${type}"
  _AB_Q_PRIO["${id}"]=""
}

# ---------------------------------------------------------------------------
# ab::queue::new_stack NAME — convenience alias for LIFO queue
# ---------------------------------------------------------------------------
ab::queue::new_stack() {
  ab::queue::new "${1:-}" "lifo"
}

# ---------------------------------------------------------------------------
# ab::queue::push NAME ITEM...
# ---------------------------------------------------------------------------
ab::queue::push() {
  local id="$1"
  shift
  local item
  for item in "$@"; do
    item="${item//$'\x01'/_}"
    local current="${_AB_Q_DATA["${id}"]:-}"
    if [[ -z "${current}" ]]; then
      _AB_Q_DATA["${id}"]="${item}"
    else
      _AB_Q_DATA["${id}"]="${current}"$'\x01'"${item}"
    fi
  done
}

# ---------------------------------------------------------------------------
# ab::queue::pop NAME [RETVAR]
# Remove and return the next item.
# Result stored in RETVAR (if given) or global _AB_Q_RESULT; also printed.
# ---------------------------------------------------------------------------
ab::queue::pop() {
  local id="$1" _retvar="${2:-}"
  local data="${_AB_Q_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 1

  local type="${_AB_Q_TYPE["${id}"]:-fifo}"
  local item remainder

  if [[ "${type}" == "lifo" ]]; then
    item="${data##*$'\x01'}"
    if [[ "${data}" == *$'\x01'* ]]; then
      remainder="${data%$'\x01'*}"
    else
      remainder=""
    fi
  else
    item="${data%%$'\x01'*}"
    if [[ "${data}" == *$'\x01'* ]]; then
      remainder="${data#*$'\x01'}"
    else
      remainder=""
    fi
  fi

  _AB_Q_DATA["${id}"]="${remainder}"
  _AB_Q_RESULT="${item}"
  if [[ -n "${_retvar}" ]]; then
    printf -v "${_retvar}" '%s' "${item}"
  else
    printf '%s' "${item}"
  fi
}

# ---------------------------------------------------------------------------
# ab::queue::peek NAME [RETVAR]
# Return next item WITHOUT removing it.
# ---------------------------------------------------------------------------
ab::queue::peek() {
  local id="$1" _retvar="${2:-}"
  local data="${_AB_Q_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 1
  local type="${_AB_Q_TYPE["${id}"]:-fifo}"
  local item
  if [[ "${type}" == "lifo" ]]; then
    item="${data##*$'\x01'}"
  else
    item="${data%%$'\x01'*}"
  fi
  _AB_Q_RESULT="${item}"
  if [[ -n "${_retvar}" ]]; then
    printf -v "${_retvar}" '%s' "${item}"
  else
    printf '%s' "${item}"
  fi
}

# ---------------------------------------------------------------------------
# ab::queue::size NAME
# ---------------------------------------------------------------------------
ab::queue::size() {
  local id="$1"
  local data="${_AB_Q_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && printf '0' && return 0
  local count=1 remainder="${data}"
  while [[ "${remainder}" == *$'\x01'* ]]; do
    remainder="${remainder#*$'\x01'}"
    count=$((count + 1))
  done
  printf '%d' "${count}"
}

# ---------------------------------------------------------------------------
# ab::queue::is_empty NAME — returns 0 if empty, 1 if not
# ---------------------------------------------------------------------------
ab::queue::is_empty() {
  [[ -z "${_AB_Q_DATA["${1}"]:-}" ]]
}

# ---------------------------------------------------------------------------
# ab::queue::flush NAME — print all items (one per line) and clear queue
# ---------------------------------------------------------------------------
ab::queue::flush() {
  local id="$1"
  local data="${_AB_Q_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 0
  printf '%s' "${data}" | tr $'\x01' '\n'
  printf '\n'
  _AB_Q_DATA["${id}"]=""
}

# ---------------------------------------------------------------------------
# ab::queue::to_array NAME ARRAY_NAME — copy items into named array
# ARRAY_NAME must be a plain shell identifier: it is interpolated into an
# eval string and passed to `read -ra`, so any other shape could only ever
# execute attacker text or abort the caller under set -e — never reference
# a real array. Invalid names are rejected loudly (warn + rc=1).
# ---------------------------------------------------------------------------
ab::queue::to_array() {
  local id="$1" arr_name="$2"
  if [[ ! "${arr_name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
    printf '[queue] WARN: to_array rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  local data="${_AB_Q_DATA["${id}"]:-}"
  if [[ -z "${data}" ]]; then
    eval "${arr_name}=()"
    return 0
  fi
  local IFS=$'\x01'
  # shellcheck disable=SC2229
  read -ra "${arr_name}" <<<"${data}"
}

# ---------------------------------------------------------------------------
# ab::queue::push_priority NAME PRIORITY ITEM
# Higher urgency = lower number = dequeued first
# ---------------------------------------------------------------------------
ab::queue::push_priority() {
  local id="$1" prio="$2" item="$3"
  item="${item//$'\x01'/_}"
  item="${item//$'\x03'/_}"
  local entry="${prio}"$'\x03'"${item}"
  local current="${_AB_Q_PRIO["${id}"]:-}"
  if [[ -z "${current}" ]]; then
    _AB_Q_PRIO["${id}"]="${entry}"
  else
    _AB_Q_PRIO["${id}"]="${current}"$'\x01'"${entry}"
  fi
}

# ---------------------------------------------------------------------------
# ab::queue::pop_priority NAME [RETVAR]
# ---------------------------------------------------------------------------
ab::queue::pop_priority() {
  local id="$1" _retvar="${2:-}"
  local data="${_AB_Q_PRIO["${id}"]:-}"
  [[ -z "${data}" ]] && return 1

  local best_prio="" best_item="" best_entry=""
  local entry
  while IFS= read -r entry; do
    [[ -z "${entry}" ]] && continue
    local p="${entry%%$'\x03'*}"
    local v="${entry#*$'\x03'}"
    if [[ -z "${best_prio}" ]] || ((p < best_prio)); then
      best_prio="${p}"
      best_item="${v}"
      best_entry="${entry}"
    fi
  done < <(printf '%s\n' "${data}" | tr $'\x01' '\n')

  local new_data=""
  while IFS= read -r entry; do
    [[ -z "${entry}" ]] && continue
    [[ "${entry}" == "${best_entry}" ]] && continue
    if [[ -z "${new_data}" ]]; then
      new_data="${entry}"
    else
      new_data+=$'\x01'"${entry}"
    fi
  done < <(printf '%s\n' "${data}" | tr $'\x01' '\n')

  _AB_Q_PRIO["${id}"]="${new_data}"
  _AB_Q_RESULT="${best_item}"
  if [[ -n "${_retvar}" ]]; then
    printf -v "${_retvar}" '%s' "${best_item}"
  else
    printf '%s' "${best_item}"
  fi
}

# ---------------------------------------------------------------------------
# ab::queue::destroy NAME
# ---------------------------------------------------------------------------
ab::queue::destroy() {
  local id="$1"
  unset "_AB_Q_DATA[${id}]" "_AB_Q_TYPE[${id}]" "_AB_Q_PRIO[${id}]"
}
