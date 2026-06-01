#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: json — JSON Operations
# =============================================================================
# Capability-aware: jq > python3 > node > shell fallback.
# All functions degrade gracefully when no powerful backend is available.
# =============================================================================

[[ -n "${_AB_MOD_JSON_LOADED:-}" ]] && return 0
readonly _AB_MOD_JSON_LOADED=1

# ---------------------------------------------------------------------------
# Internal: select backend and dispatch
# ---------------------------------------------------------------------------

_ab_json_backend() {
  ab::capability::get "json" 2>/dev/null || printf 'none'
}

_ab_json_run_jq() {
  local json="$1" filter="$2"
  printf '%s' "${json}" | jq -r "${filter}" 2>/dev/null
}

_ab_json_run_python() {
  local json="$1" expr="$2" py="${3:-python3}"
  printf '%s' "${json}" | "${py}" -c "
import sys, json
data = json.load(sys.stdin)
result = (${expr})
if isinstance(result, (dict, list)):
    print(json.dumps(result))
else:
    print('' if result is None else str(result))
" 2>/dev/null
}

_ab_json_run_node() {
  local json="$1" expr="$2"
  printf '%s' "${json}" | node -e "
const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
const r = ${expr};
process.stdout.write(r===null||r===undefined ? '' : (typeof r==='object' ? JSON.stringify(r) : String(r)));
" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Core query
# ---------------------------------------------------------------------------

# Get a value by dot-notation key: ab::json::get JSON "user.name"
ab::json::get() {
  local json="$1" key="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq)
      local jq_path=".${key}"
      _ab_json_run_jq "${json}" "${jq_path}"
      ;;
    python3 | python)
      # Convert dot notation to Python dict access
      local py_expr="data"
      local part
      IFS='.' read -ra parts <<<"${key}"
      for part in "${parts[@]}"; do
        if [[ "${part}" =~ ^\[([0-9]+)\]$ ]]; then
          py_expr+="${part}"
        else
          py_expr+="['${part}']"
        fi
      done
      _ab_json_run_python "${json}" "${py_expr}" "${backend}"
      ;;
    node)
      local js_expr="d"
      IFS='.' read -ra parts <<<"${key}"
      for part in "${parts[@]}"; do
        js_expr+="['${part}']"
      done
      _ab_json_run_node "${json}" "${js_expr}"
      ;;
    *)
      # Shell fallback — simple single-level key extraction
      printf '%s' "${json}" |
        grep -o "\"${key}\"[[:space:]]*:[[:space:]]*[^,}]*" 2>/dev/null |
        sed 's/.*:[[:space:]]*"\([^"]*\)".*/\1/; s/.*:[[:space:]]*//' |
        head -1
      ;;
  esac
}

# Run an arbitrary query (jq filter / python expression)
ab::json::query() {
  local json="$1" query="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) _ab_json_run_jq "${json}" "${query}" ;;
    python3 | python) _ab_json_run_python "${json}" "${query}" "${backend}" ;;
    node) _ab_json_run_node "${json}" "${query}" ;;
    *) printf '%s' "${json}" ;;
  esac
}

# ---------------------------------------------------------------------------
# Type / existence
# ---------------------------------------------------------------------------

ab::json::has() {
  local json="$1" key="$2"
  local val
  val="$(ab::json::get "${json}" "${key}" 2>/dev/null)"
  [[ -n "${val}" && "${val}" != "null" ]]
}

ab::json::type() {
  local json="$1" key="${2:-}"
  local backend
  backend="$(_ab_json_backend)"
  local target="${json}"
  [[ -n "${key}" ]] && target="$(ab::json::get "${json}" "${key}")"
  case "${backend}" in
    jq)
      printf '%s' "${target}" | jq -r 'type' 2>/dev/null
      ;;
    python3 | python)
      printf '%s' "${target}" | python3 -c "
import sys,json
d=json.load(sys.stdin)
t=type(d).__name__
mapping={'dict':'object','list':'array','str':'string','int':'number','float':'number','bool':'boolean','NoneType':'null'}
print(mapping.get(t,t))
" 2>/dev/null
      ;;
    *) printf 'unknown' ;;
  esac
}

ab::json::length() {
  local json="$1"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq 'length' 2>/dev/null ;;
    python3 | python) printf '%s' "${json}" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null ;;
    node) printf '%s' "${json}" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); console.log(Array.isArray(d)?d.length:Object.keys(d).length)" 2>/dev/null ;;
    *) printf '0' ;;
  esac
}

ab::json::keys() {
  local json="$1"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq -r 'keys[]' 2>/dev/null ;;
    python3 | python) printf '%s' "${json}" | python3 -c "import sys,json; [print(k) for k in json.load(sys.stdin).keys()]" 2>/dev/null ;;
    node) printf '%s' "${json}" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); Object.keys(d).forEach(k=>console.log(k))" 2>/dev/null ;;
    *) printf '%s' "${json}" | grep -o '"[^"]*"[[:space:]]*:' | sed 's/"//g; s/[[:space:]]*://' ;;
  esac
}

ab::json::values() {
  local json="$1"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq -r '.[]' 2>/dev/null ;;
    python3 | python) printf '%s' "${json}" | python3 -c "import sys,json; [print(v) for v in json.load(sys.stdin).values()]" 2>/dev/null ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Mutation
# ---------------------------------------------------------------------------

ab::json::set() {
  local json="$1" key="$2" value="$3"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq --arg v "${value}" ".${key} = \$v" 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "
import sys,json
d=json.load(sys.stdin)
d['${key}']='${value}'
print(json.dumps(d))
" 2>/dev/null
      ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::delete() {
  local json="$1" key="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq "del(.${key})" 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "
import sys,json
d=json.load(sys.stdin)
d.pop('${key}', None)
print(json.dumps(d))
" 2>/dev/null
      ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::merge() {
  local json1="$1" json2="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) jq -s '.[0] * .[1]' <(printf '%s' "${json1}") <(printf '%s' "${json2}") 2>/dev/null ;;
    python3 | python)
      python3 -c "
import json
a=json.loads('''${json1}''')
b=json.loads('''${json2}''')
a.update(b)
print(json.dumps(a))
" 2>/dev/null
      ;;
    *) printf '%s' "${json1}" ;;
  esac
}

ab::json::array_push() {
  local json="$1" value="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq --arg v "${value}" '. += [$v]' 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "
import sys,json
d=json.load(sys.stdin)
d.append('${value}')
print(json.dumps(d))
" 2>/dev/null
      ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::array_get() {
  local json="$1" idx="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq -r ".[${idx}]" 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "import sys,json; print(json.load(sys.stdin)[${idx}])" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Formatting
# ---------------------------------------------------------------------------

ab::json::pretty() {
  local json="$1" indent="${2:-2}"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq --indent "${indent}" '.' 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin),indent=${indent}))" 2>/dev/null
      ;;
    node) printf '%s' "${json}" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); console.log(JSON.stringify(d,null,${indent}))" 2>/dev/null ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::compact() {
  local json="$1"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq -c '.' 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin),separators=(',',':')))" 2>/dev/null
      ;;
    *) printf '%s' "${json}" | tr -d ' \n\t' ;;
  esac
}

ab::json::validate() {
  local json="$1"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq '.' &>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c "import sys,json; json.load(sys.stdin)" &>/dev/null
      ;;
    node) printf '%s' "${json}" | node -e "JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'))" &>/dev/null ;;
    *)
      [[ "${json}" =~ ^\{.*\}$ || "${json}" =~ ^\[.*\]$ ]]
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Environment serialization
# ---------------------------------------------------------------------------

# Export JSON object keys as env vars
ab::json::to_env() {
  local json="$1" prefix="${2:-}"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq)
      local key val
      while IFS='=' read -r key val; do
        [[ -z "${key}" ]] && continue
        export "${prefix}${key^^}"="${val}"
      done < <(printf '%s' "${json}" | jq -r 'to_entries[] | "\(.key)=\(.value)"' 2>/dev/null)
      ;;
    python3 | python)
      local key val
      while IFS='=' read -r key val; do
        [[ -z "${key}" ]] && continue
        export "${prefix}${key^^}"="${val}"
      done < <(printf '%s' "${json}" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for k,v in d.items():
    print(f'{k}={v}')
" 2>/dev/null)
      ;;
  esac
}

# Serialize env vars matching prefix to JSON
ab::json::from_env() {
  local prefix="${1:-}" result="{}"
  local var
  while IFS= read -r var; do
    [[ "${var}" != "${prefix}"* ]] && continue
    local key="${var#${prefix}}"
    local val="${!var}"
    result="$(ab::json::set "${result}" "${key,,}" "${val}")"
  done < <(env | grep "^${prefix}" | cut -d'=' -f1)
  printf '%s' "${result}"
}

ab::json::encode_string() {
  local str="$1"
  str="${str//\\/\\\\}"
  str="${str//\"/\\\"}"
  str="${str//$'\n'/\\n}"
  str="${str//$'\t'/\\t}"
  printf '"%s"' "${str}"
}
