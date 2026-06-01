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
  _AB_SCH_ERRORS["${id}"]=""

  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  local ok=0 fname val
  while IFS= read -r fname; do
    [[ -z "${fname}" ]] && continue
    eval "val=\"\${${arr_name}[${fname}]:-}\""

    if [[ -z "${val}" ]]; then
      local rules
      rules="$(_ab_sch_get_rules "${id}" "${fname}")"
      local r
      while IFS= read -r r; do
        if [[ "${r}" == default:* ]]; then
          val="${r#default:}"
          eval "${arr_name}[${fname}]=\"${val}\""
          break
        fi
      done < <(printf '%s\n' "${rules}" | tr ';' '\n')
    fi

    _ab_sch_validate_field "${id}" "${fname}" "${val}" || ok=1
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')

  return "${ok}"
}

# ---------------------------------------------------------------------------
# ab::schema::validate_env NAME — validate environment variables
# ---------------------------------------------------------------------------
ab::schema::validate_env() {
  local id="$1"
  _AB_SCH_ERRORS["${id}"]=""

  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  local ok=0 fname val
  while IFS= read -r fname; do
    [[ -z "${fname}" ]] && continue
    val="${!fname:-}"

    if [[ -z "${val}" ]]; then
      local rules
      rules="$(_ab_sch_get_rules "${id}" "${fname}")"
      local r
      while IFS= read -r r; do
        if [[ "${r}" == default:* ]]; then
          val="${r#default:}"
          export "${fname}=${val}"
          break
        fi
      done < <(printf '%s\n' "${rules}" | tr ';' '\n')
    fi

    _ab_sch_validate_field "${id}" "${fname}" "${val}" || ok=1
  done < <(printf '%s\n' "${fields}" | tr $'\x01' '\n')

  return "${ok}"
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
  local fields="${_AB_SCH_FIELDS["${id}"]:-}"
  [[ -z "${fields}" ]] && return 0

  local fname val
  while IFS= read -r fname; do
    [[ -z "${fname}" ]] && continue
    eval "val=\"\${${arr_name}[${fname}]:-}\""
    [[ -z "${val}" ]] && continue

    local rules
    rules="$(_ab_sch_get_rules "${id}" "${fname}")"
    local r
    while IFS= read -r r; do
      case "${r}" in
        type:int)
          val="${val%%.*}"
          val="${val//[^0-9-]/}"
          eval "${arr_name}[${fname}]=\"${val}\""
          ;;
        type:bool)
          case "${val}" in
            true | 1 | yes | on | TRUE | YES) eval "${arr_name}[${fname}]=\"true\"" ;;
            *) eval "${arr_name}[${fname}]=\"false\"" ;;
          esac
          ;;
      esac
    done < <(printf '%s' "${rules}" | tr ';' '\n')
  done < <(printf '%s' "${fields}" | tr $'\x01' '\n')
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
  while IFS= read -r fname; do
    [[ -z "${fname}" ]] && continue
    local rules
    rules="$(_ab_sch_get_rules "${id}" "${fname}")"
    printf '  \033[0;36m%-20s\033[0m  %s\n' "${fname}" "${rules//;/  }"
  done < <(printf '%s' "${fields}" | tr $'\x01' '\n')
}

# ---------------------------------------------------------------------------
# ab::schema::destroy NAME
# ---------------------------------------------------------------------------
ab::schema::destroy() {
  local id="$1"
  unset "_AB_SCH_FIELDS[${id}]" "_AB_SCH_RULES[${id}]" "_AB_SCH_ERRORS[${id}]"
}
