#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: template — Advanced Template Engine
# =============================================================================
# Mustache/Jinja2-inspired template engine with:
#   - Variable substitution: {{VAR}} or {{ VAR }}
#   - Default values: {{VAR|default}}
#   - Conditionals: {{#if VAR}}...{{/if}}, {{#unless VAR}}...{{/unless}}
#   - Loops: {{#each ARRAY_VAR}}...{{/each}}
#   - Filters: {{VAR|upper}}, {{VAR|lower}}, {{VAR|trim}}, {{VAR|escape_html}}
#   - Partials: {{> partial_name}}
#   - Raw blocks: {{{{raw}}}}...{{{{/raw}}}}
#   - Context stacks
#   - File I/O
# =============================================================================

[[ -n "${_AB_MOD_TEMPLATE_LOADED:-}" ]] && return 0
readonly _AB_MOD_TEMPLATE_LOADED=1

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
ab::compat::declare_assoc _AB_TPL_VARS     # variable store
ab::compat::declare_assoc _AB_TPL_PARTIALS # registered partials
ab::compat::declare_assoc _AB_TPL_FILTERS  # custom filters

declare -ga _AB_TPL_CONTEXT_STACK=()

# ---------------------------------------------------------------------------
# Variable management
# ---------------------------------------------------------------------------

ab::template::set_var() {
  local key="$1" val="$2"
  ab::compat::assoc_set _AB_TPL_VARS "${key}" "${val}"
}

ab::template::set_vars() {
  local kv
  for kv in "$@"; do
    local k="${kv%%=*}" v="${kv#*=}"
    ab::compat::assoc_set _AB_TPL_VARS "${k}" "${v}"
  done
}

ab::template::get_var() {
  ab::compat::assoc_get _AB_TPL_VARS "$1"
}

ab::template::unset_var() {
  ab::compat::assoc_unset _AB_TPL_VARS "$1"
}

ab::template::clear_vars() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_TPL_VARS=()
  else
    _AB_TPL_VARS=()
  fi
}

ab::template::from_env() {
  local prefix="${1:-}"
  local key val
  while IFS='=' read -r key val; do
    [[ -z "${key}" ]] && continue
    if [[ -n "${prefix}" ]]; then
      [[ "${key}" != "${prefix}"* ]] && continue
      local short_key="${key#${prefix}}"
      ab::compat::assoc_set _AB_TPL_VARS "${short_key}" "${val}"
    else
      ab::compat::assoc_set _AB_TPL_VARS "${key}" "${val}"
    fi
  done < <(env 2>/dev/null)
}

# ---------------------------------------------------------------------------
# Partials
# ---------------------------------------------------------------------------

ab::template::register_partial() {
  local name="$1" content="$2"
  ab::compat::assoc_set _AB_TPL_PARTIALS "${name}" "${content}"
}

ab::template::load_partial() {
  local name="$1" file="$2"
  [[ -f "${file}" ]] || return 1
  local content
  # "|| printf ''" (2.3.22 set -e hardening): the [[ -f ]] guard narrows but
  # never closes the TOCTOU window (the file can vanish between the test and
  # the read) — a lost race must yield an empty partial, not an abort.
  content="$(cat "${file}" 2>/dev/null || printf '')"
  ab::compat::assoc_set _AB_TPL_PARTIALS "${name}" "${content}"
}

# ---------------------------------------------------------------------------
# Filters
# ---------------------------------------------------------------------------

ab::template::register_filter() {
  local name="$1" fn="$2"
  ab::compat::assoc_set _AB_TPL_FILTERS "${name}" "${fn}"
}

# Built-in filter application
_ab_tpl_apply_filter() {
  local value="$1" filter="$2"

  # Check custom filters first
  if ab::compat::assoc_has _AB_TPL_FILTERS "${filter}"; then
    local fn
    fn="$(ab::compat::assoc_get _AB_TPL_FILTERS "${filter}")"
    ab::compat::function_exists "${fn}" && {
      "${fn}" "${value}"
      return
    }
  fi

  case "${filter}" in
    upper) printf '%s' "${value^^}" ;;
    lower) printf '%s' "${value,,}" ;;
    trim)
      local t="${value#"${value%%[![:space:]]*}"}"
      printf '%s' "${t%"${t##*[![:space:]]}"}"
      ;;
    length) printf '%d' "${#value}" ;;
    escape_html) ab::template::escape_html "${value}" ;;
    escape_shell) ab::template::escape_shell "${value}" ;;
    slug)
      local s="${value,,}"
      s="${s//[^a-z0-9 -]/-}"
      s="${s// /-}"
      s="${s//---/-}"
      s="${s//--/-}"
      while [[ "${s:0:1}" == "-" ]]; do s="${s#-}"; done
      while [[ "${#s}" -gt 0 && "${s: -1}" == "-" ]]; do s="${s%-}"; done
      printf '%s' "${s}"
      ;;
    base64) printf '%s' "${value}" | base64 2>/dev/null || printf '%s' "${value}" ;;
    json_escape) printf '%s' "${value}" | sed 's/"/\\"/g; s/\\/\\\\/g' ;;
    first) printf '%s' "${value%% *}" ;;
    last) printf '%s' "${value##* }" ;;
    reverse)
      local r="" i
      for ((i = ${#value} - 1; i >= 0; i--)); do r+="${value:$i:1}"; done
      printf '%s' "${r}"
      ;;
    *) printf '%s' "${value}" ;;
  esac
}

# ---------------------------------------------------------------------------
# Escape helpers
# ---------------------------------------------------------------------------

ab::template::escape_html() {
  # Use sed — bash 5.2+ treats & as the matched text in ${var//pat/repl},
  # which breaks replacements like ${str//</&lt;} → '<lt;' instead of '&lt;'.
  printf '%s' "$1" |
    sed 's/&/\&amp;/g
           s/</\&lt;/g
           s/>/\&gt;/g
           s/"/\&quot;/g
           s/'"'"'/\&#39;/g'
}

ab::template::escape_shell() {
  printf '%q' "$1"
}

# ---------------------------------------------------------------------------
# Core rendering engine
# ---------------------------------------------------------------------------

# Resolve a variable name (with optional |filter chain and |default)
_ab_tpl_resolve_var() {
  local expr="$1"
  expr="${expr#"${expr%%[![:space:]]*}"}" # ltrim
  expr="${expr%"${expr##*[![:space:]]}"}" # rtrim

  local var_name filter_chain default_val=""

  # Extract default: VAR|default
  if [[ "${expr}" == *"|"* ]]; then
    local parts="${expr%%|*}"
    local filters_str="${expr#*|}"
    var_name="${parts}"
    # Check if last "filter" is a default value (not a known filter)
    local -a filter_list=()
    local f
    IFS='|' read -ra filter_list <<<"${filters_str}"

    local value
    # Try getting value from template vars, then env
    if ab::compat::assoc_has _AB_TPL_VARS "${var_name}"; then
      value="$(ab::compat::assoc_get _AB_TPL_VARS "${var_name}")"
    elif [[ -n "${!var_name:-}" ]]; then
      value="${!var_name}"
    else
      # Check if last filter is a default (non-standard filter name)
      local last_filter="${filter_list[-1]}"
      local known_filters="upper lower trim length escape_html escape_shell slug base64 json_escape first last reverse"
      local is_known=0
      local kf
      for kf in ${known_filters}; do
        [[ "${kf}" == "${last_filter}" ]] && is_known=1 && break
      done
      if [[ "${is_known}" == "0" ]]; then
        default_val="${last_filter}"
        unset 'filter_list[-1]'
      fi
      value="${default_val}"
    fi

    # Apply filters in order
    for f in "${filter_list[@]}"; do
      [[ -z "${f}" ]] && continue
      value="$(_ab_tpl_apply_filter "${value}" "${f}")"
    done
    printf '%s' "${value}"
  else
    var_name="${expr}"
    local value=""
    if ab::compat::assoc_has _AB_TPL_VARS "${var_name}"; then
      value="$(ab::compat::assoc_get _AB_TPL_VARS "${var_name}")"
    elif [[ -n "${!var_name:-}" ]]; then
      value="${!var_name}"
    fi
    printf '%s' "${value}"
  fi
}

# ---------------------------------------------------------------------------
# ab::template::render TEMPLATE_STRING
# ---------------------------------------------------------------------------
ab::template::render() {
  local tmpl="$1"
  local result="${tmpl}"

  # Process raw blocks first (protect content from further processing)
  # {{{{raw}}}}...{{{{/raw}}}} → output as-is
  local raw_placeholder="__AB_TPL_RAW_${RANDOM}__"
  local -a raw_segments=()
  local raw_idx=0

  while [[ "${result}" == *"{{{{raw}}}}"* ]]; do
    local before="${result%%\{\{\{\{raw\}\}\}\}*}"
    local rest="${result#*\{\{\{\{raw\}\}\}\}}"
    local raw_content="${rest%%\{\{\{\{/raw\}\}\}\}*}"
    local after="${rest#*\{\{\{\{/raw\}\}\}\}}"
    raw_segments+=("${raw_content}")
    result="${before}${raw_placeholder}${raw_idx}${after}"
    raw_idx=$((raw_idx + 1))
  done

  # Process partials: {{> partial_name}}
  # Store pattern in variable to avoid '>' being misinterpreted as redirect in [[ =~ ]]
  local _tpl_partial_re
  _tpl_partial_re='\{\{[[:space:]]*>[[:space:]]*([a-zA-Z_][a-zA-Z0-9_]*)[[:space:]]*\}\}'
  local _tpl_partial_safety=0
  while [[ "${result}" =~ ${_tpl_partial_re} ]] && ((_tpl_partial_safety < 50)); do
    _tpl_partial_safety=$((_tpl_partial_safety + 1))
    local partial_name="${BASH_REMATCH[1]}"
    local partial_full="${BASH_REMATCH[0]}"
    local partial_content=""
    if ab::compat::assoc_has _AB_TPL_PARTIALS "${partial_name}"; then
      partial_content="$(ab::compat::assoc_get _AB_TPL_PARTIALS "${partial_name}")"
      partial_content="$(ab::template::render "${partial_content}")"
    fi
    result="${result//${partial_full}/${partial_content}}"
  done

  # ---------------------------------------------------------------------------
  # Block tags: {{#if VAR}}...{{else}}...{{/if}}, {{#unless VAR}}...{{/unless}}
  # and {{#each ARRAY_VAR}}...{{/each}} (loops were documented in the module
  # header since day one but never implemented — implemented in 2.3.7).
  # All tag surgery uses QUOTED literal patterns via the T_* variables — the
  # previous implementation used unquoted \{\{ glob escapes that mis-matched
  # and mangled conditional output (confirmed: {{#if X}}YES{{else}}NO{{/if}}
  # rendered as "if}}/YES/if}}").
  # ---------------------------------------------------------------------------
  local T_IF_OPEN='{{#if ' T_UNLESS_OPEN='{{#unless ' T_EACH_OPEN='{{#each '
  local T_ELSE='{{else}}' T_END_IF='{{/if}}' T_END_UNLESS='{{/unless}}'
  local T_END_EACH='{{/each}}' T_DOT='{{.}}'
  local safety=0

  # {{#if VAR}}...{{else}}...{{/if}}
  while [[ "${result}" == *"${T_IF_OPEN}"* ]] && (( safety < 50 )); do
    safety=$((safety + 1))
    local cond_var="${result#*"${T_IF_OPEN}"}"
    cond_var="${cond_var%%"}}"*}"
    local if_prefix="${T_IF_OPEN}${cond_var}}}"
    if [[ "${result}" != *"${if_prefix}"* ]]; then
      break
    fi
    local if_rest="${result#*"${if_prefix}"}"
    if [[ "${if_rest}" != *"${T_END_IF}"* ]]; then
      break   # unclosed block — leave untouched
    fi
    local if_body="${if_rest%%"${T_END_IF}"*}"
    local if_after="${if_rest#*"${T_END_IF}"}"

    local true_body="${if_body%%"${T_ELSE}"*}"
    local false_body=""
    if [[ "${if_body}" == *"${T_ELSE}"* ]]; then
      false_body="${if_body#*"${T_ELSE}"}"
    fi

    local var_val=""
    ab::compat::assoc_has _AB_TPL_VARS "${cond_var}" &&
      var_val="$(ab::compat::assoc_get _AB_TPL_VARS "${cond_var}")"
    if [[ -z "${var_val}" ]]; then
      var_val="${!cond_var:-}"
    fi

    local replacement=""
    if [[ -n "${var_val}" && "${var_val}" != "0" && "${var_val}" != "false" ]]; then
      replacement="$(ab::template::render "${true_body}")"
    else
      if [[ -n "${false_body}" ]]; then
        replacement="$(ab::template::render "${false_body}")"
      fi
    fi
    result="${result%%"${if_prefix}"*}${replacement}${if_after}"
  done

  # {{#unless VAR}}...{{/unless}}
  while [[ "${result}" == *"${T_UNLESS_OPEN}"* ]] && (( safety < 80 )); do
    safety=$((safety + 1))
    local unless_var="${result#*"${T_UNLESS_OPEN}"}"
    unless_var="${unless_var%%"}}"*}"
    local unless_prefix="${T_UNLESS_OPEN}${unless_var}}}"
    if [[ "${result}" != *"${unless_prefix}"* ]]; then
      break
    fi
    local unless_rest="${result#*"${unless_prefix}"}"
    if [[ "${unless_rest}" != *"${T_END_UNLESS}"* ]]; then
      break
    fi
    local unless_body="${unless_rest%%"${T_END_UNLESS}"*}"
    local unless_after="${unless_rest#*"${T_END_UNLESS}"}"

    local u_val=""
    ab::compat::assoc_has _AB_TPL_VARS "${unless_var}" &&
      u_val="$(ab::compat::assoc_get _AB_TPL_VARS "${unless_var}")"
    if [[ -z "${u_val}" ]]; then
      u_val="${!unless_var:-}"
    fi

    local u_replacement=""
    if [[ -z "${u_val}" || "${u_val}" == "0" || "${u_val}" == "false" ]]; then
      u_replacement="$(ab::template::render "${unless_body}")"
    fi
    result="${result%%"${unless_prefix}"*}${u_replacement}${unless_after}"
  done

  # {{#each ARRAY_VAR}}...{{/each}} — the body may reference the current item
  # as {{.}} and is recursively rendered so nested vars/filters keep working.
  # The array name is gated to ^[A-Za-z_][A-Za-z0-9_]*$ before the gated eval
  # read (same contract as arr::chunk) — a hostile name cannot inject.
  while [[ "${result}" == *"${T_EACH_OPEN}"* ]] && (( safety < 120 )); do
    safety=$((safety + 1))
    local each_var="${result#*"${T_EACH_OPEN}"}"
    each_var="${each_var%%"}}"*}"
    local each_prefix="${T_EACH_OPEN}${each_var}}}"
    if [[ "${result}" != *"${each_prefix}"* ]]; then
      break
    fi
    local each_rest="${result#*"${each_prefix}"}"
    if [[ "${each_rest}" != *"${T_END_EACH}"* ]]; then
      break
    fi
    local each_body="${each_rest%%"${T_END_EACH}"*}"
    local each_after="${each_rest#*"${T_END_EACH}"}"

    local each_out=""
    if [[ "${each_var}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      local -a each_items=()
      eval "each_items=(\${${each_var}[@]:-})"
      local each_item each_rendered
      for each_item in ${each_items[@]+"${each_items[@]}"}; do
        each_rendered="${each_body/${T_DOT}/${each_item}}"
        each_out+="$(ab::template::render "${each_rendered}")"
      done
    fi
    result="${result%%"${each_prefix}"*}${each_out}${each_after}"
  done

  # Process variable substitutions: {{ VAR }} or {{VAR}} or {{VAR|filter}}
  safety=0
  while [[ "${result}" =~ \{\{[[:space:]]*([^}]+)[[:space:]]*\}\} ]] && ((safety < 200)); do
    safety=$((safety + 1))
    local var_expr="${BASH_REMATCH[1]}"
    local full_match="${BASH_REMATCH[0]}"
    # Skip block tags
    [[ "${var_expr}" =~ ^[#/!] ]] && break
    [[ "${var_expr}" =~ ^\> ]] && break

    local resolved
    resolved="$(_ab_tpl_resolve_var "${var_expr}")"
    result="${result//${full_match}/${resolved}}"
  done

  # Restore raw segments
  local i
  for ((i = 0; i < raw_idx; i++)); do
    result="${result//${raw_placeholder}${i}/${raw_segments[$i]}}"
  done

  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::template::render_file TEMPLATE_FILE
# ---------------------------------------------------------------------------
ab::template::render_file() {
  local file="$1"
  [[ -f "${file}" ]] || {
    printf '[template] ERROR: file not found: %s\n' "${file}" >&2
    return 1
  }
  local content
  # "|| printf ''" (2.3.22 set -e hardening): TOCTOU-safe — see load_partial.
  content="$(cat "${file}" 2>/dev/null || printf '')"
  ab::template::render "${content}"
}

# ---------------------------------------------------------------------------
# ab::template::render_to_file TEMPLATE_FILE OUTPUT_FILE
# ---------------------------------------------------------------------------
ab::template::render_to_file() {
  local template_file="$1" output_file="$2"
  local rendered
  rendered="$(ab::template::render_file "${template_file}")" || return 1
  printf '%s' "${rendered}" >"${output_file}" 2>/dev/null || {
    printf '[template] ERROR: cannot write to: %s\n' "${output_file}" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# ab::template::include FILE — render and insert another template file inline
# ---------------------------------------------------------------------------
ab::template::include() {
  local file="$1"
  [[ -f "${file}" ]] || return 1
  local content
  # "|| printf ''" (2.3.22 set -e hardening): TOCTOU-safe — see load_partial.
  content="$(cat "${file}" 2>/dev/null || printf '')"
  ab::template::render "${content}"
}

# ---------------------------------------------------------------------------
# Context stack (for nested template contexts)
# ---------------------------------------------------------------------------
ab::template::new_context() {
  # Save current vars as JSON-like string on stack
  local snapshot=""
  local k
  for k in $(ab::compat::assoc_keys _AB_TPL_VARS | tr ' ' '\n'); do
    local v
    v="$(ab::compat::assoc_get _AB_TPL_VARS "${k}")"
    snapshot+="${k}=$(printf '%q' "${v}")"$'\n'
  done
  _AB_TPL_CONTEXT_STACK+=("${snapshot}")
}

ab::template::push_context() { ab::template::new_context; }

ab::template::pop_context() {
  local depth="${#_AB_TPL_CONTEXT_STACK[@]}"
  ((depth == 0)) && return 1

  # Clear current vars
  ab::template::clear_vars

  # Restore from snapshot
  local snapshot="${_AB_TPL_CONTEXT_STACK[$((depth - 1))]}"
  unset '_AB_TPL_CONTEXT_STACK[$((depth-1))]'
  _AB_TPL_CONTEXT_STACK=("${_AB_TPL_CONTEXT_STACK[@]}")

  local line k v
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    k="${line%%=*}"
    v="${line#*=}"
    # Values are %q-quoted by push_context, so the eval below decodes them
    # safely. KEYS however are interpolated into the eval string — validate
    # them so a crafted key can never break out of the quoting.
    if [[ ! "${k}" =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ ]]; then
      printf '[template] WARN: skipping restore of invalid var key: %s\n' "${k}" >&2
      continue
    fi
    eval "ab::compat::assoc_set _AB_TPL_VARS \"${k}\" ${v}"
  done <<<"${snapshot}"
}
