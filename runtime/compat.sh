#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Compat Layer
# =============================================================================
# Cross-shell portability shims for Bash 4+ and Zsh 5+.
# IMPORTANT: This file is excluded from shfmt (Zsh-syntax constructs).
#            Do NOT run shfmt on this file.
#
# Provides:
#   ab::compat::declare_assoc NAME           — portable associative array
#   ab::compat::declare_array  NAME           — portable indexed array
#   ab::compat::assoc_get      NAME KEY       — get value (stdout)
#   ab::compat::assoc_set      NAME KEY VAL   — set value
#   ab::compat::assoc_has      NAME KEY       — test existence (exit code)
#   ab::compat::assoc_keys     NAME           — print all keys (space-sep)
#   ab::compat::assoc_unset    NAME KEY       — remove one key
#   ab::compat::assoc_count    NAME [VAR]     — count keys; store in VAR (no fork)
#   ab::compat::function_exists NAME          — test function existence
#   ab::compat::hrtime_ms                     — current time in milliseconds
#   ab::compat::hrtime_ns                     — current time in nanoseconds
#   ab::compat::realpath       PATH           — portable realpath
#   ab::compat::stack_trace                   — print call stack
# =============================================================================

[[ -n "${_AB_COMPAT_LOADED:-}" ]] && return 0
readonly _AB_COMPAT_LOADED=1

# Memoized "is this name a declared associative array?" cache.
# Avoids a `declare -p` subshell fork on every hot-path assoc_* call:
# one fork per distinct array NAME per process, zero afterwards.
declare -gA _AB_COMPAT_IS_ASSOC=()

# ab::compat::_is_assoc NAME — exit 0 if NAME is a declared associative array.
ab::compat::_is_assoc() {
  local _arr="$1"
  local -n _ab_memo_ref="_AB_COMPAT_IS_ASSOC"
  local _cached="${_ab_memo_ref["${_arr}"]:-}"
  if [[ -z "${_cached}" ]]; then
    local _decl
    _decl="$(declare -p -- "${_arr}" 2>/dev/null)" || _decl=""
    if [[ "${_decl}" == declare\ -A\ * ]]; then
      _cached=1
    else
      _cached=0
    fi
    _ab_memo_ref["${_arr}"]="${_cached}"
  fi
  [[ "${_cached}" == "1" ]]
}

# ---------------------------------------------------------------------------
# Shell detection — sets AB_SHELL and AB_SHELL_VERSION (exported)
# ---------------------------------------------------------------------------
if [[ -n "${ZSH_VERSION:-}" ]]; then
  export AB_SHELL="zsh"
  export AB_SHELL_VERSION="${ZSH_VERSION}"
else
  export AB_SHELL="bash"
  export AB_SHELL_VERSION="${BASH_VERSION}"
fi

# ---------------------------------------------------------------------------
# ab::compat::declare_assoc NAME
#   Declare NAME as a global associative array (idempotent).
# ---------------------------------------------------------------------------
ab::compat::declare_assoc() {
  local _name="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # zsh: typeset -gA
    # shellcheck disable=SC2034
    typeset -gA "${_name}"
  else
    # bash 4+: declare -gA; fall back to declare -A if -g unsupported
    if declare -gA "${_name}" 2>/dev/null; then
      :
    else
      eval "declare -A ${_name}" 2>/dev/null || true
    fi
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::declare_array NAME
#   Declare NAME as a global indexed array (idempotent).
# ---------------------------------------------------------------------------
ab::compat::declare_array() {
  local _name="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -ga "${_name}"
  else
    if declare -ga "${_name}" 2>/dev/null; then
      :
    else
      eval "declare -a ${_name}" 2>/dev/null || true
    fi
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_get NAME KEY
#   Print the value for KEY in associative array NAME, or empty string.
#
#   SAFETY (bash): resolved via a nameref — NO eval. Keys are arbitrary data
#   (store keys, mutex names come from user scripts/files) and must never be
#   re-parsed as shell syntax. The eval fallback only runs for arrays that
#   are NOT declared as associative (historical edge) or shells < 4.3.
# ---------------------------------------------------------------------------
ab::compat::assoc_get() {
  local _arr="$1"
  local _key="$2"
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr}" &&
    local -n _ab_ref_get="${_arr}" 2>/dev/null; then
    printf '%s' "${_ab_ref_get["${_key}"]:-}"
    return 0
  fi
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # zsh: ${map[$key]}
    # shellcheck disable=SC2154
    eval "printf '%s' \"\${${_arr}[${_key}]}\""
  else
    eval "printf '%s' \"\${${_arr}[${_key}]:-}\""
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_set NAME KEY VALUE
#   Set KEY to VALUE in associative array NAME.
#   SAFETY (bash): nameref assignment — arbitrary keys/values are stored
#   literally, never re-parsed as shell syntax (no eval).
# ---------------------------------------------------------------------------
ab::compat::assoc_set() {
  local _arr="$1"
  local _key="$2"
  local _val="$3"
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr}" &&
    local -n _ab_ref_set="${_arr}" 2>/dev/null; then
    _ab_ref_set["${_key}"]="${_val}"
    return 0
  fi
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "${_arr}[${_key}]=\"\${_val}\""
  else
    eval "${_arr}[${_key}]=\"\${_val}\""
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_has NAME KEY
#   Return 0 if KEY exists in NAME, 1 otherwise.
# ---------------------------------------------------------------------------
ab::compat::assoc_has() {
  local _arr="$1"
  local _key="$2"
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr}" &&
    local -n _ab_ref_has="${_arr}" 2>/dev/null; then
    [[ -n "${_ab_ref_has["${_key}"]+x}" ]]
    return
  fi
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "(( \${+${_arr}[${_key}]} ))"
  else
    eval "[[ -v ${_arr}[${_key}] ]]" 2>/dev/null || \
      eval "[[ -n \"\${${_arr}[${_key}]+x}\" ]]"
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_unset NAME KEY
#   Remove KEY from associative array NAME.
# ---------------------------------------------------------------------------
ab::compat::assoc_unset() {
  local _arr="$1"
  local _key="$2"
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr}" &&
    local -n _ab_ref_unset="${_arr}" 2>/dev/null; then
    unset "_ab_ref_unset[${_key}]"
    return 0
  fi
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "unset \"${_arr}[${_key}]\""
  else
    eval "unset '${_arr}[${_key}]'"
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_keys NAME
#   Print all keys of associative array NAME, space-separated.
# ---------------------------------------------------------------------------
ab::compat::assoc_keys() {
  local _arr="$1"
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr}" &&
    local -n _ab_ref_keys="${_arr}" 2>/dev/null; then
    printf '%s ' "${!_ab_ref_keys[@]}"
    return 0
  fi
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "printf '%s ' \"\${(k)${_arr}[@]}\""
  else
    eval "printf '%s ' \"\${!${_arr}[@]}\""
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::assoc_count NAME [VAR]
#   Count keys in associative array NAME.
#   With VAR: stores count in VAR (zero subshells — hot-path safe).
#   Without VAR: prints count to stdout.
#
#   NOTE: guards against bash 4.x nounset trap — see memory assoc-count-nounset.md
# ---------------------------------------------------------------------------
ab::compat::assoc_count() {
  local _arr_name="$1"
  local _out_var="${2:-}"
  local _count=0
  # bash 4.x: ${#assoc[@]} fires "unbound variable" with set -u on empty arrays;
  # the expansion fails before || can rescue it — must disable nounset temporarily.
  local _nu=0
  [[ "${-}" == *u* ]] && _nu=1
  set +u
  if [[ "${AB_SHELL}" != "zsh" ]] && ab::compat::_is_assoc "${_arr_name}" &&
    local -n _ab_ref_count="${_arr_name}" 2>/dev/null; then
    _count="${#_ab_ref_count[@]}" 2>/dev/null || _count=0
  elif [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "_count=\${#${_arr_name}[@]}" 2>/dev/null || _count=0
  else
    eval "_count=\${#${_arr_name}[@]}" 2>/dev/null || _count=0
  fi
  (( _nu )) && set -u || true
  if [[ -n "${_out_var}" ]]; then
    eval "${_out_var}=${_count}"
  else
    printf '%d' "${_count}"
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::function_exists NAME
#   Return 0 if NAME is a declared shell function, 1 otherwise.
# ---------------------------------------------------------------------------
ab::compat::function_exists() {
  local _fn="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # zsh: functions[$fn] is non-empty if defined
    [[ -n "${functions[${_fn}]:-}" ]]
  else
    declare -f -- "${_fn}" > /dev/null 2>&1
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::hrtime_ms
#   Print current Unix time in milliseconds (integer).
#   Uses EPOCHREALTIME (bash 5+) for precision; falls back to date.
# ---------------------------------------------------------------------------
ab::compat::hrtime_ms() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # zsh: $EPOCHREALTIME is always available
    local _er="${EPOCHREALTIME}"
    printf '%d' "$(( ${_er/./} / 1000 ))"
  elif [[ -n "${EPOCHREALTIME:-}" ]]; then
    # bash 5+
    local _er="${EPOCHREALTIME}"
    printf '%d' "$(( ${_er/./} / 1000 ))"
  else
    # bash 4 fallback: use date
    date +%s%3N
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::hrtime_ns
#   Print current Unix time in nanoseconds (integer).
#   Precision: μs on bash 5+ (EPOCHREALTIME has 6 decimal places → × 1000),
#   ms granularity on bash 4 fallback.
# ---------------------------------------------------------------------------
ab::compat::hrtime_ns() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    local _er="${EPOCHREALTIME}"
    printf '%d' "$(( ${_er/./} * 1000 ))"
  elif [[ -n "${EPOCHREALTIME:-}" ]]; then
    # EPOCHREALTIME = sssssssss.uuuuuu  (6 decimal places = microseconds)
    # Multiply stripped integer by 1000 to get nanoseconds (μs precision)
    local _er="${EPOCHREALTIME}"
    printf '%d' "$(( ${_er/./} * 1000 ))"
  else
    # bash 4 fallback: ms granularity
    printf '%d' "$(( $(date +%s%3N) * 1000000 ))"
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::realpath PATH
#   Portable realpath — resolve symlinks and relative components.
# ---------------------------------------------------------------------------
ab::compat::realpath() {
  local _path="$1"
  if command -v realpath > /dev/null 2>&1; then
    realpath -- "${_path}"
  elif [[ "${AB_SHELL}" == "zsh" ]]; then
    echo "${_path:A}"
  else
    # Pure bash: resolve via cd/pwd
    if [[ -d "${_path}" ]]; then
      (cd "${_path}" && pwd -P)
    else
      local _dir _base
      _dir="$(cd "$(dirname "${_path}")" 2>/dev/null && pwd -P)" || return 1
      _base="$(basename "${_path}")"
      printf '%s/%s' "${_dir}" "${_base}"
    fi
  fi
}

# ---------------------------------------------------------------------------
# ab::compat::stack_trace
#   Print the current call stack to stderr (best-effort, shell-portable).
# ---------------------------------------------------------------------------
ab::compat::stack_trace() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    local _i
    printf '[stack trace]\n' >&2
    # shellcheck disable=SC2296,SC2154
    for _i in "${(k)funcstack[@]}"; do
      # shellcheck disable=SC2154
      printf '  [%d] %s  (%s:%d)\n' \
        "${_i}" "${funcstack[_i]}" "${funcfiletrace[_i]%:*}" "${funcfiletrace[_i]##*:}" >&2
    done
  else
    local _i
    printf '[stack trace]\n' >&2
    for (( _i = 1; _i < ${#FUNCNAME[@]}; _i++ )); do
      printf '  [%d] %s  (%s:%d)\n' \
        "${_i}" "${FUNCNAME[_i]}" "${BASH_SOURCE[_i]:-?}" "${BASH_LINENO[_i - 1]}" >&2
    done
  fi
}
