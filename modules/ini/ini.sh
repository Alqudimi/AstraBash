#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: ini — INI File Parser & Writer
# =============================================================================
# Pure-shell INI parser with full read/write support.
# Handles: sections, key=value, comments (#, ;), blank lines,
# multi-word values, quoted values.
#
# Storage: in-memory registry keyed by "<namespace>:<section>:<key>"
#
# Quick start:
#   ab::import ini
#   ab::ini::load "myconf" "/etc/myapp.ini"
#   val="$(ab::ini::get "myconf" "database" "host")"
#   ab::ini::set "myconf" "database" "port" "5432"
#   ab::ini::save "myconf" "/etc/myapp.ini"
# =============================================================================

[[ -n "${_AB_MOD_INI_LOADED:-}" ]] && return 0
readonly _AB_MOD_INI_LOADED=1

# _AB_INI_DATA[ns:section:key] = value
# _AB_INI_META[ns:sections]    = space-separated list of sections
# _AB_INI_META[ns:file]        = source file path
ab::compat::declare_assoc _AB_INI_DATA
ab::compat::declare_assoc _AB_INI_META

# ---------------------------------------------------------------------------
# Internal: normalize key (lowercase, trim)
# ---------------------------------------------------------------------------
_ab_ini_norm() {
  local s="${1// /}"
  printf '%s' "${s,,}"
}

# ---------------------------------------------------------------------------
# ab::ini::load NAMESPACE FILE
# Parse an INI file into memory under the given namespace.
# ---------------------------------------------------------------------------
ab::ini::load() {
  local ns="$1" file="$2"

  if [[ ! -f "${file}" ]]; then
    printf '[ini] ERROR: file not found: %s\n' "${file}" >&2
    return 1
  fi

  ab::compat::assoc_set _AB_INI_META "${ns}:file" "${file}"
  ab::compat::assoc_set _AB_INI_META "${ns}:sections" ""

  local current_section="__global__"
  local line key value

  while IFS= read -r line || [[ -n "${line}" ]]; do
    # Strip inline comments and leading/trailing whitespace
    line="${line%%#*}"
    line="${line%%\;*}"
    line="${line#"${line%%[! ]*}"}"
    line="${line%"${line##*[! ]}"}"

    [[ -z "${line}" ]] && continue

    # Section header
    if [[ "${line}" =~ ^\[(.+)\]$ ]]; then
      current_section="$(_ab_ini_norm "${BASH_REMATCH[1]}")"
      # Register section
      local existing_sections
      existing_sections="$(ab::compat::assoc_get _AB_INI_META "${ns}:sections")"
      if [[ " ${existing_sections} " != *" ${current_section} "* ]]; then
        if [[ -z "${existing_sections}" ]]; then
          ab::compat::assoc_set _AB_INI_META "${ns}:sections" "${current_section}"
        else
          ab::compat::assoc_set _AB_INI_META "${ns}:sections" "${existing_sections} ${current_section}"
        fi
      fi
      continue
    fi

    # Key = Value
    if [[ "${line}" =~ ^([^=]+)=(.*)$ ]]; then
      key="$(_ab_ini_norm "${BASH_REMATCH[1]}")"
      value="${BASH_REMATCH[2]}"
      # Strip surrounding quotes
      if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
        value="${BASH_REMATCH[1]}"
      elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
        value="${BASH_REMATCH[1]}"
      fi
      # Trim value whitespace
      value="${value#"${value%%[! ]*}"}"
      value="${value%"${value##*[! ]}"}"

      ab::compat::assoc_set _AB_INI_DATA "${ns}:${current_section}:${key}" "${value}"

      # Track keys per section
      local section_keys
      section_keys="$(ab::compat::assoc_get _AB_INI_META "${ns}:keys:${current_section}")"
      if [[ " ${section_keys} " != *" ${key} "* ]]; then
        if [[ -z "${section_keys}" ]]; then
          ab::compat::assoc_set _AB_INI_META "${ns}:keys:${current_section}" "${key}"
        else
          ab::compat::assoc_set _AB_INI_META "${ns}:keys:${current_section}" "${section_keys} ${key}"
        fi
      fi
    fi
  done <"${file}"

  return 0
}

# ---------------------------------------------------------------------------
# ab::ini::get NAMESPACE SECTION KEY [DEFAULT]
# ---------------------------------------------------------------------------
ab::ini::get() {
  local ns="$1" section="$(_ab_ini_norm "${2:-__global__}")" key="$(_ab_ini_norm "$3")" default="${4:-}"
  local val
  val="$(ab::compat::assoc_get _AB_INI_DATA "${ns}:${section}:${key}")"
  if [[ -n "${val}" ]]; then
    printf '%s' "${val}"
  elif [[ -n "${default}" ]]; then
    printf '%s' "${default}"
  fi
}

# ---------------------------------------------------------------------------
# ab::ini::set NAMESPACE SECTION KEY VALUE
# ---------------------------------------------------------------------------
ab::ini::set() {
  local ns="$1" section="$(_ab_ini_norm "${2:-__global__}")" key="$(_ab_ini_norm "$3")" value="$4"

  ab::compat::assoc_set _AB_INI_DATA "${ns}:${section}:${key}" "${value}"

  # Register section if new
  local existing_sections
  existing_sections="$(ab::compat::assoc_get _AB_INI_META "${ns}:sections")"
  if [[ " ${existing_sections} " != *" ${section} "* ]]; then
    if [[ -z "${existing_sections}" ]]; then
      ab::compat::assoc_set _AB_INI_META "${ns}:sections" "${section}"
    else
      ab::compat::assoc_set _AB_INI_META "${ns}:sections" "${existing_sections} ${section}"
    fi
  fi

  # Register key
  local section_keys
  section_keys="$(ab::compat::assoc_get _AB_INI_META "${ns}:keys:${section}")"
  if [[ " ${section_keys} " != *" ${key} "* ]]; then
    if [[ -z "${section_keys}" ]]; then
      ab::compat::assoc_set _AB_INI_META "${ns}:keys:${section}" "${key}"
    else
      ab::compat::assoc_set _AB_INI_META "${ns}:keys:${section}" "${section_keys} ${key}"
    fi
  fi
}

# ---------------------------------------------------------------------------
# ab::ini::unset NAMESPACE SECTION KEY
# ---------------------------------------------------------------------------
ab::ini::unset() {
  local ns="$1" section="$(_ab_ini_norm "${2:-__global__}")" key="$(_ab_ini_norm "$3")"
  ab::compat::assoc_unset _AB_INI_DATA "${ns}:${section}:${key}"
}

# ---------------------------------------------------------------------------
# ab::ini::has NAMESPACE SECTION KEY
# ---------------------------------------------------------------------------
ab::ini::has() {
  local ns="$1" section="$(_ab_ini_norm "${2:-__global__}")" key="$(_ab_ini_norm "$3")"
  ab::compat::assoc_has _AB_INI_DATA "${ns}:${section}:${key}"
}

# ---------------------------------------------------------------------------
# ab::ini::list_sections NAMESPACE
# ---------------------------------------------------------------------------
ab::ini::list_sections() {
  local ns="$1"
  ab::compat::assoc_get _AB_INI_META "${ns}:sections" | tr ' ' '\n'
}

# ---------------------------------------------------------------------------
# ab::ini::list_keys NAMESPACE SECTION
# ---------------------------------------------------------------------------
ab::ini::list_keys() {
  local ns="$1" section="$(_ab_ini_norm "${2:-__global__}")"
  ab::compat::assoc_get _AB_INI_META "${ns}:keys:${section}" | tr ' ' '\n'
}

# ---------------------------------------------------------------------------
# ab::ini::dump NAMESPACE
# Print all sections and keys to stdout.
# ---------------------------------------------------------------------------
ab::ini::dump() {
  local ns="$1"
  local section
  for section in $(ab::ini::list_sections "${ns}"); do
    printf '[%s]\n' "${section}"
    local key
    for key in $(ab::ini::list_keys "${ns}" "${section}"); do
      local val
      val="$(ab::ini::get "${ns}" "${section}" "${key}")"
      printf '  %s = %s\n' "${key}" "${val}"
    done
  done
}

# ---------------------------------------------------------------------------
# ab::ini::to_env NAMESPACE [SECTION] [PREFIX]
# Export all keys in a section as environment variables.
# ---------------------------------------------------------------------------
ab::ini::to_env() {
  local ns="$1" section="${2:-__global__}" prefix="${3:-}"
  local key
  for key in $(ab::ini::list_keys "${ns}" "${section}"); do
    local val env_key
    val="$(ab::ini::get "${ns}" "${section}" "${key}")"
    env_key="${prefix}${key^^}"
    # INI keys are free-form data (my-key, db.host...) — many are invalid
    # shell identifiers, and a failed export killed callers under set -e.
    # Warn+skip instead (same contract as json::to_env / dotenv).
    export "${env_key}=${val}" 2>/dev/null ||
      printf '[ini] WARN: cannot export invalid identifier: %s\n' "${key}" >&2
  done
}

# ---------------------------------------------------------------------------
# ab::ini::save NAMESPACE FILE
# Write the in-memory namespace back to a file.
# ---------------------------------------------------------------------------
ab::ini::save() {
  local ns="$1" file="$2"
  local dir
  dir="$(dirname "${file}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" 2>/dev/null

  {
    printf '# Generated by AstraBash ini module\n'
    printf '# %s\n\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    local section
    for section in $(ab::ini::list_sections "${ns}"); do
      [[ "${section}" == "__global__" ]] && continue
      printf '[%s]\n' "${section}"
      local key
      for key in $(ab::ini::list_keys "${ns}" "${section}"); do
        local val
        val="$(ab::ini::get "${ns}" "${section}" "${key}")"
        printf '%s = %s\n' "${key}" "${val}"
      done
      printf '\n'
    done
  } >"${file}"
}

# ---------------------------------------------------------------------------
# ab::ini::merge NAMESPACE_DEST NAMESPACE_SRC
# Merge src namespace into dest (src values overwrite dest on conflict).
# ---------------------------------------------------------------------------
ab::ini::merge() {
  local dest="$1" src="$2"
  local section
  for section in $(ab::ini::list_sections "${src}"); do
    local key
    for key in $(ab::ini::list_keys "${src}" "${section}"); do
      local val
      val="$(ab::ini::get "${src}" "${section}" "${key}")"
      ab::ini::set "${dest}" "${section}" "${key}" "${val}"
    done
  done
}

# ---------------------------------------------------------------------------
# ab::ini::to_json NAMESPACE
# Output as JSON object {section: {key: value}}.
# ---------------------------------------------------------------------------
ab::ini::to_json() {
  local ns="$1"
  local sections
  sections="$(ab::ini::list_sections "${ns}")"

  printf '{\n'
  local first_section=1 section
  for section in ${sections}; do
    [[ "${first_section}" == "0" ]] && printf ',\n'
    first_section=0
    printf '  "%s": {\n' "${section}"
    local first_key=1 key
    for key in $(ab::ini::list_keys "${ns}" "${section}"); do
      local val
      val="$(ab::ini::get "${ns}" "${section}" "${key}")"
      # Escape double quotes in value
      val="${val//\"/\\\"}"
      [[ "${first_key}" == "0" ]] && printf ',\n'
      first_key=0
      printf '    "%s": "%s"' "${key}" "${val}"
    done
    printf '\n  }'
  done
  printf '\n}\n'
}
