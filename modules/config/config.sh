#!/usr/bin/env bash
# =============================================================================
# AstraBash — config module
# =============================================================================
# Configuration file parsing and management.
# Supports: .env (KEY=VALUE), .ini ([section] key=value), flat key=value
#
# Storage model:
#   All key/value pairs are kept in the associative array _AB_CONFIG_DATA.
#   Keys are stored as  "SECTION${_AB_CFG_SEP}KEY"  where SECTION is
#   "_" for flat / .env files.  The separator (_AB_CFG_SEP) is chosen as
#   a character that is extremely unlikely to appear in real key names.
# =============================================================================

[[ -n "${_AB_MODULE_CONFIG_LOADED:-}" ]] && return 0
readonly _AB_MODULE_CONFIG_LOADED=1

declare -gA _AB_CONFIG_DATA=()
readonly _AB_CFG_SEP=$'\x1F' # ASCII unit-separator
readonly _AB_CFG_DEFAULT_SECTION="_"

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

_ab_config_key() {
  local section="${1}" key="${2}"
  printf '%s%s%s' "${section}" "${_AB_CFG_SEP}" "${key}"
}

_ab_config_unquote() {
  local val="$1"
  if [[ "${val}" =~ ^\"(.*)\"$ ]]; then
    val="${BASH_REMATCH[1]}"
    val="${val//\\\"/\"}"
    val="${val//\\n/$'\n'}"
    val="${val//\\t/$'\t'}"
  elif [[ "${val}" =~ ^\'(.*)\'$ ]]; then
    val="${BASH_REMATCH[1]}"
  fi
  printf '%s' "${val}"
}

# ---------------------------------------------------------------------------
# Internal: strip a trailing inline comment from a captured value.
#   $1 = raw value as captured after '='
#   $2 = comment starter characters ("#;" for INI, "#" for .env)
# Result is returned via the global _AB_CFG_STRIP_RESULT — fork-free by
# design: a command substitution here would cost one subshell per parsed
# line (same convention as the starttime fingerprint fix in 2.3.26).
#
# Contract (mirrors _ab_config_unquote semantics, fixed 2.3.29):
#   * A starter (# or ;) opens an inline comment ONLY when whitespace
#     immediately precedes it: url=http://x/#frag and a=b;c keep their
#     starter as literal data.
#   * Quote-awareness follows _ab_config_unquote: only a value that OPENS
#     with a quote is treated as quoted. Inside the quoted span (up to the
#     matching close, honoring \" escapes for double quotes) every starter
#     is literal data — "my #tag" keeps its '#'. An unterminated opening
#     quote makes the whole value literal.
#   * Quotes in the middle of a value are literal data, so an apostrophe in
#     "it's a # test" does not hide the trailing comment.
# The caller trims trailing whitespace afterwards.
# ---------------------------------------------------------------------------
_ab_config_strip_inline_comment() {
  local val="$1" starters="$2"

  # Fast path: no starter character anywhere → nothing to strip.
  local slen=${#starters} si hit=0
  for ((si = 0; si < slen; si++)); do
    if [[ "${val}" == *"${starters:si:1}"* ]]; then
      hit=1
      break
    fi
  done
  if (( ! hit )); then
    _AB_CFG_STRIP_RESULT="${val}"
    return 0
  fi

  # A value that OPENS with a quote is the only quoted case (same rule as
  # _ab_config_unquote). Find the matching close; comments can only live
  # in the text after it.
  local open_quote=""
  if [[ "${val}" == '"'* ]]; then
    open_quote='"'
  elif [[ "${val}" == "'"* ]]; then
    open_quote="'"
  fi

  if [[ -n "${open_quote}" ]]; then
    local n=${#val} i ch closed=-1
    for ((i = 1; i < n; i++)); do
      ch="${val:i:1}"
      if [[ "${open_quote}" == '"' && "${ch}" == '\' ]]; then
        i=$((i + 1)) # escaped char (\" or \\) stays inside the quote
        continue
      fi
      if [[ "${ch}" == "${open_quote}" ]]; then
        closed=${i}
        break
      fi
    done
    if (( closed < 0 )); then
      # Unterminated opening quote: the whole value is one literal body.
      _AB_CFG_STRIP_RESULT="${val}"
      return 0
    fi
    local body="${val:0:closed + 1}"
    local tail="${val:closed + 1}"
    if [[ -z "${tail}" ]]; then
      _AB_CFG_STRIP_RESULT="${body}"
      return 0
    fi
    # Cut the comment out of the tail only — the adjacency pattern removes
    # the span that begins at the whitespace directly attached to the
    # starter, so the quoted body itself stays byte-identical.
    if [[ "${starters}" == *';'* ]]; then
      tail="${tail%%[[:space:]];*}"
    fi
    if [[ "${starters}" == *'#'* ]]; then
      tail="${tail%%[[:space:]]#*}"
    fi
    _AB_CFG_STRIP_RESULT="${body}${tail}"
    return 0
  fi

  # Unquoted value: the first starter with whitespace immediately attached
  # to it starts the comment. The adjacency pattern cuts exactly there, so
  # a value like "hello world # note" survives as "hello world" instead of
  # being truncated at its first space (the 2.3.28-and-earlier bug).
  if [[ "${starters}" == *';'* ]]; then
    val="${val%%[[:space:]];*}"
  fi
  if [[ "${starters}" == *'#'* ]]; then
    val="${val%%[[:space:]]#*}"
  fi
  _AB_CFG_STRIP_RESULT="${val}"
}

# ---------------------------------------------------------------------------
# ab::config::clear [section]
# Clear all stored config data (optionally only a specific section).
# ---------------------------------------------------------------------------
ab::config::clear() {
  local section="${1:-}"
  if [[ -n "${section}" ]]; then
    local k
    for k in "${!_AB_CONFIG_DATA[@]}"; do
      # Plain `if` — the old `[[ ]] && unset` made the loop (and therefore
      # the whole function) return 1 whenever the LAST iterated key did not
      # match the section, killing bare callers under set -e (reproduced:
      # `ab::config::clear nosuchsec` → rc=1 with zero matches).
      if [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]]; then
        unset "_AB_CONFIG_DATA[${k}]"
      fi
    done
  else
    _AB_CONFIG_DATA=()
  fi
}

# ---------------------------------------------------------------------------
# ab::config::load FILE
# Auto-detect format (.env vs .ini) and parse into _AB_CONFIG_DATA.
# ---------------------------------------------------------------------------
ab::config::load() {
  local file="${1:-}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "load: FILE required"
    return 1
  }
  [[ ! -f "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_NOT_FOUND" "load: file not found: ${file}"
    return 1
  }

  local basename="${file##*/}"
  local ext="${basename##*.}"
  local first_content
  first_content="$(grep -v '^\s*#' "${file}" 2>/dev/null | grep -v '^\s*$' | head -1)" || true

  if [[ "${first_content}" =~ ^\[.*\]$ ]]; then
    ab::config::load_ini "${file}"
  elif [[ "${ext}" == "ini" || "${ext}" == "cfg" || "${ext}" == "conf" ]]; then
    ab::config::load_ini "${file}"
  else
    ab::config::load_env "${file}"
  fi
}

# ---------------------------------------------------------------------------
# ab::config::load_env FILE
# Parse a .env style file: KEY=VALUE, # comments, quoted values.
# ---------------------------------------------------------------------------
ab::config::load_env() {
  local file="${1:-}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "load_env: FILE required"
    return 1
  }
  [[ ! -f "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_NOT_FOUND" "load_env: file not found: ${file}"
    return 1
  }

  local line key val
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%%$'\r'}"
    [[ -z "${line}" ]] && continue
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    [[ "${line}" =~ ^[[:space:]]*$ ]] && continue
    [[ "${line}" =~ ^[[:space:]]*export[[:space:]]+ ]] && line="${line#*export }"

    if [[ "${line}" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=[[:space:]]*(.*) ]]; then
      key="${BASH_REMATCH[1]}"
      val="${BASH_REMATCH[2]}"
      _ab_config_strip_inline_comment "${val}" "#"
      val="${_AB_CFG_STRIP_RESULT}"
      val="${val%"${val##*[![:space:]]}"}"
      val="$(_ab_config_unquote "${val}")"
      _AB_CONFIG_DATA["$(_ab_config_key "${_AB_CFG_DEFAULT_SECTION}" "${key}")"]="${val}"
    fi
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::config::load_ini FILE
# Parse a .ini style file: [section], key=value, # ; comments.
# ---------------------------------------------------------------------------
ab::config::load_ini() {
  local file="${1:-}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "load_ini: FILE required"
    return 1
  }
  [[ ! -f "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_NOT_FOUND" "load_ini: file not found: ${file}"
    return 1
  }

  local line key val section="${_AB_CFG_DEFAULT_SECTION}"
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%%$'\r'}"
    line="${line%%[[:space:]]}"
    [[ -z "${line}" ]] && continue
    [[ "${line}" =~ ^[[:space:]]*[#\;] ]] && continue

    if [[ "${line}" =~ ^\[([^\]]+)\]$ ]]; then
      section="${BASH_REMATCH[1]}"
      continue
    fi

    if [[ "${line}" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_. -]*)[[:space:]]*[=:][[:space:]]*(.*) ]]; then
      key="${BASH_REMATCH[1]}"
      key="${key%"${key##*[![:space:]]}"}"
      val="${BASH_REMATCH[2]}"
      _ab_config_strip_inline_comment "${val}" "#;"
      val="${_AB_CFG_STRIP_RESULT}"
      val="${val%"${val##*[![:space:]]}"}"
      val="$(_ab_config_unquote "${val}")"
      _AB_CONFIG_DATA["$(_ab_config_key "${section}" "${key}")"]="${val}"
    fi
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::config::load_kv FILE [separator]
# Parse a flat key/value file with an optional separator (default '=').
# ---------------------------------------------------------------------------
ab::config::load_kv() {
  local file="${1:-}" sep="${2:-=}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "load_kv: FILE required"
    return 1
  }
  [[ ! -f "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_NOT_FOUND" "load_kv: file not found: ${file}"
    return 1
  }

  local line key val
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%%$'\r'}"
    [[ -z "${line}" ]] && continue
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    key="${line%%${sep}*}"
    val="${line#*${sep}}"
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"
    [[ -z "${key}" ]] && continue
    val="$(_ab_config_unquote "${val}")"
    _AB_CONFIG_DATA["$(_ab_config_key "${_AB_CFG_DEFAULT_SECTION}" "${key}")"]="${val}"
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::config::get KEY [section]
# Print the value for KEY (optionally in SECTION).
# Returns 1 if not found.
# ---------------------------------------------------------------------------
ab::config::get() {
  local key="${1:-}" section="${2:-${_AB_CFG_DEFAULT_SECTION}}"
  [[ -z "${key}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "get: KEY required"
    return 1
  }
  local ckey
  ckey="$(_ab_config_key "${section}" "${key}")"
  if [[ -v _AB_CONFIG_DATA["${ckey}"] ]]; then
    printf '%s' "${_AB_CONFIG_DATA["${ckey}"]}"
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------------------
# ab::config::set KEY VALUE [section]
# Store KEY=VALUE (optionally in SECTION).
# ---------------------------------------------------------------------------
ab::config::set() {
  local key="${1:-}" val="${2:-}" section="${3:-${_AB_CFG_DEFAULT_SECTION}}"
  [[ -z "${key}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "set: KEY required"
    return 1
  }
  _AB_CONFIG_DATA["$(_ab_config_key "${section}" "${key}")"]="${val}"
}

# ---------------------------------------------------------------------------
# ab::config::has KEY [section]
# Return 0 if KEY exists, 1 otherwise.
# ---------------------------------------------------------------------------
ab::config::has() {
  local key="${1:-}" section="${2:-${_AB_CFG_DEFAULT_SECTION}}"
  [[ -z "${key}" ]] && return 1
  local ckey
  ckey="$(_ab_config_key "${section}" "${key}")"
  [[ -v _AB_CONFIG_DATA["${ckey}"] ]]
}

# ---------------------------------------------------------------------------
# ab::config::unset KEY [section]
# Remove KEY from storage.
# ---------------------------------------------------------------------------
ab::config::unset() {
  local key="${1:-}" section="${2:-${_AB_CFG_DEFAULT_SECTION}}"
  [[ -z "${key}" ]] && return 0
  unset "_AB_CONFIG_DATA[$(_ab_config_key "${section}" "${key}")]"
}

# ---------------------------------------------------------------------------
# ab::config::keys [section]
# Print all keys (optionally filtered to SECTION, one per line).
# ---------------------------------------------------------------------------
ab::config::keys() {
  local section="${1:-}"
  local k raw_key
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    if [[ -n "${section}" ]]; then
      [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]] || continue
      raw_key="${k#*${_AB_CFG_SEP}}"
    else
      raw_key="${k#*${_AB_CFG_SEP}}"
    fi
    printf '%s\n' "${raw_key}"
  done | sort
}

# ---------------------------------------------------------------------------
# ab::config::sections
# Print all section names (one per line), excluding default flat section.
# ---------------------------------------------------------------------------
ab::config::sections() {
  local k seen=""
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    local sec="${k%%${_AB_CFG_SEP}*}"
    [[ "${sec}" == "${_AB_CFG_DEFAULT_SECTION}" ]] && continue
    if [[ "${seen}" != *$'\n'"${sec}"$'\n'* ]]; then
      seen="${seen}"$'\n'"${sec}"$'\n'
      printf '%s\n' "${sec}"
    fi
  done | sort
}

# ---------------------------------------------------------------------------
# ab::config::count [section]
# Print the number of keys stored (optionally in SECTION).
# ---------------------------------------------------------------------------
ab::config::count() {
  local section="${1:-}"
  local n=0 k
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    if [[ -n "${section}" ]]; then
      [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]] && n=$((n + 1))
    else
      n=$((n + 1))
    fi
  done
  printf '%d' "${n}"
}

# ---------------------------------------------------------------------------
# ab::config::dump [section]
# Print all KEY=VALUE pairs (optionally in SECTION).
# ---------------------------------------------------------------------------
ab::config::dump() {
  local section="${1:-}"
  local k raw_key
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    if [[ -n "${section}" ]]; then
      [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]] || continue
    fi
    raw_key="${k#*${_AB_CFG_SEP}}"
    printf '%s=%s\n' "${raw_key}" "${_AB_CONFIG_DATA[${k}]}"
  done | sort
}

# ---------------------------------------------------------------------------
# ab::config::export [section] [prefix]
# Export all config keys as environment variables (optionally with PREFIX_).
# ---------------------------------------------------------------------------
ab::config::export() {
  local section="${1:-}" prefix="${2:-}"
  local k raw_key val
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    if [[ -n "${section}" ]]; then
      [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]] || continue
    fi
    raw_key="${k#*${_AB_CFG_SEP}}"
    val="${_AB_CONFIG_DATA[${k}]}"
    local export_key="${prefix}${raw_key}"
    # Keys loaded from arbitrary files may not be valid shell identifiers
    # (my-key, db.host...) — a failed export killed callers under set -e.
    # Warn+skip instead (same contract as json::to_env / dotenv).
    export "${export_key}=${val}" 2>/dev/null ||
      printf '[config] WARN: cannot export invalid identifier: %s\n' "${raw_key}" >&2
  done
}

# ---------------------------------------------------------------------------
# ab::config::merge SOURCE_SECTION TARGET_SECTION
# Copy all keys from SOURCE_SECTION into TARGET_SECTION (overwriting on clash).
# ---------------------------------------------------------------------------
ab::config::merge() {
  local src="${1:-${_AB_CFG_DEFAULT_SECTION}}" dst="${2:-${_AB_CFG_DEFAULT_SECTION}}"
  local k raw_key
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    [[ "${k}" == "${src}${_AB_CFG_SEP}"* ]] || continue
    raw_key="${k#*${_AB_CFG_SEP}}"
    _AB_CONFIG_DATA["$(_ab_config_key "${dst}" "${raw_key}")"]="${_AB_CONFIG_DATA[${k}]}"
  done
}

# ---------------------------------------------------------------------------
# ab::config::write_env FILE [section]
# Write all keys (optionally in SECTION) back to FILE in .env format.
# ---------------------------------------------------------------------------
ab::config::write_env() {
  local file="${1:-}" section="${2:-}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "write_env: FILE required"
    return 1
  }

  local tmp_out="" k raw_key val
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    if [[ -n "${section}" ]]; then
      [[ "${k}" == "${section}${_AB_CFG_SEP}"* ]] || continue
    fi
    raw_key="${k#*${_AB_CFG_SEP}}"
    val="${_AB_CONFIG_DATA[${k}]}"
    if [[ "${val}" =~ [[:space:]] || "${val}" =~ [\"\'\`\$\\] ]]; then
      val="\"${val//\"/\\\"}\""
    fi
    tmp_out="${tmp_out}${raw_key}=${val}"$'\n'
  done

  # Same guarded atomic-style write as ab::store::set: auto-create the
  # directory, and on failure return rc=1 with a clean message instead of
  # letting the redirect abort the caller under set -e.
  local dir
  dir="$(dirname "${file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null || {
    printf '[config] ERROR: cannot create directory: %s\n' "${dir}" >&2
    return 1
  }
  printf '%s' "${tmp_out}" | sort >"${file}" 2>/dev/null || {
    printf '[config] ERROR: cannot write file: %s\n' "${file}" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# ab::config::write_ini FILE
# Write all keys back to FILE in .ini format, grouped by section.
# ---------------------------------------------------------------------------
ab::config::write_ini() {
  local file="${1:-}"
  [[ -z "${file}" ]] && {
    ab::error::throw "ERR_CONFIG_MISSING_ARG" "write_ini: FILE required"
    return 1
  }

  local output="" k raw_key val sec current_sec=""

  local -a sorted_sections=()
  while IFS= read -r sec; do
    sorted_sections+=("${sec}")
  done < <(ab::config::sections)

  local flat_output=""
  for k in "${!_AB_CONFIG_DATA[@]}"; do
    [[ "${k}" == "${_AB_CFG_DEFAULT_SECTION}${_AB_CFG_SEP}"* ]] || continue
    raw_key="${k#*${_AB_CFG_SEP}}"
    val="${_AB_CONFIG_DATA[${k}]}"
    flat_output="${flat_output}${raw_key} = ${val}"$'\n'
  done

  if [[ -n "${flat_output}" ]]; then
    output="${output}${flat_output}"$'\n'
  fi

  for sec in "${sorted_sections[@]}"; do
    output="${output}[${sec}]"$'\n'
    for k in "${!_AB_CONFIG_DATA[@]}"; do
      [[ "${k}" == "${sec}${_AB_CFG_SEP}"* ]] || continue
      raw_key="${k#*${_AB_CFG_SEP}}"
      val="${_AB_CONFIG_DATA[${k}]}"
      output="${output}${raw_key} = ${val}"$'\n'
    done
    output="${output}"$'\n'
  done

  local dir
  dir="$(dirname "${file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null || {
    printf '[config] ERROR: cannot create directory: %s\n' "${dir}" >&2
    return 1
  }
  printf '%s' "${output}" >"${file}" 2>/dev/null || {
    printf '[config] ERROR: cannot write file: %s\n' "${file}" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# ab::config::from_env [prefix]
# Load environment variables (optionally filtered by PREFIX) into config.
# Keys are stored without the prefix in the default section.
# ---------------------------------------------------------------------------
ab::config::from_env() {
  local prefix="${1:-}"
  local var key
  while IFS= read -r var; do
    [[ -z "${var}" ]] && continue
    [[ "${var}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    if [[ -n "${prefix}" ]]; then
      [[ "${var}" == "${prefix}"* ]] || continue
      key="${var#"${prefix}"}"
    else
      key="${var}"
    fi
    [[ -z "${key}" ]] && continue
    _AB_CONFIG_DATA["$(_ab_config_key "${_AB_CFG_DEFAULT_SECTION}" "${key}")"]="${!var}"
  done < <(compgen -e 2>/dev/null || env | grep -o '^[A-Za-z_][A-Za-z0-9_]*')
}
