#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: arr — Array Operations
# =============================================================================
# All operations use pure bash — no external tools needed.
# Functions operate on named arrays via eval — every array-name argument is
# gated to a strict shell identifier before any eval (see _ab_arr_gate).
# ---------------------------------------------------------------------------
# USAGE NOTE: Most functions take array NAMES (not values) for in-place ops.
#   ab::arr::push  MY_ARR "value"
#   ab::arr::sort  MY_ARR
# Functions returning values print to stdout.
# =============================================================================

[[ -n "${_AB_MOD_ARR_LOADED:-}" ]] && return 0
readonly _AB_MOD_ARR_LOADED=1

# ---------------------------------------------------------------------------
# Internal: strict shell-identifier gate for array-name arguments.
#
# Array names are interpolated into eval strings for both read and write
# access — a name containing $(...), backticks, quotes or brackets executes
# arbitrary code. Canary-confirmed 2026-12-15 on the read path:
#   ab::arr::first 'evil[$(touch canary)]'  → command substitution ran
# (same class as the schema field-name injection fixed in 2.3.10 and the
# queue::to_array gate in 2.3.6 — arr was the remaining unguarded module).
# Contract on rejection: loud WARN on stderr + rc=1, clean failure instead
# of a cryptic "bad substitution" abort that kills callers under set -e.
# ---------------------------------------------------------------------------
_ab_arr_gate() {
  local _n
  for _n in "$@"; do
    if [[ ! "${_n}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      printf '[arr] WARN: rejected unsafe array name: %s\n' "${_n}" >&2
      return 1
    fi
  done
  return 0
}

# Internal: integer gate for subscript arguments passed into eval strings
# (slice start/length, splice start/count). Non-integer input previously
# died as "bad substitution" under set -e.
_ab_arr_gate_int() {
  local _v="$1" _what="$2"
  if [[ ! "${_v}" =~ ^-?[0-9]+$ ]]; then
    printf '[arr] WARN: %s must be an integer, got: %s\n' "${_what}" "${_v}" >&2
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------

ab::arr::contains() {
  local arr_name="$1" value="$2"
  _ab_arr_gate "${arr_name}" || return 1
  # The VALUE is never interpolated into code: the old eval spliced `${value}`
  # straight into a [[ ]] expression inside the eval string. Elements are
  # extracted via a name-only eval and compared in plain bash, so both the
  # name and the value are pure data at comparison time.
  local _arr=() item
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  for item in "${_arr[@]:-}"; do
    [[ "${item}" == "${value}" ]] && return 0
  done
  return 1
}

ab::arr::index_of() {
  local arr_name="$1" value="$2" i=0
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${1}" || return 1
  eval "printf '%d' \"\${#${1}[@]}\""
}

ab::arr::first() {
  _ab_arr_gate "${1}" || return 1
  eval "printf '%s' \"\${${1}[0]}\""
}

ab::arr::last() {
  _ab_arr_gate "${1}" || return 1
  eval "local _n=\${#${1}[@]}; printf '%s' \"\${${1}[\$((_n-1))]}\""
}

# ---------------------------------------------------------------------------
# Mutation
# ---------------------------------------------------------------------------

ab::arr::push() {
  _ab_arr_gate "${1}" || return 1
  eval "${1}+=(\"\$2\")"
}

ab::arr::pop() {
  _ab_arr_gate "${1}" || return 1
  local _ab_pop_n
  eval "_ab_pop_n=\${#${1}[@]}"
  if ((_ab_pop_n > 0)); then
    _ab_pop_n=$((_ab_pop_n - 1))
    eval "unset '${1}[${_ab_pop_n}]'"
  fi
}

ab::arr::shift() {
  _ab_arr_gate "${1}" || return 1
  eval "${1}=(\"\${${1}[@]:1}\")"
}

ab::arr::unshift() {
  _ab_arr_gate "${1}" || return 1
  eval "${1}=(\"\$2\" \"\${${1}[@]:-}\")"
}

ab::arr::reverse() {
  local arr_name="$1"
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local reversed=() i
  for ((i = ${#_arr[@]} - 1; i >= 0; i--)); do
    reversed+=("${_arr[$i]}")
  done
  eval "${arr_name}=(\"\${reversed[@]:-}\")"
}

ab::arr::unique() {
  local arr_name="$1"
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  _ab_arr_gate_int "${start}" "slice start" || return 1
  # Negative length is impossible on bash arrays ("substring expression < 0").
  if [[ -n "${length}" ]]; then
    if [[ ! "${length}" =~ ^[0-9]+$ ]]; then
      printf '[arr] WARN: slice length must be a non-negative integer, got: %s\n' "${length}" >&2
      return 1
    fi
  fi
  if [[ -n "${length}" ]]; then
    # The space after the colon is REQUIRED for negative starts: without it
    # `[@]:-2` parses as the :- default operator and silently returns the
    # WHOLE array (canary 2026-12-15: slice WORK -2 gave all elements).
    eval "printf '%s\n' \"\${${arr_name}[@]: ${start}:${length}}\""
  else
    eval "printf '%s\n' \"\${${arr_name}[@]: ${start}}\""
  fi
}

ab::arr::splice() {
  local arr_name="$1" start="$2" delete_count="$3"
  _ab_arr_gate "${arr_name}" || return 1
  _ab_arr_gate_int "${start}" "splice start" || return 1
  _ab_arr_gate_int "${delete_count}" "splice delete_count" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _len=\${#${arr_name}[@]}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=() line
  # A single `read -ra` consumes ONE line — sorting (b a c) captured only
  # "a" and silently DROPPED the rest (found 2026-12-14; the old test
  # passed by checking the first element only). Collect every line.
  # Length check uses the ORIGINAL array: (${arr[@]:-}) on an empty array
  # yields one empty string, which would resurrect a phantom element.
  # _len IS assigned two lines above via eval (indirect array-size probe);
  # the static analyzer cannot see through eval, so the false positive is
  # silenced here with the rationale on record.
  # shellcheck disable=SC2154
  if (( _len > 0 )); then
    while IFS= read -r line; do
      sorted+=("${line}")
    done < <(printf '%s\n' "${_arr[@]}" | sort)
  fi
  # (${arr[@]:-}) on an empty source array yields one empty string;
  # keep a truly empty array empty instead of resurrecting a
  # phantom element.
  if (( _len == 0 )); then
    eval "${arr_name}=()"
  else
    eval "${arr_name}=(\"\${sorted[@]:-}\")"
  fi
}

ab::arr::sort_desc() {
  local arr_name="$1"
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _len=\${#${arr_name}[@]}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=() line
  # Same single-read data-loss fix as ab::arr::sort.
  if (( _len > 0 )); then
    while IFS= read -r line; do
      sorted+=("${line}")
    done < <(printf '%s\n' "${_arr[@]}" | sort -r)
  fi
  # (${arr[@]:-}) on an empty source array yields one empty string;
  # keep a truly empty array empty instead of resurrecting a
  # phantom element.
  if (( _len == 0 )); then
    eval "${arr_name}=()"
  else
    eval "${arr_name}=(\"\${sorted[@]:-}\")"
  fi
}

# Numeric sort. MODE: alpha (default) | num | numeric | rnum — not a
# key function; elements are compared as whole strings/numbers.
ab::arr::sort_by() {
  local arr_name="$1" mode="${2:-alpha}"
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _len=\${#${arr_name}[@]}"
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local sorted=() line
  case "${mode}" in
    num | numeric)
      if (( _len > 0 )); then
        while IFS= read -r line; do
          sorted+=("${line}")
        done < <(printf '%s\n' "${_arr[@]}" | sort -n)
      fi
      ;;
    rnum)
      if (( _len > 0 )); then
        while IFS= read -r line; do
          sorted+=("${line}")
        done < <(printf '%s\n' "${_arr[@]}" | sort -rn)
      fi
      ;;
    *)
      if (( _len > 0 )); then
        while IFS= read -r line; do
          sorted+=("${line}")
        done < <(printf '%s\n' "${_arr[@]}" | sort)
      fi
      ;;
  esac
  # (${arr[@]:-}) on an empty source array yields one empty string;
  # keep a truly empty array empty instead of resurrecting a
  # phantom element.
  if (( _len == 0 )); then
    eval "${arr_name}=()"
  else
    eval "${arr_name}=(\"\${sorted[@]:-}\")"
  fi
}

# ---------------------------------------------------------------------------
# Join / split
# ---------------------------------------------------------------------------

ab::arr::join() {
  local arr_name="$1" delim="${2:-,}"
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  local items=()
  # read -ra splits the line on IFS into real fields. The old
  # while-read loop produced ONE element per LINE — for single-line
  # input nothing was ever split ("x=1,y=2" stayed one element).
  IFS="${delim}" read -ra items <<<"${input}" || true
  if (( ${#items[@]} == 0 )); then
    eval "${arr_name}=()"
  else
    eval "${arr_name}=(\"\${items[@]}\")"
  fi
}

# ---------------------------------------------------------------------------
# Functional — filter, map, reduce
# ---------------------------------------------------------------------------

# Filter: keep elements for which FUNC returns 0
# Usage: ab::arr::filter ARRAY_NAME FUNC [RESULT_ARRAY_NAME]
ab::arr::filter() {
  local arr_name="$1" func="$2" result_name="${3:-${1}}"
  _ab_arr_gate "${arr_name}" "${result_name}" || return 1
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
  _ab_arr_gate "${arr_name}" "${result_name}" || return 1
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local result=() item mapped
  for item in "${_arr[@]:-}"; do
    # The callback may legitimately fail: its rc propagates as map's rc
    # WITHOUT aborting the caller under set -e, and the elements mapped
    # so far are still assigned (same contract as task::reduce, 2.3.6).
    # Without the explicit capture the outcome depended on the caller's
    # context: called inside `||`/`if`, bash suppressed set -e for the
    # whole function and the failure was silently tolerated; called as
    # a plain `x="$(map ...)"` it killed the caller. Deterministic now,
    # whatever the calling context.
    local _rc=0
    mapped="$("${func}" "${item}")" || _rc=$?
    result+=("${mapped}")
    if (( _rc != 0 )); then
      eval "${result_name}=(\"\${result[@]:-}\")"
      return "${_rc}"
    fi
  done
  eval "${result_name}=(\"\${result[@]:-}\")"
}

# Reduce: fold left with FUNC(accumulator, element)
# Usage: ab::arr::reduce ARRAY_NAME FUNC INITIAL
ab::arr::reduce() {
  local arr_name="$1" func="$2" acc="$3"
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    # Same contract as task::reduce (2.3.6): the callback's rc propagates
    # without aborting the caller under set -e, and the last accumulated
    # value is still printed.
    local _rc=0
    acc="$("${func}" "${acc}" "${item}")" || _rc=$?
    if (( _rc != 0 )); then
      printf '%s' "${acc}"
      return "${_rc}"
    fi
  done
  printf '%s' "${acc}"
}

ab::arr::find() {
  local arr_name="$1" func="$2"
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local item
  for item in "${_arr[@]:-}"; do
    "${func}" "${item}" || return 1
  done
  return 0
}

ab::arr::some() {
  local arr_name="$1" func="$2"
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${a_name}" "${b_name}" "${result_name}" || return 1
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
  _ab_arr_gate "${a_name}" "${b_name}" "${result_name}" || return 1
  eval "local _merged=(\"\${${a_name}[@]:-}\" \"\${${b_name}[@]:-}\")"
  local result_name_tmp="${result_name}"
  eval "${result_name}=(\"\${_merged[@]:-}\")"
  ab::arr::unique "${result_name}"
}

ab::arr::diff() {
  local a_name="$1" b_name="$2" result_name="$3"
  _ab_arr_gate "${a_name}" "${b_name}" "${result_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  # size=0 made `i += 0` loop forever; a non-integer size died with an
  # arithmetic error under set -e. Clean rc=1 contract (same shape as
  # ui::progress_bar total<=0 in 2.3.10).
  if [[ ! "${size}" =~ ^[0-9]+$ ]] || ((size <= 0)); then
    printf '[arr] WARN: chunk size must be a positive integer, got: %s\n' "${size}" >&2
    return 1
  fi
  eval "local _arr=(\"\${${arr_name}[@]:-}\")"
  local i
  for ((i = 0; i < ${#_arr[@]}; i += size)); do
    printf '%s\n' "${_arr[@]:$i:$size}" | tr '\n' ' '
    printf '\n'
  done
}

ab::arr::shuffle() {
  local arr_name="$1"
  _ab_arr_gate "${arr_name}" || return 1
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
  _ab_arr_gate "${arr_name}" || return 1
  eval "local _len=\${#${arr_name}[@]}"
  # An empty array made $((RANDOM % 0)) divide by zero and abort the
  # caller under set -e — fail clean instead.
  if (( _len == 0 )); then
    printf '[arr] WARN: ab::arr::random: array is empty\n' >&2
    return 1
  fi
  # shellcheck disable=SC2154
  eval "printf '%s' \"\${${arr_name}[$((RANDOM % _len))]}\""
}

ab::arr::zip() {
  local a_name="$1" b_name="$2"
  _ab_arr_gate "${a_name}" "${b_name}" || return 1
  eval "local _a=(\"\${${a_name}[@]:-}\")"
  eval "local _b=(\"\${${b_name}[@]:-}\")"
  local min=$((${#_a[@]} < ${#_b[@]} ? ${#_a[@]} : ${#_b[@]}))
  local i
  for ((i = 0; i < min; i++)); do
    printf '%s %s\n' "${_a[$i]}" "${_b[$i]}"
  done
}
