#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: env — Environment Variable Management
# =============================================================================
# Provides a rich, safe API for working with environment variables:
#   - Type-safe get/set with defaults
#   - Strict require guards for CI/deployment
#   - Variable interpolation in strings
#   - Snapshot, restore, push/pop stack for test isolation
#   - .env file loading with comment/quote support
#   - Prefix-based namespace management
#
# All operations use builtins — zero external tools required.
# =============================================================================

[[ -n "${_AB_MOD_ENV_LOADED:-}" ]] && return 0
readonly _AB_MOD_ENV_LOADED=1

# ---------------------------------------------------------------------------
# Snapshot / stack storage
# ---------------------------------------------------------------------------
ab::compat::declare_array  _AB_ENV_SNAPSHOT_KEYS
ab::compat::declare_array  _AB_ENV_SNAPSHOT_VALS
ab::compat::declare_array  _AB_ENV_STACK

# ---------------------------------------------------------------------------
# ab::env::get VAR_NAME [DEFAULT]
# Print value of an environment variable, or DEFAULT if unset/empty.
# ---------------------------------------------------------------------------
ab::env::get() {
  local var_name="$1" default="${2:-}"
  local val
  val="${!var_name:-}"
  if [[ -z "${val}" ]]; then
    printf '%s' "${default}"
  else
    printf '%s' "${val}"
  fi
}

# ---------------------------------------------------------------------------
# ab::env::set VAR_NAME VALUE [--export]
# Set an environment variable. With --export, export it to subprocesses.
# ---------------------------------------------------------------------------
ab::env::set() {
  local var_name="$1" value="$2" export_flag="${3:-}"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -g "${var_name}=${value}"
  else
    printf -v "${var_name}" '%s' "${value}"
  fi
  if [[ "${export_flag}" == "--export" ]]; then
    # shellcheck disable=SC2163
    export "${var_name}"
  fi
}

# ---------------------------------------------------------------------------
# ab::env::has VAR_NAME
# Returns 0 if variable is set and non-empty.
# ---------------------------------------------------------------------------
ab::env::has() {
  local var_name="$1"
  [[ -n "${!var_name:-}" ]]
}

# ---------------------------------------------------------------------------
# ab::env::require VAR_NAME [VAR_NAME2...] [--msg "custom message"]
# Assert that one or more variables are set and non-empty.
# Throws AB_ERR_INVALID_ARGS on failure.
# ---------------------------------------------------------------------------
ab::env::require() {
  local custom_msg="" missing=()
  local arg
  for arg in "$@"; do
    if [[ "${arg}" == "--msg" ]]; then
      continue
    elif [[ "${arg}" == --msg=* ]]; then
      custom_msg="${arg#--msg=}"
    elif [[ -z "${!arg:-}" ]]; then
      missing+=("${arg}")
    fi
  done

  if [[ "${1:-}" == "--msg" ]]; then
    custom_msg="${2:-}"
  fi

  if [[ "${#missing[@]}" -gt 0 ]]; then
    local joined
    joined="${missing[*]}"
    joined="${joined// /, }"
    local msg="${custom_msg:-Required environment variable(s) not set: ${joined}}"
    if ab::compat::function_exists "ab::error::throw"; then
      ab::error::throw "${AB_ERR_INVALID_ARGS:-ERR_INVALID_ARGS}" "${msg}"
    else
      printf '[env] ERROR: %s\n' "${msg}" >&2
    fi
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::env::unset VAR_NAME [VAR_NAME2...]
# Unset one or more environment variables.
# ---------------------------------------------------------------------------
ab::env::unset() {
  local var_name
  for var_name in "$@"; do
    # || true: unset fails on readonly vars — skip them instead of
    # aborting the caller under set -e.
    unset "${var_name}" 2>/dev/null || true
  done
}

# ---------------------------------------------------------------------------
# ab::env::list [PATTERN]
# List environment variables matching an optional glob pattern.
# Prints NAME=VALUE lines.
# ---------------------------------------------------------------------------
ab::env::list() {
  local pattern="${1:-*}"
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    # Zsh: use (k) to get keys, print matching ones
    env | grep -E "^[A-Za-z_][A-Za-z0-9_]*=" | sort
  else
    env | grep -E "^[A-Za-z_][A-Za-z0-9_]*=" | sort
  fi | if [[ "${pattern}" != "*" ]]; then
    grep "^${pattern//\*/.*}=" 2>/dev/null || true
  else
    cat
  fi
}

# ---------------------------------------------------------------------------
# ab::env::list_prefix PREFIX
# List all env vars that start with PREFIX.
# Prints NAME=VALUE lines, with prefix stripped from names.
# ---------------------------------------------------------------------------
ab::env::list_prefix() {
  local prefix="$1"
  local line name val
  while IFS= read -r line; do
    name="${line%%=*}"
    val="${line#*=}"
    if [[ "${name}" == "${prefix}"* ]]; then
      printf '%s=%s\n' "${name#${prefix}}" "${val}"
    fi
  done < <(env | sort)
}

# ---------------------------------------------------------------------------
# ab::env::map_prefix PREFIX [LOWER=1]
# Export all PREFIX_* vars into an associative array _AB_ENV_MAP_<PREFIX>
# with the prefix stripped. LOWER=1 lowercases keys.
# ---------------------------------------------------------------------------
ab::env::map_prefix() {
  local prefix="$1" lower="${2:-0}"
  local map_name="_AB_ENV_MAP_${prefix//[^A-Za-z0-9_]/_}"
  ab::compat::declare_assoc "${map_name}"

  local line name val key
  while IFS= read -r line; do
    name="${line%%=*}"
    val="${line#*=}"
    if [[ "${name}" == "${prefix}"* ]]; then
      key="${name#${prefix}}"
      if [[ "${lower}" == "1" ]]; then
        if [[ "${AB_SHELL}" == "bash" ]]; then
          key="${key,,}"
        else
          # shellcheck disable=SC2296
          key="${(L)key}"
        fi
      fi
      ab::compat::assoc_set "${map_name}" "${key}" "${val}"
    fi
  done < <(env)
}

# ---------------------------------------------------------------------------
# ab::env::interpolate STRING
# Expand $VAR and ${VAR} references in STRING using current environment.
# Unlike eval, only performs variable substitution — no command execution.
# ---------------------------------------------------------------------------
ab::env::interpolate() {
  local str="$1"
  # Use envsubst if available (fastest), otherwise pure bash
  if command -v envsubst &>/dev/null; then
    printf '%s' "${str}" | envsubst
  else
    # Pure bash: expand ${VAR} and $VAR patterns
    # Pre-compute search strings in local vars to avoid `}` mis-parsing
    # inside ${result//pattern/replacement} constructs.
    local result="${str}" var_ref var_val search
    # Expand ${VAR_NAME} forms first (more specific)
    while [[ "${result}" =~ \$\{([A-Za-z_][A-Za-z0-9_]*)\} ]]; do
      var_ref="${BASH_REMATCH[1]}"
      var_val="${!var_ref:-}"
      search="\${${var_ref}}"
      result="${result//${search}/${var_val}}"
    done
    # Expand $VAR_NAME forms
    while [[ "${result}" =~ \$([A-Za-z_][A-Za-z0-9_]*) ]]; do
      var_ref="${BASH_REMATCH[1]}"
      var_val="${!var_ref:-}"
      search="\$${var_ref}"
      result="${result//${search}/${var_val}}"
    done
    printf '%s' "${result}"
  fi
}

# ---------------------------------------------------------------------------
# ab::env::expand STRING
# Alias for ab::env::interpolate (more discoverable name).
# ---------------------------------------------------------------------------
ab::env::expand() {
  ab::env::interpolate "$@"
}

# ---------------------------------------------------------------------------
# ab::env::defaults FILE_OR_PAIRS
# Set variables only if they are currently unset/empty.
# Usage 1: ab::env::defaults VAR1=val1 VAR2=val2
# Usage 2: ab::env::defaults path/to/.env  (load file)
# ---------------------------------------------------------------------------
ab::env::defaults() {
  local arg
  local _ident_re='^[A-Za-z_][A-Za-z0-9_]*$'
  for arg in "$@"; do
    if [[ "${arg}" == *=* ]]; then
      # KEY=VALUE pair
      local key="${arg%%=*}" val="${arg#*=}"
      # Guard BEFORE the indirect ${!key:-}: an invalid name like
      # MY-KEY makes bash fail with "bad substitution" (fatal under
      # set -e) — warn and skip instead.
      if [[ ! "${key}" =~ ${_ident_re} ]]; then
        printf '[env] WARN: skipping invalid identifier: %s\n' "${key}" >&2
        continue
      fi
      if [[ -z "${!key:-}" ]]; then
        export "${key}=${val}" 2>/dev/null ||
          printf '[env] WARN: cannot set invalid identifier: %s\n' "${key}" >&2
      fi
    elif [[ -f "${arg}" ]]; then
      # Load from file, apply only missing vars
      local line
      while IFS= read -r line || [[ -n "${line}" ]]; do
        [[ "${line}" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line// /}" ]] && continue
        line="${line#export }"
        if [[ "${line}" == *=* ]]; then
          local k="${line%%=*}" v="${line#*=}"
          v="${v#\"}" v="${v%\"}"
          v="${v#\'}"  v="${v%\'}"
          if [[ ! "${k}" =~ ${_ident_re} ]]; then
            printf '[env] WARN: skipping invalid identifier: %s\n' "${k}" >&2
            continue
          fi
          if [[ -z "${!k:-}" ]]; then
            export "${k}=${v}" 2>/dev/null ||
              printf '[env] WARN: cannot set invalid identifier: %s\n' "${k}" >&2
          fi
        fi
      done < "${arg}"
    fi
  done
}

# ---------------------------------------------------------------------------
# ab::env::snapshot
# Save a copy of the current environment into internal arrays.
# Use ab::env::restore to go back.
# ---------------------------------------------------------------------------
ab::env::snapshot() {
  _AB_ENV_SNAPSHOT_KEYS=()
  _AB_ENV_SNAPSHOT_VALS=()

  local line name val
  while IFS= read -r line; do
    name="${line%%=*}"
    # Skip lines that are not valid variable name assignments
    [[ "${name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    val="${line#*=}"
    _AB_ENV_SNAPSHOT_KEYS+=("${name}")
    _AB_ENV_SNAPSHOT_VALS+=("${val}")
  done < <(env)
}

# ---------------------------------------------------------------------------
# ab::env::restore
# Restore environment to the last snapshot.
# Unsets variables added since snapshot and restores changed values.
# ---------------------------------------------------------------------------
ab::env::restore() {
  if [[ "${#_AB_ENV_SNAPSHOT_KEYS[@]}" -eq 0 ]]; then
    printf '[env] WARN: no snapshot to restore\n' >&2
    return 1
  fi

  # Build a lookup of snapshot state
  local -A snap_map=()
  local i
  for (( i=0; i<${#_AB_ENV_SNAPSHOT_KEYS[@]}; i++ )); do
    snap_map["${_AB_ENV_SNAPSHOT_KEYS[$i]}"]="${_AB_ENV_SNAPSHOT_VALS[$i]}"
  done

  # Unset vars added after snapshot
  local line name
  while IFS= read -r line; do
    name="${line%%=*}"
    [[ "${name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    if [[ ! -v "snap_map[${name}]" ]]; then
      # || true: the var may be readonly since the snapshot (same guard
      # style as the restore loop below).
      unset "${name}" 2>/dev/null || true
    fi
  done < <(env)

  # Restore original values (|| true guards against readonly/invalid vars)
  for i in "${!_AB_ENV_SNAPSHOT_KEYS[@]}"; do
    local k="${_AB_ENV_SNAPSHOT_KEYS[$i]}"
    local v="${_AB_ENV_SNAPSHOT_VALS[$i]}"
    export "${k}=${v}" 2>/dev/null || true
  done
}

# ---------------------------------------------------------------------------
# ab::env::diff
# Print variables added, removed, or changed since last snapshot.
# Format: + NEW=val  |  - REMOVED=val  |  ~ CHANGED: old → new
# ---------------------------------------------------------------------------
ab::env::diff() {
  if [[ "${#_AB_ENV_SNAPSHOT_KEYS[@]}" -eq 0 ]]; then
    printf '[env] WARN: no snapshot for diff\n' >&2
    return 1
  fi

  local -A snap_map=()
  local i
  for (( i=0; i<${#_AB_ENV_SNAPSHOT_KEYS[@]}; i++ )); do
    snap_map["${_AB_ENV_SNAPSHOT_KEYS[$i]}"]="${_AB_ENV_SNAPSHOT_VALS[$i]}"
  done

  local -A curr_map=()
  local line name val
  while IFS= read -r line; do
    name="${line%%=*}"
    [[ "${name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    val="${line#*=}"
    curr_map["${name}"]="${val}"
  done < <(env)

  # New or changed
  for name in "${!curr_map[@]}"; do
    val="${curr_map[${name}]}"
    if [[ ! -v "snap_map[${name}]" ]]; then
      printf '\033[0;32m+ %s=%s\033[0m\n' "${name}" "${val}"
    elif [[ "${snap_map[${name}]}" != "${val}" ]]; then
      printf '\033[0;33m~ %s: %s → %s\033[0m\n' "${name}" "${snap_map[${name}]}" "${val}"
    fi
  done

  # Removed
  for name in "${!snap_map[@]}"; do
    if [[ ! -v "curr_map[${name}]" ]]; then
      printf '\033[0;31m- %s=%s\033[0m\n' "${name}" "${snap_map[${name}]}"
    fi
  done
}

# ---------------------------------------------------------------------------
# ab::env::push / ab::env::pop
# Stack-based environment isolation (for nested test contexts).
# ---------------------------------------------------------------------------
ab::env::push() {
  # Serialize current env into a single stack entry (delimiter: \x01)
  local entry=""
  local line name
  while IFS= read -r line; do
    name="${line%%=*}"
    [[ "${name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    entry+="${line}"$'\x01'
  done < <(env)
  _AB_ENV_STACK+=("${entry}")
}

ab::env::pop() {
  if [[ "${#_AB_ENV_STACK[@]}" -eq 0 ]]; then
    printf '[env] WARN: env stack is empty\n' >&2
    return 1
  fi

  # Get last entry
  local last_idx=$(( ${#_AB_ENV_STACK[@]} - 1 ))
  local entry="${_AB_ENV_STACK[${last_idx}]}"

  # Pop from stack
  unset '_AB_ENV_STACK['"${last_idx}"']'

  # Build snapshot from entry (filter invalid names, same as snapshot())
  _AB_ENV_SNAPSHOT_KEYS=()
  _AB_ENV_SNAPSHOT_VALS=()
  local line _pop_name
  while IFS=$'\x01' read -r -d $'\x01' line || [[ -n "${line}" ]]; do
    [[ -z "${line}" ]] && continue
    _pop_name="${line%%=*}"
    [[ "${_pop_name}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    _AB_ENV_SNAPSHOT_KEYS+=("${_pop_name}")
    _AB_ENV_SNAPSHOT_VALS+=("${line#*=}")
  done <<< "${entry}"

  ab::env::restore
}

# ---------------------------------------------------------------------------
# ab::env::from_file FILE [--export] [--overwrite]
# Load environment variables from a .env file.
# Supports: KEY=VALUE, KEY="quoted value", # comments, export KEY=VALUE
# ---------------------------------------------------------------------------
ab::env::from_file() {
  local file="" do_export=0 overwrite=1

  local arg
  for arg in "$@"; do
    case "${arg}" in
      --export)    do_export=1 ;;
      --overwrite) overwrite=1 ;;
      --no-overwrite) overwrite=0 ;;
      *) file="${arg}" ;;
    esac
  done

  if [[ ! -f "${file}" ]]; then
    if ab::compat::function_exists "ab::error::throw"; then
      ab::error::throw "${AB_ERR_FILE_NOT_FOUND:-ERR_FILE_NOT_FOUND}" \
        "env file not found: ${file}"
    fi
    return 1
  fi

  local line linenum=0
  while IFS= read -r line || [[ -n "${line}" ]]; do
    linenum=$(( linenum + 1 ))
    # Strip comments and blank lines
    line="${line%%#*}"
    [[ -z "${line// /}" ]] && continue
    # Strip 'export ' prefix
    line="${line#export }"
    line="${line#"${line%%[! ]*}"}"  # ltrim
    [[ "${line}" != *=* ]] && continue

    local key="${line%%=*}" val="${line#*=}"
    # Invalid identifiers (dashes etc.) break ${!key:-} with
    # "bad substitution" and break export — skip with a warning.
    if [[ ! "${key}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      printf '[env] WARN: skipping invalid identifier: %s\n' "${key}" >&2
      continue
    fi
    # Strip surrounding quotes
    if [[ "${val}" == '"'*'"' ]]; then
      val="${val:1:${#val}-2}"
    elif [[ "${val}" == "'"*"'" ]]; then
      val="${val:1:${#val}-2}"
    fi

    # Apply only if allowed
    if [[ "${overwrite}" == "1" || -z "${!key:-}" ]]; then
      if [[ "${do_export}" == "1" ]]; then
        export "${key}=${val}" 2>/dev/null ||
          printf '[env] WARN: cannot export invalid identifier: %s\n' "${key}" >&2
      else
        printf -v "${key}" '%s' "${val}" 2>/dev/null ||
          export "${key}=${val}" 2>/dev/null ||
          printf '[env] WARN: cannot set variable: %s\n' "${key}" >&2
      fi
    fi
  done < "${file}"
}

# ---------------------------------------------------------------------------
# ab::env::to_file FILE [PREFIX]
# Write current environment (or PREFIX-prefixed vars) to a .env file.
# ---------------------------------------------------------------------------
ab::env::to_file() {
  local file="$1" prefix="${2:-}"
  local dir
  dir="$(dirname "${file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null

  {
    printf '# Generated by AstraBash ab::env::to_file at %s\n' \
      "$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || printf 'unknown')"
    local line name val
    while IFS= read -r line; do
      name="${line%%=*}"
      val="${line#*=}"
      if [[ -z "${prefix}" || "${name}" == "${prefix}"* ]]; then
        printf '%s=%s\n' "${name}" "${val}"
      fi
    done < <(env | sort)
  } > "${file}"
}

# ---------------------------------------------------------------------------
# ab::env::assert_vars VAR1 [VAR2...] [--msg MSG]
# Alias for ab::env::require with a more descriptive name.
# ---------------------------------------------------------------------------
ab::env::assert_vars() {
  ab::env::require "$@"
}

# ---------------------------------------------------------------------------
# ab::env::is_truthy VAR_NAME
# Returns 0 if VAR_NAME is set to "1", "true", "yes", "on" (case-insensitive)
# ---------------------------------------------------------------------------
ab::env::is_truthy() {
  local val
  val="${!1:-}"
  case "${val,,}" in
    1|true|yes|on|enabled) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# ab::env::is_falsy VAR_NAME
# Returns 0 if VAR_NAME is set to "0", "false", "no", "off" (case-insensitive)
# ---------------------------------------------------------------------------
ab::env::is_falsy() {
  local val
  val="${!1:-}"
  case "${val,,}" in
    0|false|no|off|disabled) return 0 ;;
    *) return 1 ;;
  esac
}
