#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: dotenv — .env File Loader & Manager
# =============================================================================
# Parses .env files (KEY=VALUE format) with:
#   - Comment stripping (# lines)
#   - Quoted value support (single/double quotes are stripped)
#   - \n and \t escapes inside double-quoted values
#   - Export to current shell environment
#   - Diff between two .env files
#   - Template substitution using .env values
#   - NO variable interpolation (values stay literal) — pipe through
#     ab::env::interpolate afterwards if needed
#
# Quick start:
#   ab::import dotenv
#   ab::dotenv::load ".env"           # export all vars to current shell
#   db="$(ab::dotenv::get ".env" "DATABASE_URL")"
#   ab::dotenv::set ".env" "PORT" "8080"
# =============================================================================

[[ -n "${_AB_MOD_DOTENV_LOADED:-}" ]] && return 0
readonly _AB_MOD_DOTENV_LOADED=1

# ---------------------------------------------------------------------------
# Internal: parse a .env file into an assoc array
# Usage: _ab_dotenv_parse FILE ARRAY_NAME
# ---------------------------------------------------------------------------
_ab_dotenv_parse() {
  local file="$1" arr_name="$2"
  ab::compat::declare_assoc "${arr_name}"

  local _nl _tb
  printf -v _nl '\n'
  printf -v _tb '\t'

  local line key value
  while IFS= read -r line || [[ -n "${line}" ]]; do
    # Skip comments and blank lines
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue

    # Strip inline comment (only outside quotes — simplified)
    # Handle export prefix
    line="${line#export }"
    line="${line#export }"

    # Must contain =
    [[ "${line}" != *=* ]] && continue

    key="${line%%=*}"
    value="${line#*=}"

    # Trim key whitespace
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"

    # Strip quotes from value
    if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
      value="${BASH_REMATCH[1]}"
      # Expand \n, \t in double-quoted values
      value="${value//\\n/${_nl}}"
      value="${value//\\t/${_tb}}"
    elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
      value="${BASH_REMATCH[1]}"
    else
      # Unquoted: strip inline comment
      value="${value%%  #*}"
      value="${value%"${value##*[! ]}"}"
    fi

    [[ -z "${key}" ]] && continue
    ab::compat::assoc_set "${arr_name}" "${key}" "${value}"
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::dotenv::load [FILE]
# Parse and EXPORT all variables in FILE into the current shell.
# FILE defaults to ".env" in the current directory.
# ---------------------------------------------------------------------------
ab::dotenv::load() {
  local file="${1:-.env}"

  if [[ ! -f "${file}" ]]; then
    printf '[dotenv] WARN: file not found: %s\n' "${file}" >&2
    return 1
  fi

  local _lnl _ltb
  printf -v _lnl '\n'
  printf -v _ltb '\t'

  local line key value
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue

    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"

    if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
      value="${BASH_REMATCH[1]}"
      value="${value//\\n/${_lnl}}"
      value="${value//\\t/${_ltb}}"
    elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
      value="${BASH_REMATCH[1]}"
    else
      value="${value%%  #*}"
      value="${value%"${value##*[! ]}"}"
    fi

    if [[ -n "${key}" ]]; then
      # Keys like SOME-KEY are invalid shell identifiers — export would
      # fail and abort the caller under set -e. Warn and skip instead.
      if ! export "${key}=${value}" 2>/dev/null; then
        printf '[dotenv] WARN: cannot export invalid identifier: %s\n' "${key}" >&2
      fi
    fi
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::dotenv::read FILE
# Parse FILE without exporting. Populates internal registry.
# Returns: sets _AB_DOTENV_LAST_NS to use with other functions.
# ---------------------------------------------------------------------------
ab::dotenv::read() {
  local file="$1"
  local ns="_ab_dotenv_${file//[^a-zA-Z0-9]/_}"

  if [[ ! -f "${file}" ]]; then
    printf '[dotenv] ERROR: file not found: %s\n' "${file}" >&2
    return 1
  fi

  _ab_dotenv_parse "${file}" "${ns}"
  _AB_DOTENV_LAST_NS="${ns}"
}

# ---------------------------------------------------------------------------
# ab::dotenv::get FILE KEY [DEFAULT]
# Get a specific key from a .env file without loading the whole environment.
# ---------------------------------------------------------------------------
ab::dotenv::get() {
  local file="$1" key="$2"
  local _has_default=0 default=""
  if [[ $# -ge 3 ]]; then
    _has_default=1
    default="${3}"
  fi

  if [[ ! -f "${file}" ]]; then
    printf '%s' "${default}"
    [[ "${_has_default}" -eq 1 ]] && return 0
    return 1
  fi

  local found=0 line lkey lvalue
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue

    lkey="${line%%=*}"
    lvalue="${line#*=}"
    lkey="${lkey%"${lkey##*[! ]}"}"
    lkey="${lkey#"${lkey%%[! ]*}"}"

    if [[ "${lkey}" == "${key}" ]]; then
      if [[ "${lvalue}" =~ ^\"(.*)\"$ ]]; then
        lvalue="${BASH_REMATCH[1]}"
      elif [[ "${lvalue}" =~ ^\'(.*)\'$ ]]; then
        lvalue="${BASH_REMATCH[1]}"
      else
        lvalue="${lvalue%%  #*}"
        lvalue="${lvalue%"${lvalue##*[! ]}"}"
      fi
      printf '%s' "${lvalue}"
      found=1
      break
    fi
  done <"${file}"

  if [[ "${found}" -eq 0 ]]; then
    printf '%s' "${default}"
    [[ "${_has_default}" -eq 1 ]] && return 0
    return 1
  fi
}

# ---------------------------------------------------------------------------
# ab::dotenv::set FILE KEY VALUE
# Add or update a key in the .env file.
# ---------------------------------------------------------------------------
ab::dotenv::set() {
  local file="$1" key="$2" value="$3"

  # Fail fast and cleanly: the per-line tmp redirect below needs a
  # writable directory — without this guard an unwritable dir aborted
  # the caller under set -e at the redirection itself.
  if [[ ! -w "$(dirname "${file}")" ]]; then
    printf '[dotenv] ERROR: directory not writable: %s\n' "$(dirname "${file}")" >&2
    return 1
  fi

  if [[ ! -f "${file}" ]]; then
    if ! touch "${file}" 2>/dev/null; then
      printf '[dotenv] ERROR: cannot create file: %s\n' "${file}" >&2
      return 1
    fi
  fi

  # Per-process tmp name (BASHPID) prevents collisions when two subshells of
  # the same shell write to the same file concurrently.
  local tmp_file="${file}.ab_tmp.${BASHPID:-${$}}"
  local found=0

  while IFS= read -r line || [[ -n "${line}" ]]; do
    local lkey="${line%%=*}"
    lkey="${lkey#export }"
    lkey="${lkey%"${lkey##*[! ]}"}"
    lkey="${lkey#"${lkey%%[! ]*}"}"

    if [[ "${lkey}" == "${key}" && "${line}" == *=* ]]; then
      printf '%s=%s\n' "${key}" "${value}"
      found=1
    else
      printf '%s\n' "${line}"
    fi
  done <"${file}" >"${tmp_file}"

  if [[ "${found}" -eq 0 ]]; then
    printf '%s=%s\n' "${key}" "${value}" >>"${tmp_file}"
  fi

  if ! mv "${tmp_file}" "${file}" 2>/dev/null; then
    rm -f "${tmp_file}" 2>/dev/null
    printf '[dotenv] ERROR: cannot write file: %s\n' "${file}" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# ab::dotenv::unset FILE KEY
# Remove a key from the .env file.
# ---------------------------------------------------------------------------
ab::dotenv::unset() {
  local file="$1" key="$2"
  [[ ! -f "${file}" ]] && return 0

  # Same writable-directory guard as set().
  if [[ ! -w "$(dirname "${file}")" ]]; then
    printf '[dotenv] ERROR: directory not writable: %s\n' "$(dirname "${file}")" >&2
    return 1
  fi

  local tmp_file="${file}.ab_tmp.${BASHPID:-${$}}"
  while IFS= read -r line || [[ -n "${line}" ]]; do
    local lkey="${line%%=*}"
    lkey="${lkey#export }"
    lkey="${lkey%"${lkey##*[! ]}"}"
    lkey="${lkey#"${lkey%%[! ]*}"}"
    [[ "${lkey}" == "${key}" && "${line}" == *=* ]] && continue
    printf '%s\n' "${line}"
  done <"${file}" >"${tmp_file}"
  if ! mv "${tmp_file}" "${file}" 2>/dev/null; then
    rm -f "${tmp_file}" 2>/dev/null
    printf '[dotenv] ERROR: cannot write file: %s\n' "${file}" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# ab::dotenv::has FILE KEY
# Returns 0 if KEY exists in FILE.
# ---------------------------------------------------------------------------
ab::dotenv::has() {
  local file="$1" key="$2"
  [[ ! -f "${file}" ]] && return 1
  local _rc=0
  ab::dotenv::get "${file}" "${key}" >/dev/null 2>&1 || _rc=$?
  [[ "${_rc}" -eq 0 ]]
}

# ---------------------------------------------------------------------------
# ab::dotenv::list FILE
# Print all KEY=VALUE pairs to stdout (one per line).
# ---------------------------------------------------------------------------
ab::dotenv::list() {
  local file="${1:-.env}"
  [[ ! -f "${file}" ]] && return 1

  local line
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" == *=* ]] && printf '%s\n' "${line}"
  done <"${file}"
  # Explicit rc=0: the trailing [[ ]] && printf made the loop (and this
  # function) return 1 whenever the LAST line had no '=' (stray garbage
  # line) — killing bare callers under set -e (scan_trailing_and 2026-12-15).
  return 0
}

# ---------------------------------------------------------------------------
# ab::dotenv::export_all FILE
# Export all KEY=VALUE from FILE into the current environment.
# Same as ab::dotenv::load but with explicit naming.
# ---------------------------------------------------------------------------
ab::dotenv::export_all() {
  ab::dotenv::load "$@"
}

# ---------------------------------------------------------------------------
# ab::dotenv::to_json FILE
# Output all variables as a flat JSON object.
# ---------------------------------------------------------------------------
ab::dotenv::to_json() {
  local file="${1:-.env}"
  [[ ! -f "${file}" ]] && {
    printf '{}\n'
    return 1
  }

  printf '{\n'
  local first=1 line key value
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue

    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"

    if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
      value="${BASH_REMATCH[1]}"
    elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
      value="${BASH_REMATCH[1]}"
    fi
    value="${value//\"/\\\"}"

    [[ -z "${key}" ]] && continue
    [[ "${first}" == "0" ]] && printf ',\n'
    first=0
    printf '  "%s": "%s"' "${key}" "${value}"
  done <"${file}"
  printf '\n}\n'
}

# ---------------------------------------------------------------------------
# ab::dotenv::validate FILE REQUIRED_KEY [REQUIRED_KEY ...]
# Check that all required keys exist and are non-empty.
# Returns 0 if valid, 1 with errors printed to stderr.
# ---------------------------------------------------------------------------
ab::dotenv::validate() {
  local file="$1"
  shift
  local errors=0 key

  for key in "$@"; do
    local val
    # get() returns 1 for a missing key (validate's core scenario!) —
    # without the rescue the assignment aborted the caller under set -e
    # instead of reporting the missing key.
    val="$(ab::dotenv::get "${file}" "${key}" 2>/dev/null || printf '')"
    if [[ -z "${val}" ]]; then
      printf '[dotenv] ERROR: required key missing or empty: %s\n' "${key}" >&2
      errors=$((errors + 1))
    fi
  done

  return $((errors > 0 ? 1 : 0))
}

# ---------------------------------------------------------------------------
# ab::dotenv::diff FILE_A FILE_B
# Show keys that differ between two .env files.
# ---------------------------------------------------------------------------
ab::dotenv::diff() {
  local file_a="$1" file_b="$2"

  if [[ ! -f "${file_a}" ]]; then
    printf '[dotenv] ERROR: file not found: %s\n' "${file_a}" >&2
    return 1
  fi
  if [[ ! -f "${file_b}" ]]; then
    printf '[dotenv] ERROR: file not found: %s\n' "${file_b}" >&2
    return 1
  fi

  printf '\n\033[1;36m── .env diff: %s ↔ %s ──\033[0m\n' "${file_a}" "${file_b}"

  # Collect all keys from both files
  local -A keys_a=() keys_b=()
  local line key value

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue
    key="${line%%=*}"
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"
    [[ -n "${key}" ]] && keys_a["${key}"]="$(ab::dotenv::get "${file_a}" "${key}" 2>/dev/null || printf '')"
  done <"${file_a}" 2>/dev/null

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue
    key="${line%%=*}"
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"
    [[ -n "${key}" ]] && keys_b["${key}"]="$(ab::dotenv::get "${file_b}" "${key}" 2>/dev/null || printf '')"
  done <"${file_b}" 2>/dev/null

  local found_diff=0
  for key in "${!keys_a[@]}"; do
    local va="${keys_a[${key}]}" vb="${keys_b[${key}]:-}"
    if [[ "${va}" != "${vb}" ]]; then
      printf '\033[0;31m- %s=%s\033[0m\n' "${key}" "${va}"
      printf '\033[0;32m+ %s=%s\033[0m\n' "${key}" "${vb:-<missing>}"
      found_diff=1
    fi
  done
  for key in "${!keys_b[@]}"; do
    if [[ -z "${keys_a[${key}]:-}" ]]; then
      printf '\033[0;32m+ %s=%s\033[0m\n' "${key}" "${keys_b[${key}]}"
      found_diff=1
    fi
  done

  if [[ "${found_diff}" -eq 0 ]]; then
    printf '  (no differences)\n'
  fi
  printf '\n'
}

# ---------------------------------------------------------------------------
# ab::dotenv::template FILE TEMPLATE_STRING
# Substitute ${VAR} placeholders in TEMPLATE_STRING with values from FILE.
# ---------------------------------------------------------------------------
ab::dotenv::template() {
  local file="$1" template="$2"
  local result="${template}"
  local line key value

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[! ]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    line="${line#export }"
    [[ "${line}" != *=* ]] && continue

    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[! ]}"}"
    key="${key#"${key%%[! ]*}"}"

    if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
      value="${BASH_REMATCH[1]}"
    elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
      value="${BASH_REMATCH[1]}"
    fi

    [[ -z "${key}" ]] && continue
    result="${result//\$\{${key}\}/${value}}"
    result="${result//\$${key}/${value}}"
  done <"${file}"

  printf '%s' "${result}"
}
