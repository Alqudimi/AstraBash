#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: path — Path Manipulation Utilities
# =============================================================================
# Pure-shell path operations with zero external dependencies.
# All functions treat paths as strings — they do NOT require the paths
# to exist on disk unless explicitly documented.
#
# Design notes:
#   - Portable between Linux and macOS (no GNU-specific flags assumed)
#   - No subshell spawning for simple operations
#   - Handles edge cases: trailing slashes, double slashes, . and ..
# =============================================================================

[[ -n "${_AB_MOD_PATH_LOADED:-}" ]] && return 0
readonly _AB_MOD_PATH_LOADED=1

# ---------------------------------------------------------------------------
# ab::path::join BASE COMPONENT [COMPONENT...]
# Join path components, collapsing redundant separators.
# ---------------------------------------------------------------------------
ab::path::join() {
  local result="$1"
  shift
  local part
  for part in "$@"; do
    [[ -z "${part}" ]] && continue # skip empty components
    if [[ "${part}" == /* ]]; then
      # Absolute component resets the path
      result="${part}"
    else
      result="${result%/}/${part}"
    fi
  done
  # Collapse double slashes
  while [[ "${result}" == *"//"* ]]; do
    result="${result//\/\//\/}"
  done
  # Remove trailing slash unless result is root
  [[ "${result}" != "/" ]] && result="${result%/}"
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::path::normalize PATH
# Resolve . and .. components and collapse multiple slashes.
# Does not require path to exist.
# ---------------------------------------------------------------------------
ab::path::normalize() {
  local path="$1"
  local is_abs=0
  [[ "${path}" == /* ]] && is_abs=1

  # Split on /
  local IFS='/'
  local parts=()
  local result=()
  read -ra parts <<<"${path}"

  local part
  for part in "${parts[@]}"; do
    case "${part}" in
      "" | ".") continue ;;
      "..")
        if [[ "${#result[@]}" -gt 0 ]]; then
          unset 'result[${#result[@]}-1]'
        fi
        ;;
      *)
        result+=("${part}")
        ;;
    esac
  done

  local joined
  joined="${result[*]+"${result[*]}"}"
  joined="${joined// //}"

  if [[ "${is_abs}" == "1" ]]; then
    printf '/%s' "${joined}"
  elif [[ -z "${joined}" ]]; then
    printf '.'
  else
    printf '%s' "${joined}"
  fi
}

# ---------------------------------------------------------------------------
# ab::path::dirname PATH
# Return the directory component of PATH (equivalent to dirname(1)).
# Pure shell — no subprocess.
# ---------------------------------------------------------------------------
ab::path::dirname() {
  local path="${1%/}" # strip trailing slash
  if [[ "${path}" != */* ]]; then
    # No slash: current dir
    printf '.'
    return
  fi
  local dir="${path%/*}"
  if [[ -z "${dir}" ]]; then
    printf '/'
  else
    printf '%s' "${dir}"
  fi
}

# ---------------------------------------------------------------------------
# ab::path::basename PATH [SUFFIX]
# Return the filename component of PATH, optionally stripping SUFFIX.
# Pure shell — no subprocess.
# ---------------------------------------------------------------------------
ab::path::basename() {
  local orig="$1" suffix="${2:-}"
  # Special case: root stays root
  if [[ "${orig}" == "/" ]]; then
    printf '/'
    return
  fi
  local path="${orig%/}"
  local base="${path##*/}"
  if [[ -n "${suffix}" && "${base}" == *"${suffix}" ]]; then
    base="${base%${suffix}}"
  fi
  printf '%s' "${base}"
}

# ---------------------------------------------------------------------------
# ab::path::extension PATH
# Return the file extension including the dot, e.g. ".sh", ".tar.gz".
# Returns empty string if no extension.
# ---------------------------------------------------------------------------
ab::path::extension() {
  local base
  base="$(ab::path::basename "$1")"
  # Handle double extensions like .tar.gz
  case "${base}" in
    *.tar.gz)
      printf '.tar.gz'
      return
      ;;
    *.tar.bz2)
      printf '.tar.bz2'
      return
      ;;
    *.tar.xz)
      printf '.tar.xz'
      return
      ;;
    *.tar.zst)
      printf '.tar.zst'
      return
      ;;
  esac
  if [[ "${base}" == *.* && "${base}" != .* ]]; then
    printf '%s' ".${base##*.}"
  fi
}

# ---------------------------------------------------------------------------
# ab::path::strip_extension PATH
# Return PATH with the last extension removed.
# ---------------------------------------------------------------------------
ab::path::strip_extension() {
  local path="$1"
  local base
  base="$(ab::path::basename "${path}")"
  local dir
  dir="$(ab::path::dirname "${path}")"
  # Handle double extensions
  case "${base}" in
    *.tar.gz | *.tar.bz2 | *.tar.xz | *.tar.zst)
      base="${base%%.*}"
      ;;
    *.*)
      base="${base%.*}"
      ;;
    *)
      printf '%s' "${path}"
      return
      ;;
  esac
  if [[ "${dir}" == "." ]]; then
    printf '%s' "${base}"
  else
    printf '%s/%s' "${dir}" "${base}"
  fi
}

# ---------------------------------------------------------------------------
# ab::path::with_extension PATH NEW_EXT
# Replace or add an extension to PATH.
# ---------------------------------------------------------------------------
ab::path::with_extension() {
  local path="$1" ext="$2"
  [[ "${ext}" != .* ]] && ext=".${ext}"
  local stripped
  stripped="$(ab::path::strip_extension "${path}")"
  printf '%s%s' "${stripped}" "${ext}"
}

# ---------------------------------------------------------------------------
# ab::path::exists PATH
# Returns 0 if path exists (file, dir, or symlink).
# ---------------------------------------------------------------------------
ab::path::exists() {
  [[ -e "$1" ]]
}

# ---------------------------------------------------------------------------
# ab::path::is_absolute PATH
# Returns 0 if PATH is absolute.
# ---------------------------------------------------------------------------
ab::path::is_absolute() {
  [[ "$1" == /* ]]
}

# ---------------------------------------------------------------------------
# ab::path::is_relative PATH
# Returns 0 if PATH is relative.
# ---------------------------------------------------------------------------
ab::path::is_relative() {
  [[ "$1" != /* ]]
}

# ---------------------------------------------------------------------------
# ab::path::expand PATH
# Expand leading ~ to $HOME and environment variables.
# ---------------------------------------------------------------------------
ab::path::expand() {
  local path="$1"
  # Expand tilde
  # shellcheck disable=SC2088
  if [[ "${path}" == "~/"* ]]; then
    path="${HOME}/${path:2}"
  elif [[ "${path}" == "~" ]]; then
    path="${HOME}"
  elif [[ "${path}" =~ ^~([^/]+)(/|$) ]]; then
    # ~username expansion
    local uname="${BASH_REMATCH[1]}" rest="${BASH_REMATCH[2]:-}"
    local udir
    udir="$(getent passwd "${uname}" 2>/dev/null | cut -d: -f6)" || udir=""
    if [[ -n "${udir}" ]]; then
      path="${udir}${rest}${path#~${uname}${rest}}"
    fi
  fi
  # Expand environment variables (${VAR} then $VAR forms)
  if command -v envsubst &>/dev/null; then
    path="$(printf '%s' "${path}" | envsubst)"
  else
    local vname vval search
    while [[ "${path}" =~ \$\{([A-Za-z_][A-Za-z0-9_]*)\} ]]; do
      vname="${BASH_REMATCH[1]}"
      vval="${!vname:-}"
      search="\${${vname}}"
      path="${path//${search}/${vval}}"
    done
    while [[ "${path}" =~ \$([A-Za-z_][A-Za-z0-9_]*) ]]; do
      vname="${BASH_REMATCH[1]}"
      vval="${!vname:-}"
      search="\$${vname}"
      path="${path//${search}/${vval}}"
    done
  fi
  printf '%s' "${path}"
}

# ---------------------------------------------------------------------------
# ab::path::resolve PATH [BASE]
# Resolve PATH to an absolute path relative to BASE (default: $PWD).
# Does NOT require path to exist (unlike realpath).
# ---------------------------------------------------------------------------
ab::path::resolve() {
  local path="$1" base="${2:-${PWD}}"
  if ab::path::is_absolute "${path}"; then
    ab::path::normalize "${path}"
  else
    ab::path::normalize "${base}/${path}"
  fi
}

# ---------------------------------------------------------------------------
# ab::path::relative FROM TO
# Compute the relative path from FROM to TO.
# Both must be absolute paths.
# ---------------------------------------------------------------------------
ab::path::relative() {
  local from to
  from="$(ab::path::normalize "$1")"
  to="$(ab::path::normalize "$2")"

  # Find common prefix at directory boundaries
  local IFS='/'
  local from_parts=() to_parts=()
  read -ra from_parts <<<"${from}"
  read -ra to_parts <<<"${to}"

  local common=0 i
  for ((i = 0; i < ${#from_parts[@]} && i < ${#to_parts[@]}; i++)); do
    if [[ "${from_parts[$i]}" == "${to_parts[$i]}" ]]; then
      common=$((common + 1))
    else
      break
    fi
  done

  local rel=""
  local up=$((${#from_parts[@]} - common))
  for ((i = 0; i < up; i++)); do
    rel="${rel:+${rel}/}.."
  done
  for ((i = common; i < ${#to_parts[@]}; i++)); do
    [[ -n "${to_parts[$i]}" ]] && rel="${rel:+${rel}/}${to_parts[$i]}"
  done

  printf '%s' "${rel:-.}"
}

# ---------------------------------------------------------------------------
# ab::path::common_prefix PATH1 PATH2 [PATH...]
# Return the longest common directory prefix shared by all paths.
# ---------------------------------------------------------------------------
ab::path::common_prefix() {
  local paths=("$@")
  [[ "${#paths[@]}" -eq 0 ]] && {
    printf ''
    return
  }
  [[ "${#paths[@]}" -eq 1 ]] && {
    printf '%s' "${paths[0]}"
    return
  }

  local prefix
  prefix="$(ab::path::normalize "${paths[0]}")"

  local p
  for p in "${paths[@]:1}"; do
    p="$(ab::path::normalize "${p}")"
    while [[ "${p}" != "${prefix}"* ]]; do
      prefix="$(ab::path::dirname "${prefix}")"
      [[ "${prefix}" == "/" || "${prefix}" == "." ]] && break
    done
  done
  printf '%s' "${prefix}"
}

# ---------------------------------------------------------------------------
# ab::path::is_subpath PARENT CHILD
# Returns 0 if CHILD is inside PARENT (or is equal).
# ---------------------------------------------------------------------------
ab::path::is_subpath() {
  local parent child
  parent="$(ab::path::normalize "$1")/"
  child="$(ab::path::normalize "$2")"
  [[ "${child}/" == "${parent}"* ]]
}

# ---------------------------------------------------------------------------
# ab::path::split PATH
# Print each component of PATH on a separate line.
# ---------------------------------------------------------------------------
ab::path::split() {
  local path
  path="$(ab::path::normalize "$1")"
  local IFS='/'
  local parts
  read -ra parts <<<"${path}"
  local p
  for p in "${parts[@]}"; do
    [[ -n "${p}" ]] && printf '%s\n' "${p}"
  done
  # Explicit rc=0: a trailing/double slash yields an empty last part, and
  # the trailing [[ ]] && printf made the whole function return 1 — killing
  # bare callers under set -e (scan_trailing_and 2026-12-15).
  return 0
}

# ---------------------------------------------------------------------------
# ab::path::depth PATH
# Return the number of directory levels in PATH.
# ---------------------------------------------------------------------------
ab::path::depth() {
  local path
  path="$(ab::path::normalize "$1")"
  path="${path#/}"
  path="${path%/}"
  [[ -z "${path}" ]] && {
    printf '0'
    return
  }
  local IFS='/'
  local parts
  read -ra parts <<<"${path}"
  printf '%d' "${#parts[@]}"
}

# ---------------------------------------------------------------------------
# ab::path::sanitize PATH [REPLACEMENT]
# Replace characters unsafe for filenames with REPLACEMENT (default: _).
# Keeps: alphanumeric, hyphens, underscores, dots, slashes.
# ---------------------------------------------------------------------------
ab::path::sanitize() {
  local path="$1" repl="${2:-_}"
  # shellcheck disable=SC2178
  local result="${path//[^A-Za-z0-9._\/-]/${repl}}"
  # Collapse repeated replacement chars
  # shellcheck disable=SC2128
  while [[ "${result}" == *"${repl}${repl}"* ]]; do
    # shellcheck disable=SC2178
    result="${result//${repl}${repl}/${repl}}"
  done
  # shellcheck disable=SC2128
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::path::temp [SUFFIX] [PREFIX]
# Create and print a temporary file path (but do NOT create the file).
# ---------------------------------------------------------------------------
ab::path::temp() {
  local suffix="${1:-}" prefix="${2:-ab_tmp}"
  local dir="${TMPDIR:-/tmp}"
  local rand
  rand="$(ab::compat::hrtime_ns 2>/dev/null | tail -c 8)" || rand="${RANDOM}"
  printf '%s/%s_%s%s' "${dir}" "${prefix}" "${rand}" "${suffix}"
}

# ---------------------------------------------------------------------------
# ab::path::temp_dir [PREFIX]
# Create a real temporary directory and print its path.
# ---------------------------------------------------------------------------
ab::path::temp_dir() {
  local prefix="${1:-ab_tmpdir}"
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/${prefix}_XXXXXX" 2>/dev/null)" || {
    dir="${TMPDIR:-/tmp}/${prefix}_$$"
    mkdir -p "${dir}"
  }
  printf '%s' "${dir}"
}
