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

# Path-based node runner for ab::json::get: the path parts are passed via
# argv and iterated in JavaScript — NEVER interpolated into the JS source.
# (An inlined `d['${part}']` allowed a key like `x']; process.exit(1)` or
# worse to run arbitrary JavaScript — same class as the python injection.)
_ab_json_run_node_path() {
  local json="$1"; shift
  printf '%s' "${json}" | node -e '
const d = JSON.parse(require("fs").readFileSync("/dev/stdin","utf8"));
let r = d;
for (const p of process.argv.slice(1)) {
  r = r[p];
}
process.stdout.write(r===null||r===undefined ? "" : (typeof r==="object" ? JSON.stringify(r) : String(r)));
' "$@" 2>/dev/null
}

# Mutation runners (python): data flows through argv (sys.argv), never
# through string interpolation into the python source. Before the argv
# refactor, a VALUE like `x'; import os; os.system('touch canary'); 'y'
# executed arbitrary code inside ab::json::set (verified with a canary
# file during the 2026-12-13 audit).
_ab_json_run_set_python() {
  local json="$1" key="$2" value="$3" py="${4:-python3}"
  printf '%s' "${json}" | "${py}" -c '
import sys, json
data = json.load(sys.stdin)
data[sys.argv[1]] = sys.argv[2]
print(json.dumps(data))
' "${key}" "${value}" 2>/dev/null
}

_ab_json_run_delete_python() {
  local json="$1" key="$2" py="${3:-python3}"
  printf '%s' "${json}" | "${py}" -c '
import sys, json
data = json.load(sys.stdin)
data.pop(sys.argv[1], None)
print(json.dumps(data))
' "${key}" 2>/dev/null
}

_ab_json_run_push_python() {
  local json="$1" value="$2" py="${3:-python3}"
  printf '%s' "${json}" | "${py}" -c '
import sys, json
data = json.load(sys.stdin)
data.append(sys.argv[1])
print(json.dumps(data))
' "${value}" 2>/dev/null
}

_ab_json_run_merge_python() {
  local json1="$1" json2="$2" py="${3:-python3}"
  "${py}" -c '
import sys, json
a = json.loads(sys.argv[1])
b = json.loads(sys.argv[2])
a.update(b)
print(json.dumps(a))
' "${json1}" "${json2}" 2>/dev/null
}

# Path-based python runner for ab::json::get: same argv principle. The
# `[N]` numeric-index form is preserved exactly (regex ^\[([0-9]+)\]$).
_ab_json_run_python_path() {
  local json="$1" py="$2"; shift 2
  printf '%s' "${json}" | "${py}" -c '
import sys, json
data = json.load(sys.stdin)
result = data
for part in sys.argv[1:]:
    if part.startswith("[") and part.endswith("]") and part[1:-1].isdigit():
        result = result[int(part[1:-1])]
    else:
        result = result[part]
if isinstance(result, (dict, list)):
    print(json.dumps(result))
else:
    print("" if result is None else str(result))
' "$@" 2>/dev/null
}

# Split a dot-notation key into parts (shared contract with the python
# path runner): dots split, and a standalone "[N]" part is a numeric
# array index. Embedded forms like "arr[0]" stay literal keys, exactly
# like the python/node backends treat them.
# The parts travel to jq via --args ($ARGS.positional) and to the
# interpreters via argv — NEVER interpolated into filter/source text.
# Before 2.3.9 the jq branch built ".${key}" directly: a key like
# `zzz // $ENV.HOME` executed as an arbitrary jq expression (verified
# with an environment-exfiltration canary on 2026-12-14), and any jq
# build that ships the system() builtin turned the same vector into
# full command execution.
_ab_json_path_parts() {
  local key="$1"
  local part
  local -a parts=()
  IFS='.' read -ra parts <<<"${key}"
  printf '%s\n' "${parts[@]}"
}

# Get a value by dot-notation key: ab::json::get JSON "user.name"
ab::json::get() {
  local json="$1" key="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq)
      # Key travels via --args; getpath walks it. Missing keys still
      # yield null (printed as "null"), same as the old ".${key}" form.
      local part
      local -a jq_args=( -r 'getpath($ARGS.positional | map((capture("^\\[(?<num>-?[0-9]+)\\]$") | .num | tonumber) // (tonumber? // .)))' --args )
      while IFS= read -r part; do
        jq_args+=( "${part}" )
      done < <(_ab_json_path_parts "${key}")
      printf '%s' "${json}" | jq "${jq_args[@]}" 2>/dev/null
      ;;
    python3 | python)
      # Path parts travel via argv — see _ab_json_run_python_path.
      local part
      local -a path_parts=()
      IFS='.' read -ra path_parts <<<"${key}"
      _ab_json_run_python_path "${json}" "${backend}" "${path_parts[@]}"
      ;;
    node)
      # Path parts travel via argv — see _ab_json_run_node_path.
      local part
      local -a path_parts=()
      IFS='.' read -ra path_parts <<<"${key}"
      _ab_json_run_node_path "${json}" "${path_parts[@]}"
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
  # get() legitimately fails on missing keys / invalid JSON (and under
  # pipefail even the shell-fallback grep does). Rescue so has() answers
  # "not found" instead of aborting the caller under set -e.
  val="$(ab::json::get "${json}" "${key}" 2>/dev/null || printf '')"
  [[ -n "${val}" && "${val}" != "null" ]]
}

ab::json::type() {
  local json="$1" key="${2:-}"
  local backend
  backend="$(_ab_json_backend)"
  local target="${json}"
  if [[ -n "${key}" ]]; then
    # Rescue: get() fails on missing keys — degrade to typing the whole
    # document instead of aborting under set -e.
    target="$(ab::json::get "${json}" "${key}" || printf '')"
  fi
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
    jq)
      # Key travels via --args; setpath builds the path (it creates
      # intermediate objects exactly like the old ".${key} = $v"). The
      # old interpolation let a key like `zzz, .injected` corrupt the
      # filter (verified 2026-12-14).
      local part
      local -a jq_args=( 'setpath($ARGS.positional | map((capture("^\\[(?<num>-?[0-9]+)\\]$") | .num | tonumber) // (tonumber? // .)); $v)' --arg v "${value}" --args )
      while IFS= read -r part; do
        jq_args+=( "${part}" )
      done < <(_ab_json_path_parts "${key}")
      printf '%s' "${json}" | jq "${jq_args[@]}" 2>/dev/null
      ;;
    python3 | python)
      _ab_json_run_set_python "${json}" "${key}" "${value}" "${backend}"
      ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::delete() {
  local json="$1" key="$2"
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq)
      # Key travels via --args; delpaths removes exactly the named path.
      # The old "del(.${key})" let a key like `keep, .a` delete keys the
      # caller never named (verified 2026-12-14).
      local part
      local -a jq_args=( 'delpaths([$ARGS.positional | map((capture("^\\[(?<num>-?[0-9]+)\\]$") | .num | tonumber) // (tonumber? // .))])' --args )
      while IFS= read -r part; do
        jq_args+=( "${part}" )
      done < <(_ab_json_path_parts "${key}")
      printf '%s' "${json}" | jq "${jq_args[@]}" 2>/dev/null
      ;;
    python3 | python)
      _ab_json_run_delete_python "${json}" "${key}" "${backend}"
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
      # json1/json2 travel via argv — the old triple-quoted interpolation
      # let JSON content escape the python string and run code.
      _ab_json_run_merge_python "${json1}" "${json2}" "${backend}"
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
      _ab_json_run_push_python "${json}" "${value}" "${backend}"
      ;;
    *) printf '%s' "${json}" ;;
  esac
}

ab::json::array_get() {
  local json="$1" idx="$2"
  # Index must be a plain (optionally negative) integer. The old code
  # interpolated ${idx} into the jq filter and the python source alike:
  # `0 or __import__("os").system("touch canary")` executed arbitrary
  # code on the python backend (canary verified 2026-12-14).
  if [[ ! "${idx}" =~ ^-?[0-9]+$ ]]; then
    printf '[json] WARN: array_get: index must be an integer, got: %s\n' "${idx}" >&2
    return 1
  fi
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq -r --argjson i "${idx}" '.[$i]' 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c '
import sys, json
print(json.load(sys.stdin)[int(sys.argv[1])])
' "${idx}" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Formatting
# ---------------------------------------------------------------------------

ab::json::pretty() {
  local json="$1" indent="${2:-2}"
  # Indent must be a non-negative integer. The old code interpolated
  # ${indent} into python source and node source; a value like
  # `(1 if False else __import__('os').system('touch canary'))` executed
  # arbitrary code (raw-construction canary verified 2026-12-14). The
  # jq branch was already option-based (safe) but now benefits from the
  # same uniform contract.
  if [[ ! "${indent}" =~ ^[0-9]+$ ]]; then
    printf '[json] WARN: pretty: indent must be a non-negative integer, got: %s\n' "${indent}" >&2
    return 1
  fi
  local backend
  backend="$(_ab_json_backend)"
  case "${backend}" in
    jq) printf '%s' "${json}" | jq --indent "${indent}" '.' 2>/dev/null ;;
    python3 | python)
      printf '%s' "${json}" | python3 -c '
import sys, json
print(json.dumps(json.load(sys.stdin), indent=int(sys.argv[1])))
' "${indent}" 2>/dev/null
      ;;
    node)
      printf '%s' "${json}" | node -e '
const d = JSON.parse(require("fs").readFileSync("/dev/stdin","utf8"));
const i = parseInt(process.argv[1], 10);
console.log(JSON.stringify(d, null, i));
' "${indent}" 2>/dev/null
      ;;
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
        # Dashes/dots in keys are invalid shell identifiers — warn+skip
        # instead of aborting the caller under set -e.
        export "${prefix}${key^^}"="${val}" 2>/dev/null ||
          printf '[json] WARN: cannot export invalid identifier: %s\n' "${key}" >&2
      done < <(printf '%s' "${json}" | jq -r 'to_entries[] | "\(.key)=\(.value)"' 2>/dev/null)
      ;;
    python3 | python)
      local key val
      while IFS='=' read -r key val; do
        [[ -z "${key}" ]] && continue
        export "${prefix}${key^^}"="${val}" 2>/dev/null ||
          printf '[json] WARN: cannot export invalid identifier: %s\n' "${key}" >&2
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
    # set() can fail (invalid JSON under construction, unsupported value);
    # keep the previous result instead of aborting under set -e.
    result="$(ab::json::set "${result}" "${key,,}" "${val}" 2>/dev/null || printf '%s' "${result}")"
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
