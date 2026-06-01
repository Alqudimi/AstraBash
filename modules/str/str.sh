#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: str — String Processing
# =============================================================================
# All operations use parameter expansion and builtins by default.
# External tools (sed/awk) are used only when strictly necessary and clearly
# marked. Every function is Bash 4+ and Zsh 5+ compatible.
# =============================================================================

[[ -n "${_AB_MOD_STR_LOADED:-}" ]] && return 0
readonly _AB_MOD_STR_LOADED=1

# ---------------------------------------------------------------------------
# Whitespace trimming — pure parameter expansion (zero subprocesses)
# ---------------------------------------------------------------------------

ab::str::trim() {
  local str="$1"
  # extglob/extendedglob — single-pass O(n), zero subshells, zero regex calls
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    setopt local_options extendedglob 2>/dev/null
    str="${str##[[:space:]]#}"
    str="${str%%[[:space:]]#}"
  else
    shopt -s extglob 2>/dev/null
    str="${str##+([[:space:]])}"
    str="${str%%+([[:space:]])}"
  fi
  printf '%s' "${str}"
}

ab::str::ltrim() {
  local str="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    setopt local_options extendedglob 2>/dev/null
    str="${str##[[:space:]]#}"
  else
    shopt -s extglob 2>/dev/null
    str="${str##+([[:space:]])}"
  fi
  printf '%s' "${str}"
}

ab::str::rtrim() {
  local str="$1"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    setopt local_options extendedglob 2>/dev/null
    str="${str%%[[:space:]]#}"
  else
    shopt -s extglob 2>/dev/null
    str="${str%%+([[:space:]])}"
  fi
  printf '%s' "${str}"
}

# ---------------------------------------------------------------------------
# Case conversion — prefer builtins (Bash 4+), fall back for Zsh
# ---------------------------------------------------------------------------

ab::str::upper() {
  if [[ "${AB_SHELL}" == "bash" ]]; then
    printf '%s' "${1^^}"
  else
    # shellcheck disable=SC2296
    printf '%s' "${(U)1}"
  fi
}

ab::str::lower() {
  if [[ "${AB_SHELL}" == "bash" ]]; then
    printf '%s' "${1,,}"
  else
    # shellcheck disable=SC2296
    printf '%s' "${(L)1}"
  fi
}

ab::str::title() {
  local str="$1" result="" word
  local IFS=" "
  for word in ${str}; do
    if [[ "${AB_SHELL}" == "bash" ]]; then
      result+="${word^} "
    else
      # shellcheck disable=SC2296
      result+="${(C)word} "
    fi
  done
  printf '%s' "${result% }"
}

# ---------------------------------------------------------------------------
# Measurement
# ---------------------------------------------------------------------------

ab::str::len() {
  printf '%d' "${#1}"
}

ab::str::count() {
  local haystack="$1" needle="$2"
  local count=0 remainder="${haystack}"
  while [[ "${remainder}" == *"${needle}"* ]]; do
    remainder="${remainder#*${needle}}"
    count=$(( count + 1 ))
  done
  printf '%d' "${count}"
}

# ---------------------------------------------------------------------------
# Search and match
# ---------------------------------------------------------------------------

ab::str::contains() {
  [[ "$1" == *"$2"* ]]
}

ab::str::starts_with() {
  [[ "$1" == "$2"* ]]
}

ab::str::ends_with() {
  [[ "$1" == *"$2" ]]
}

ab::str::index_of() {
  local haystack="$1" needle="$2"
  local before="${haystack%%${needle}*}"
  if [[ "${before}" == "${haystack}" ]]; then
    printf '%d' -1
  else
    printf '%d' "${#before}"
  fi
}

# ---------------------------------------------------------------------------
# Transformation
# ---------------------------------------------------------------------------

ab::str::replace() {
  # Replace first occurrence
  local str="$1" from="$2" to="$3"
  printf '%s' "${str/${from}/${to}}"
}

ab::str::replace_all() {
  local str="$1" from="$2" to="$3"
  printf '%s' "${str//${from}/${to}}"
}

ab::str::reverse() {
  local str="$1" result="" i
  for (( i=${#str}-1; i>=0; i-- )); do
    result+="${str:$i:1}"
  done
  printf '%s' "${result}"
}

ab::str::substr() {
  local str="$1" start="$2" length="${3:-}"
  if [[ -n "${length}" ]]; then
    printf '%s' "${str:${start}:${length}}"
  else
    printf '%s' "${str:${start}}"
  fi
}

ab::str::slug() {
  local str
  str="$(ab::str::lower "$1")"
  str="${str//[^a-z0-9 -]/-}"
  str="${str//  / }"
  str="${str// /-}"
  str="${str//--/-}"
  str="${str#-}" str="${str%-}"
  printf '%s' "${str}"
}

ab::str::truncate() {
  local str="$1" max="${2:-80}" suffix="${3:-...}"
  if (( ${#str} <= max )); then
    printf '%s' "${str}"
  else
    printf '%s' "${str:0:$(( max - ${#suffix} ))}${suffix}"
  fi
}

ab::str::normalize_ws() {
  local str="$1"
  # Collapse multiple spaces to single space and trim
  str="$(ab::str::trim "${str}")"
  while [[ "${str}" == *"  "* ]]; do
    str="${str//  / }"
  done
  printf '%s' "${str}"
}

ab::str::indent() {
  local str="$1" level="${2:-1}" char="${3:-  }"
  local padding="" i
  for (( i=0; i<level; i++ )); do padding+="${char}"; done
  local result="" line
  while IFS= read -r line; do
    result+="${padding}${line}"$'\n'
  done <<< "${str}"
  printf '%s' "${result%$'\n'}"
}

ab::str::dedent() {
  local str="$1"
  # Find minimum indentation
  local min_indent=9999 line indent
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    indent="${line%%[! ]*}"
    (( ${#indent} < min_indent )) && min_indent="${#indent}"
  done <<< "${str}"
  local result=""
  while IFS= read -r line; do
    result+="${line:${min_indent}}"$'\n'
  done <<< "${str}"
  printf '%s' "${result%$'\n'}"
}

# ---------------------------------------------------------------------------
# Padding
# ---------------------------------------------------------------------------

ab::str::pad_left() {
  local str="$1" width="${2:-0}" char="${3:- }"
  local pad_len=$(( width - ${#str} ))
  (( pad_len <= 0 )) && { printf '%s' "${str}"; return; }
  local pad=""
  local i
  for (( i=0; i<pad_len; i++ )); do pad+="${char:0:1}"; done
  printf '%s' "${pad}${str}"
}

ab::str::pad_right() {
  local str="$1" width="${2:-0}" char="${3:- }"
  local pad_len=$(( width - ${#str} ))
  (( pad_len <= 0 )) && { printf '%s' "${str}"; return; }
  local pad=""
  local i
  for (( i=0; i<pad_len; i++ )); do pad+="${char:0:1}"; done
  printf '%s' "${str}${pad}"
}

ab::str::pad_center() {
  local str="$1" width="${2:-0}" char="${3:- }"
  local pad_total=$(( width - ${#str} ))
  (( pad_total <= 0 )) && { printf '%s' "${str}"; return; }
  local pad_left=$(( pad_total / 2 ))
  local pad_right=$(( pad_total - pad_left ))
  local lpad="" rpad="" i
  for (( i=0; i<pad_left;  i++ )); do lpad+="${char:0:1}"; done
  for (( i=0; i<pad_right; i++ )); do rpad+="${char:0:1}"; done
  printf '%s' "${lpad}${str}${rpad}"
}

ab::str::repeat() {
  local str="$1" count="${2:-1}"
  local result="" i
  for (( i=0; i<count; i++ )); do result+="${str}"; done
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# Split and join
# ---------------------------------------------------------------------------

# Split string by delimiter into an array (nameref output)
# Usage: ab::str::split INPUT DELIMITER RESULT_ARRAY_NAME
ab::str::split() {
  local input="$1" delim="$2" arr_name="$3"
  local IFS="${delim}"
  if [[ "${AB_SHELL}" == "bash" ]]; then
    declare -n _split_ref="${arr_name}" 2>/dev/null || eval "${arr_name}=()"
    read -ra _split_ref <<< "${input}"
  else
    # Zsh: use parameter expansion
    eval "${arr_name}=(\${(ps:\${delim}:)input})"
  fi
}

ab::str::join() {
  local delim="$1"; shift
  local result="" first=1
  local item
  for item in "$@"; do
    if [[ "${first}" == "1" ]]; then
      result="${item}"; first=0
    else
      result+="${delim}${item}"
    fi
  done
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ANSI / escape handling
# ---------------------------------------------------------------------------

ab::str::strip_ansi() {
  local str="$1"
  # Use sed as the primary path — most reliable for ANSI stripping
  local stripped
  stripped="$(printf '%s' "${str}" | sed $'s/\033\[[0-9;]*[mKHFABCDGJsuhl]//g' 2>/dev/null)"
  if [[ $? -eq 0 ]]; then
    printf '%s' "${stripped}"
    return 0
  fi
  # Pure-bash fallback using a variable for the ESC character (avoids $'\033' in [[ ]])
  local _esc
  printf -v _esc '\033'
  local _ansi_pat="${_esc}\\[[0-9;]*[mKHFABCDGJsuhl]"
  while [[ "${str}" =~ ${_ansi_pat} ]]; do
    str="${str//${BASH_REMATCH[0]}/}"
  done
  printf '%s' "${str}"
}

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

ab::str::is_empty() {
  [[ -z "$1" ]]
}

ab::str::is_numeric() {
  [[ "$1" =~ ^-?[0-9]+([.][0-9]+)?$ ]]
}

ab::str::is_alpha() {
  [[ "$1" =~ ^[a-zA-Z]+$ ]]
}

# ---------------------------------------------------------------------------
# Template engine — replaces {{VAR}} placeholders with env values
# Usage: ab::str::template "Hello {{NAME}}!" (reads $NAME from env)
# Or:    ab::str::template "Hello {{NAME}}!" NAME="World"
# ---------------------------------------------------------------------------
ab::str::template() {
  local tmpl="$1"; shift
  # Apply explicit key=value overrides
  local kv
  for kv in "$@"; do
    local k="${kv%%=*}" v="${kv#*=}"
    tmpl="${tmpl//\{\{${k}\}\}/${v}}"
  done
  # Then expand remaining {{VAR}} from environment
  local result="${tmpl}"
  local var_name
  while [[ "${result}" =~ \{\{([A-Za-z_][A-Za-z0-9_]*)\}\} ]]; do
    var_name="${BASH_REMATCH[1]}"
    local var_val="${!var_name:-}"
    result="${result//\{\{${var_name}\}\}/${var_val}}"
  done
  printf '%s' "${result}"
}
