#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: pipeline — Composable data transformation pipelines
# =============================================================================
[[ -n "${_AB_MOD_PIPELINE_LOADED:-}" ]] && return 0
_AB_MOD_PIPELINE_LOADED=1

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------
declare -gA _AB_PL_DATA=()

# ---------------------------------------------------------------------------
# ab::pipeline::new NAME ITEM...
# Create a named pipeline pre-populated with ITEM values.
# NAME is required (no auto-generation to avoid subshell issues).
# ---------------------------------------------------------------------------
ab::pipeline::new() {
  local id="$1"
  shift
  [[ -z "${id}" ]] && {
    printf '[pipeline::new] NAME is required\n' >&2
    return 1
  }
  _AB_PL_DATA["${id}"]=""
  local item
  for item in "$@"; do
    _ab_pl_append "${id}" "${item}"
  done
}

_ab_pl_append() {
  local id="$1" item="$2"
  item="${item//$'\x01'/_}"
  local cur="${_AB_PL_DATA["${id}"]:-}"
  if [[ -z "${cur}" ]]; then
    _AB_PL_DATA["${id}"]="${item}"
  else
    _AB_PL_DATA["${id}"]="${cur}"$'\x01'"${item}"
  fi
}

_ab_pl_items() {
  local id="$1"
  local data="${_AB_PL_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 0
  printf '%s\n' "${data}" | tr $'\x01' '\n'
}

# ---------------------------------------------------------------------------
# ab::pipeline::map NAME FUNC — apply FUNC to each item (in-place)
# ---------------------------------------------------------------------------
ab::pipeline::map() {
  local id="$1" fn="$2"
  local new_data="" item result
  while IFS= read -r item; do
    result="$("${fn}" "${item}")"
    if [[ -z "${new_data}" ]]; then
      new_data="${result}"
    else
      new_data+=$'\x01'"${result}"
    fi
  done < <(_ab_pl_items "${id}")
  _AB_PL_DATA["${id}"]="${new_data}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::filter NAME FUNC — keep items where FUNC returns 0
# ---------------------------------------------------------------------------
ab::pipeline::filter() {
  local id="$1" fn="$2"
  local new_data="" item
  while IFS= read -r item; do
    if "${fn}" "${item}" >/dev/null 2>&1; then
      if [[ -z "${new_data}" ]]; then
        new_data="${item}"
      else
        new_data+=$'\x01'"${item}"
      fi
    fi
  done < <(_ab_pl_items "${id}")
  _AB_PL_DATA["${id}"]="${new_data}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::reduce NAME FUNC INITIAL — fold to single value (prints result)
# ---------------------------------------------------------------------------
ab::pipeline::reduce() {
  local id="$1" fn="$2" acc="${3:-}"
  local item
  while IFS= read -r item; do
    acc="$("${fn}" "${acc}" "${item}")"
  done < <(_ab_pl_items "${id}")
  printf '%s' "${acc}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::tap NAME FUNC — run FUNC on each item (side effects only)
# ---------------------------------------------------------------------------
ab::pipeline::tap() {
  local id="$1" fn="$2"
  local item
  while IFS= read -r item; do
    "${fn}" "${item}" || true
  done < <(_ab_pl_items "${id}")
}

# ---------------------------------------------------------------------------
# ab::pipeline::take NAME N — keep first N items
# ---------------------------------------------------------------------------
ab::pipeline::take() {
  local id="$1" n="$2"
  local new_data="" count=0 item
  while IFS= read -r item; do
    ((count >= n)) && break
    if [[ -z "${new_data}" ]]; then
      new_data="${item}"
    else
      new_data+=$'\x01'"${item}"
    fi
    count=$((count + 1))
  done < <(_ab_pl_items "${id}")
  _AB_PL_DATA["${id}"]="${new_data}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::skip NAME N — discard first N items
# ---------------------------------------------------------------------------
ab::pipeline::skip() {
  local id="$1" n="$2"
  local new_data="" skipped=0 item
  while IFS= read -r item; do
    if ((skipped < n)); then
      skipped=$((skipped + 1))
      continue
    fi
    if [[ -z "${new_data}" ]]; then
      new_data="${item}"
    else
      new_data+=$'\x01'"${item}"
    fi
  done < <(_ab_pl_items "${id}")
  _AB_PL_DATA["${id}"]="${new_data}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::sort NAME [asc|desc]
# ---------------------------------------------------------------------------
ab::pipeline::sort() {
  local id="$1" dir="${2:-asc}"
  local data="${_AB_PL_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 0
  local sorted
  if [[ "${dir}" == "desc" ]]; then
    sorted="$(printf '%s' "${data}" | tr $'\x01' '\n' | sort -r | tr '\n' $'\x01')"
  else
    sorted="$(printf '%s' "${data}" | tr $'\x01' '\n' | sort | tr '\n' $'\x01')"
  fi
  _AB_PL_DATA["${id}"]="${sorted%$'\x01'}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::unique NAME — remove duplicate items
# ---------------------------------------------------------------------------
ab::pipeline::unique() {
  local id="$1"
  local data="${_AB_PL_DATA["${id}"]:-}"
  [[ -z "${data}" ]] && return 0
  local deduped
  deduped="$(printf '%s' "${data}" | tr $'\x01' '\n' | awk '!seen[$0]++' | tr '\n' $'\x01')"
  _AB_PL_DATA["${id}"]="${deduped%$'\x01'}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::flatten NAME — split whitespace-containing items
# ---------------------------------------------------------------------------
ab::pipeline::flatten() {
  local id="$1"
  local new_data="" item word
  while IFS= read -r item; do
    for word in ${item}; do
      if [[ -z "${new_data}" ]]; then
        new_data="${word}"
      else
        new_data+=$'\x01'"${word}"
      fi
    done
  done < <(_ab_pl_items "${id}")
  _AB_PL_DATA["${id}"]="${new_data}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::batch NAME SIZE FUNC
# ---------------------------------------------------------------------------
ab::pipeline::batch() {
  local id="$1" size="$2" fn="$3"
  local batch=() count=0 item
  while IFS= read -r item; do
    batch+=("${item}")
    count=$((count + 1))
    if ((count >= size)); then
      "${fn}" "${batch[@]}" || true
      batch=()
      count=0
    fi
  done < <(_ab_pl_items "${id}")
  ((${#batch[@]} > 0)) && "${fn}" "${batch[@]}" || true
}

# ---------------------------------------------------------------------------
# ab::pipeline::run NAME — print all items to stdout (one per line)
# ---------------------------------------------------------------------------
ab::pipeline::run() {
  _ab_pl_items "$1"
}

# ---------------------------------------------------------------------------
# ab::pipeline::to_array NAME ARRAY_NAME — populate named bash array
# ARRAY_NAME must be a plain shell identifier: it is interpolated into an
# eval string and passed to `read -ra`, so any other shape could only ever
# execute attacker text or abort the caller under set -e — never reference
# a real array. Invalid names are rejected loudly (warn + rc=1).
# ---------------------------------------------------------------------------
ab::pipeline::to_array() {
  local id="$1" arr_name="$2"
  if [[ ! "${arr_name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
    printf '[pipeline] WARN: to_array rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  local data="${_AB_PL_DATA["${id}"]:-}"
  if [[ -z "${data}" ]]; then
    eval "${arr_name}=()"
    return 0
  fi
  local _IFS_SAVE="${IFS}"
  IFS=$'\x01'
  # shellcheck disable=SC2229
  read -ra "${arr_name}" <<<"${data}"
  IFS="${_IFS_SAVE}"
}

# ---------------------------------------------------------------------------
# ab::pipeline::destroy NAME
# ---------------------------------------------------------------------------
ab::pipeline::destroy() {
  unset "_AB_PL_DATA[${1}]"
}
