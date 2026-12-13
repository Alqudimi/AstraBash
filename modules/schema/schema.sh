#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: schema — Data validation and schema enforcement
# =============================================================================
[[ -n "${_AB_MOD_SCHEMA_LOADED:-}" ]] && return 0
_AB_MOD_SCHEMA_LOADED=1

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------
declare -gA _AB_SCH_FIELDS=()
declare -gA _AB_SCH_RULES=()
declare -gA _AB_SCH_ERRORS=()

# ---------------------------------------------------------------------------
# Internal: name safety gates.
#
# Field names are stored as registry data AND interpolated into eval strings
# for read access (`val="\${${arr}[${fname}]:-}"`) — a field name containing
# `$()`, backticks, quotes or brackets is therefore arbitrary code execution
# (confirmed by canary: field name `evil[$(touch canary)]` executed during
# validate before this gate). Dots and dashes are deliberately allowed —
# `db.host` is a legitimate assoc key and worked before this hardening.
#
# Array-name arguments follow the same strict-identifier contract as
# ab::queue::to_array (defense-in-depth + clean failure instead of cryptic
# "bad substitution" aborts that kill callers under set -e).
# ---------------------------------------------------------------------------
_ab_sch_safe_field() {
  [[ "${1}" =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ ]]
}

_ab_sch_safe_name() {
  [[ "${1}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]
}

# ---------------------------------------------------------------------------
# ab::schema::new NAME — create a named schema (NAME required)
# ---------------------------------------------------------------------------
ab::schema::new() {
  local id="$1"
  [[ -z "${id}" ]] && {
    printf '[schema::new] NAME is required\n' >&2
    return 1
  }
  _AB_SCH_FIELDS["${id}"]=""
  _AB_SCH_RULES["${id}"]=""
  _AB_SCH_ERRORS["${id}"]=""
}

# ---------------------------------------------------------------------------
# ab::schema::field NAME FIELD_NAME [RULES...]
# Rules: required, type:string|int|float|bool|email|url|ip,
#        min:N, max:N, minlen:N, maxlen:N, pattern:REGEX, default:VAL
# ---------------------------------------------------------------------------
ab::schema::field() {
  local id="$1" name="$2"
  if ! _ab_sch_safe_field "${name}"; then
    printf '[schema] WARN: field name rejected (allowed: [A-Za-z_][A-Za-z0-9_.-]): %s\n' "${name}" >&2
    return 1
  fi
  shift 2
  local rule_str="${name}="
  local r
  for r in "$@"; do
    rule_str+="${r};"
  done

  local current="${_AB_SCH_FIELDS["${id}"]:-}"
  if [[ -z "${current}" ]]; then
    _AB_SCH_FIELDS["${id}"]="${name}"
  else
    _AB_SCH_FIELDS["${id}"]="${current}"$'\x01'"${name}"
  fi

  local cur_rules="${_AB_SCH_RULES["${id}"]:-}"
  if [[ -z "${cur_rules}" ]]; then
    _AB_SCH_RULES["${id}"]="${rule_str}"
  else
    _AB_SCH_RULES["${id}"]="${cur_rules}"$'\x01'"${rule_str}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: get rules string for a field
# ---------------------------------------------------------------------------
_ab_sch_get_rules() {
  local id="$1" fname="$2"
  local rules_raw="${_AB_SCH_RULES["${id}"]:-}"
  local entry
  while IFS= read -r entry; do
    if [[ "${entry}" == "${fname}="* ]]; then
      printf '%s' "${entry#*=}"
      return 0
    fi
  done < <(printf '%s\n' "${rules_raw}" | tr $'\x01' '\n')
}

# ---------------------------------------------------------------------------
# Internal: validate one value against one rule
# ---------------------------------------------------------------------------
_ab_sch_check_rule() {
  local fname="$1" val="$2" rule="$3"
  _ab_sch_err_msg=""
  case "${rule}" in
    required)
      [[ -z "${val}" ]] && _ab_sch_err_msg="${fname}: required but empty" && return 1
      ;;
    type:string) ;;
    type:int)
      [[ ! "${val}" =~ ^-?[0-9]+$ ]] &&
        _ab_sch_err_msg="${fname}: expected integer, got '${val}'" && return 1
      ;;
    type:float)
      [[ ! "${val}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] &&
        _ab_sch_err_msg="${fname}: expected float, got '${val}'" && return 1
      ;;
    type:bool)
      [[ ! "${val}" =~ ^(true|false|1|0|yes|no)$ ]] &&
        _ab_sch_err_msg="${fname}: expected boolean, got '${val}'" && return 1
      ;;
    type:email)
      [[ ! "${val}" =~ ^[^@]+@[^@]+\.[^@]+$ ]] &&
        _ab_sch_err_msg="${fname}: expected email, got '${val}'" && return 1
      ;;
    type:url)
      [[ ! "${val}" =~ ^https?:// ]] &&
        _ab_sch_err_msg="${fname}: expected URL, got '${val}'" && return 1
      ;;
    type:ip)
      [[ ! "${val}" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] &&
        _ab_sch_err_msg="${fname}: expected IP, got '${val}'" && return 1
      ;;
    min:*)
      local n="${rule#min:}"
      [[ "${val}" =~ ^-?[0-9]+$ ]] && ((val < n)) &&
        _ab_sch_err_msg="${fname}: ${val} < min ${n}" && return 1
      ;;
    max:*)
      local n="${rule#max:}"
      [[ "${val}" =~ ^-?[0-9]+$ ]] && ((val > n)) &&
        _ab_sch_err_msg="${fname}: ${val} > max ${n}" && return 1
      ;;
    minlen:*)
      local n="${rule#minlen:}"
      ((${#val} < n)) &&
        _ab_sch_err_msg="${fname}: length ${#val} < minlen ${n}" && return 1
      ;;
    maxlen:*)
      local n="${rule#maxlen:}"
      ((${#val} > n)) &&
        _ab_sch_err_msg="${fname}: length ${#val} > maxlen ${n}" && return 1
      ;;
    pattern:*)
      local pat="${rule#pattern:}"
      [[ ! "${val}" =~ ${pat} ]] &&
        _ab_sch_err_msg="${fname}: '${val}' does not match '${pat}'" && return 1
      ;;
    default:*) ;;
    *) ;;
  esac
  return 0
}

# ---------------------------------------------------------------------------
# Internal: validate one field value
# ---------------------------------------------------------------------------
_ab_sch_validate_field() {
  local id="$1" fname="$2" val="$3"
  local rules
  rules="$(_ab_sch_get_rules "${id}" "${fname}")"
  [[ -z "${rules}" ]] && return 0

  local errors="" rule
  while IFS= read -r rule; do
    [[ -z "${rule}" ]] && continue
    [[ "${rule}" == default:* ]] && continue
    if ! _ab_sch_check_rule "${fname}" "${val}" "${rule}"; then
      errors+="${_ab_sch_err_msg}"$'\n'
    fi
  done < <(printf '%s\n' "${rules}" | tr ';' '\n')

  if [[ -n "${errors}" ]]; then
    local cur="${_AB_SCH_ERRORS["${id}"]:-}"
    _AB_SCH_ERRORS["${id}"]="${cur}${errors}"
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::schema::validate NAME ASSOC_ARRAY_NAME
# ---------------------------------------------------------------------------
ab::schema::validate() {
  local id="$1" arr_name="$2"
  if ! _ab_sch_safe_name "${arr_name}"; then
    printf '[schema] WARN: validate rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  _AB_SCH_ERRORS["${id}"]=""

  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  # Internal locals carry the _ab_sch_ prefix — plain names like `ok`, `val`
  # or `fname` would SHADOW a caller's array of the same name (reproduced:
  # an array named `ok` made `${ok[port]}` inside the eval hit the local
  # scalar and die with "port: unbound variable" under set -u).
  local _ab_sch_ok=0 _ab_sch_fname _ab_sch_val
  while IFS= read -r _ab_sch_fname; do
    [[ -z "${_ab_sch_fname}" ]] && continue
    eval "_ab_sch_val=\"\${${arr_name}[${_ab_sch_fname}]:-}\""

    if [[ -z "${_ab_sch_val}" ]]; then
      local rules
      rules="$(_ab_sch_get_rules "${id}" "${_ab_sch_fname}")"
      local r
      while IFS= read -r r; do
        if [[ "${r}" == default:* ]]; then
          _ab_sch_val="${r#default:}"
          # printf -v stores the value as pure data — no shell re-evaluation.
          # (The old `eval "${arr}[${fname}]=\"${val}\""` executed command
          # substitutions hidden inside default: values — confirmed by canary.)
          printf -v "${arr_name}[${_ab_sch_fname}]" '%s' "${_ab_sch_val}"
          break
        fi
      done < <(printf '%s\n' "${rules}" | tr ';' '\n')
    fi

    _ab_sch_validate_field "${id}" "${_ab_sch_fname}" "${_ab_sch_val}" || _ab_sch_ok=1
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')

  return "${_ab_sch_ok}"
}

# ---------------------------------------------------------------------------
# ab::schema::validate_env NAME — validate environment variables
# ---------------------------------------------------------------------------
ab::schema::validate_env() {
  local id="$1"
  _AB_SCH_ERRORS["${id}"]=""

  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  local _ab_sch_ok=0 _ab_sch_fname _ab_sch_val
  while IFS= read -r _ab_sch_fname; do
    [[ -z "${_ab_sch_fname}" ]] && continue
    # Environment variable names are always strict shell identifiers.
    # ${!fname} aborts on dotted/invalid names (e.g. db.host) and killed
    # callers under set -e — treat such fields as unset instead.
    if [[ "${_ab_sch_fname}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      _ab_sch_val="${!_ab_sch_fname:-}"
    else
      _ab_sch_val=""
    fi

    if [[ -z "${_ab_sch_val}" ]]; then
      local rules
      rules="$(_ab_sch_get_rules "${id}" "${_ab_sch_fname}")"
      local r
      while IFS= read -r r; do
        if [[ "${r}" == default:* ]]; then
          _ab_sch_val="${r#default:}"
          export "${_ab_sch_fname}=${_ab_sch_val}" 2>/dev/null ||
            printf '[schema] WARN: cannot export invalid identifier: %s\n' "${_ab_sch_fname}" >&2
          break
        fi
      done < <(printf '%s\n' "${rules}" | tr ';' '\n')
    fi

    _ab_sch_validate_field "${id}" "${_ab_sch_fname}" "${_ab_sch_val}" || _ab_sch_ok=1
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')

  return "${_ab_sch_ok}"
}

# ---------------------------------------------------------------------------
# ab::schema::errors NAME — print validation errors
# ---------------------------------------------------------------------------
ab::schema::errors() {
  printf '%s' "${_AB_SCH_ERRORS["${1}"]:-}"
}

# ---------------------------------------------------------------------------
# ab::schema::is_valid NAME — returns 0 if no errors
# ---------------------------------------------------------------------------
ab::schema::is_valid() {
  [[ -z "${_AB_SCH_ERRORS["${1}"]:-}" ]]
}

# ---------------------------------------------------------------------------
# ab::schema::coerce NAME ASSOC_ARRAY_NAME — coerce types
# ---------------------------------------------------------------------------
ab::schema::coerce() {
  local id="$1" arr_name="$2"
  if ! _ab_sch_safe_name "${arr_name}"; then
    printf '[schema] WARN: coerce rejected unsafe array name: %s\n' "${arr_name}" >&2
    return 1
  fi
  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  local _ab_sch_fname _ab_sch_val
  # Trailing newline is required: `printf '%s'` + while-read silently DROPS
  # the last field (same data-loss class as the arr sort family fixed in
  # 2.3.9 — the last line has no \n so read returns 1 and the body skips it).
  while IFS= read -r _ab_sch_fname; do
    [[ -z "${_ab_sch_fname}" ]] && continue
    eval "_ab_sch_val=\"\${${arr_name}[${_ab_sch_fname}]:-}\""
    [[ -z "${_ab_sch_val}" ]] && continue

    local rules
    rules="$(_ab_sch_get_rules "${id}" "${_ab_sch_fname}")"
    local r
    while IFS= read -r r; do
      case "${r}" in
        type:int)
          _ab_sch_val="${_ab_sch_val%%.*}"
          _ab_sch_val="${_ab_sch_val//[^0-9-]/}"
          printf -v "${arr_name}[${_ab_sch_fname}]" '%s' "${_ab_sch_val}"
          ;;
        type:bool)
          case "${_ab_sch_val}" in
            true | 1 | yes | on | TRUE | YES) printf -v "${arr_name}[${_ab_sch_fname}]" '%s' "true" ;;
            *) printf -v "${arr_name}[${_ab_sch_fname}]" '%s' "false" ;;
          esac
          ;;
      esac
    done < <(printf '%s\n' "${rules}" | tr ';' '\n')
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')
}

# ---------------------------------------------------------------------------
# ab::schema::describe NAME — print schema definition
# ---------------------------------------------------------------------------
ab::schema::describe() {
  local id="$1"
  printf '\033[1mSchema: %s\033[0m\n' "${id}"
  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && printf '  (no fields)\n' && return 0
  local fname
  # Trailing newline: without it while-read silently drops the last field.
  while IFS= read -r fname; do
    [[ -z "${fname}" ]] && continue
    local rules
    rules="$(_ab_sch_get_rules "${id}" "${fname}")"
    printf '  \033[0;36m%-20s\033[0m  %s\n' "${fname}" "${rules//;/  }"
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')
}

# ---------------------------------------------------------------------------
# ab::schema::destroy NAME
# ---------------------------------------------------------------------------
ab::schema::destroy() {
  local id="$1"
  unset "_AB_SCH_FIELDS[${id}]" "_AB_SCH_RULES[${id}]" "_AB_SCH_ERRORS[${id}]"
}
