#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: arr — Array Operations
# =============================================================================
# All operations use pure bash — no external tools needed.
# Functions operate on named arrays via eval (safe, validated inputs only).
# ---------------------------------------------------------------------------
# USAGE NOTE: Most functions take array NAMES (not values) for in-place ops.
#   ab::arr::push  MY_ARR "value"
#   ab::arr::sort  MY_ARR
# Functions returning values print to stdout.
# =============================================================================

[[ -n "${_AB_MOD_ARR_LOADED:-}" ]] && return 0
readonly _AB_MOD_ARR_LOADED=1

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------

ab::arr::contains() {
  local arr_name="$1" value="$2"
  local item
  eval "for item in \"\${${arr_name}[@]:-}\"; do
    [[ \"\${item}\" == \"${value}\" ]] && return 0
  done"
  return 1
}

ab::arr::index_of() {
  local arr_name="$1" value="$2" i=0
  eval "local _len=\${#${arr_name}[@]}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]}"; do
    [[ "${item}" == "${value}" ]] && {
      printf '%d' "${i}"
      return 0
    }
    i=$((i + 1))
  done
  printf '%d' -1
}

ab::arr::count() {
  eval "printf '%d' \"\${#${1}[@]}\""
}

ab::arr::first() {
  eval "printf '%s' \"\${${1}[0]}\""
}

ab::arr::last() {
  eval "local _n=\${#${1}[@]}; printf '%s' \"\${${1}[\$((_n-1))]}\""
}

# ---------------------------------------------------------------------------
# Mutation
# ---------------------------------------------------------------------------

ab::arr::push() {
  eval "${1}+=(\"\$2\")"
}

ab::arr::pop() {
  local _ab_pop_n
  eval "_ab_pop_n=\${#${1}[@]}"
  if ((_ab_pop_n > 0)); then
    _ab_pop_n=$((_ab_pop_n - 1))
    eval "unset '${1}[${_ab_pop_n}]'"
  fi
}

ab::arr::shift() {
  eval "${1}=(\"\${${1}[@]:1}\")"
}

ab::arr::unshift() {
  eval "${1}=(\"\$2\" \"\${${1}[@]:-}\")"
}

ab::arr::reverse() {
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local reversed=() i
  for ((i = ${#_arr[@]} - 1; i >= 0; i--)); do
    reversed+=("${_arr[$i]}")
  done
  eval "${arr_name}=(\"\${reversed[@]:-}\")"
}

ab::arr::unique() {
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local seen=() item found
  for item in "${_arr[@]}"; do
    found=0
    local s
    for s in "${seen[@]:-}"; do
      [[ "${s}" == "${item}" ]] && found=1 && break
    done
    [[ "${found}" == "0" ]] && seen+=("${item}")
  done
  eval "${arr_name}=(\"\${seen[@]:-}\")"
}

ab::arr::flatten() {
  # Flatten space-separated elements that might themselves contain spaces
  # (shallow 1-level flatten of string elements)
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local flat=() elem
  for elem in "${_arr[@]:-}"; do
    local sub
    for sub in ${elem}; do
      flat+=("${sub}")
    done
  done
  eval "${arr_name}=(\"\${flat[@]:-}\")"
}

# ---------------------------------------------------------------------------
# Slice / splice
# ---------------------------------------------------------------------------

ab::arr::slice() {
  local arr_name="$1" start="${2:-0}" length="${3:-}"
  if [[ -n "${length}" ]]; then
    eval "printf '%s\n' \"\${${arr_name}[@]:${start}:${length}}\""
  else
    eval "printf '%s\n' \"\${${arr_name}[@]:${start}}\""
  fi
}

ab::arr::splice() {
  local arr_name="$1" start="$2" delete_count="$3"
  shift 3
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local before=("${_arr[@]:0:${start}}")
  local after=("${_arr[@]:$((start + delete_count))}")
  eval "${arr_name}=(\"\${before[@]:-}\" \"\$@\" \"\${after[@]:-}\")"
}

# ---------------------------------------------------------------------------
# Sorting
# ---------------------------------------------------------------------------

ab::arr::sort() {
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=()
  IFS=$'\n' read -ra sorted < <(printf '%s\n' "${_arr[@]}" | sort)
  eval "${arr_name}=(\"\${sorted[@]:-}\")"
}

ab::arr::sort_desc() {
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=()
  IFS=$'\n' read -ra sorted < <(printf '%s\n' "${_arr[@]}" | sort -r)
  eval "${arr_name}=(\"\${sorted[@]:-}\")"
}

# Numeric sort
ab::arr::sort_by() {
  local arr_name="$1" mode="${2:-alpha}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=()
  case "${mode}" in
    num | numeric) IFS=$'\n' read -ra sorted < <(printf '%s\n' "${_arr[@]}" | sort -n) ;;
    rnum) IFS=$'\n' read -ra sorted < <(printf '%s\n' "${_arr[@]}" | sort -rn) ;;
    *) IFS=$'\n' read -ra sorted < <(printf '%s\n' "${_arr[@]}" | sort) ;;
  esac
  eval "${arr_name}=(\"\${sorted[@]:-}\")"
}

# ---------------------------------------------------------------------------
# Join / split
# ---------------------------------------------------------------------------

ab::arr::join() {
  local arr_name="$1" delim="${2:-,}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local result="" item first=1
  for item in "${_arr[@]:-}"; do
    if [[ "${first}" == "1" ]]; then
      result="${item}"
      first=0
    else result+="${delim}${item}"; fi
  done
  printf '%s' "${result}"
}

ab::arr::split() {
  local input="$1" delim="${2:- }" arr_name="$3"
  local IFS="${delim}"
  eval "${arr_name}=()"
  local item
  while IFS="${delim}" read -r item; do
    eval "${arr_name}+=(\"\${item}\")"
  done <<<"${input}"
}

# ---------------------------------------------------------------------------
# Functional — filter, map, reduce
# ---------------------------------------------------------------------------

# Filter: keep elements for which FUNC returns 0
# Usage: ab::arr::filter ARRAY_NAME FUNC [RESULT_ARRAY_NAME]
ab::arr::filter() {
  local arr_name="$1" func="$2" result_name="${3:-${1}}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local result=() item
  for item in "${_arr[@]:-}"; do
    "${func}" "${item}" && result+=("${item}") || true
  done
  eval "${result_name}=(\"\${result[@]:-}\")"
}

# Map: transform each element with FUNC
# Usage: ab::arr::map ARRAY_NAME FUNC [RESULT_ARRAY_NAME]
ab::arr::map() {
  local arr_name="$1" func="$2" result_name="${3:-${1}}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local result=() item mapped
  for item in "${_arr[@]:-}"; do
    mapped="$("${func}" "${item}")"
    result+=("${mapped}")
  done
  eval "${result_name}=(\"\${result[@]:-}\")"
}

# Reduce: fold left with FUNC(accumulator, element)
# Usage: ab::arr::reduce ARRAY_NAME FUNC INITIAL
ab::arr::reduce() {
  local arr_name="$1" func="$2" acc="$3"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    acc="$("${func}" "${acc}" "${item}")"
  done
  printf '%s' "${acc}"
}

ab::arr::find() {
  local arr_name="$1" func="$2"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    if "${func}" "${item}"; then
      printf '%s' "${item}"
      return 0
    fi
  done
  return 1
}

ab::arr::every() {
  local arr_name="$1" func="$2"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    "${func}" "${item}" || return 1
  done
  return 0
}

ab::arr::some() {
  local arr_name="$1" func="$2"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    "${func}" "${item}" && return 0 || true
  done
  return 1
}

# ---------------------------------------------------------------------------
# Set operations
# ---------------------------------------------------------------------------

ab::arr::intersect() {
  local a_name="$1" b_name="$2" result_name="$3"
  eval "local _a=(\"\${${a_name}[@]:-}\")"
  eval "local _b=(\"\${${b_name}[@]:-}\")"
  local result=() item
  for item in "${_a[@]:-}"; do
    local b_item
    for b_item in "${_b[@]:-}"; do
      [[ "${item}" == "${b_item}" ]] && result+=("${item}") && break
    done
  done
  eval "${result_name}=(\"\${result[@]:-}\")"
}

ab::arr::union() {
  local a_name="$1" b_name="$2" result_name="$3"
  eval "local _merged=(\"\${${a_name}[@]:-}\" \"\${${b_name}[@]:-}\")"
  local result_name_tmp="${result_name}"
  eval "${result_name}=(\"\${_merged[@]:-}\")"
  ab::arr::unique "${result_name}"
}

ab::arr::diff() {
  local a_name="$1" b_name="$2" result_name="$3"
  eval "local _a=(\"\${${a_name}[@]:-}\")"
  eval "local _b=(\"\${${b_name}[@]:-}\")"
  local result=() item found
  for item in "${_a[@]:-}"; do
    found=0
    local b
    for b in "${_b[@]:-}"; do [[ "${item}" == "${b}" ]] && found=1 && break; done
    [[ "${found}" == "0" ]] && result+=("${item}")
  done
  eval "${result_name}=(\"\${result[@]:-}\")"
}

# ---------------------------------------------------------------------------
# Misc
# ---------------------------------------------------------------------------

ab::arr::chunk() {
  local arr_name="$1" size="$2"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local i
  for ((i = 0; i < ${#_arr[@]}; i += size)); do
    printf '%s\n' "${_arr[@]:$i:$size}" | tr '\n' ' '
    printf '\n'
  done
}

ab::arr::shuffle() {
  local arr_name="$1"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local i j tmp
  for ((i = ${#_arr[@]} - 1; i > 0; i--)); do
    j=$((RANDOM % (i + 1)))
    tmp="${_arr[$i]}"
    _arr[$i]="${_arr[$j]}"
    _arr[$j]="${tmp}"
  done
  eval "${arr_name}=(\"\${_arr[@]:-}\")"
}

ab::arr::random() {
  local arr_name="$1"
  eval "local _len=\${#${arr_name}[@]}"
  # shellcheck disable=SC2154
  eval "printf '%s' \"\${${arr_name}[$((RANDOM % _len))]}\""
}

ab::arr::zip() {
  local a_name="$1" b_name="$2"
  eval "local _a=(\"\${${a_name}[@]:-}\")"
  eval "local _b=(\"\${${b_name}[@]:-}\")"
  local min=$((${#_a[@]} < ${#_b[@]} ? ${#_a[@]} : ${#_b[@]}))
  local i
  for ((i = 0; i < min; i++)); do
    printf '%s %s\n' "${_a[$i]}" "${_b[$i]}"
  done
}
