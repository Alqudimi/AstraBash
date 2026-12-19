#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/modules/test_config.sh
# =============================================================================
set -euo pipefail
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import config

_t_pass=0
_t_fail=0
_t_ok() {
  _t_pass=$((_t_pass + 1))
  printf "  ✔ %s\n" "$*"
}
_t_fail() {
  _t_fail=$((_t_fail + 1))
  printf "  ✖ %s\n" "$*"
}
_t_true() {
  local d
  d="$("$@" 2>&1)"
  if [[ $? -eq 0 ]]; then _t_ok "$1"; else _t_fail "$1 (got: ${d})"; fi
}
_t_eq() { if [[ "${1}" == "${2}" ]]; then _t_ok "${3:-eq}"; else _t_fail "${3:-eq}: expected='${2}' got='${1}'"; fi; }
_t_contains() { if [[ "${1}" == *"${2}"* ]]; then _t_ok "${3:-contains}"; else _t_fail "${3:-contains}: '${2}' not in '${1}'"; fi; }
_t_section() { printf "\n── %s ──\n" "$*"; }

# Create temp dir for test files
_CFG_TMP="$(mktemp -d)"
trap 'rm -rf "${_CFG_TMP}"' EXIT

# ────────────────────────────────────────────────────────────────────────────
# Fixture files
# ────────────────────────────────────────────────────────────────────────────
cat >"${_CFG_TMP}/sample.env" <<'EOF'
# Database settings
DB_HOST=localhost
DB_PORT=5432
DB_NAME=myapp
DB_PASS="secret with spaces"
export DB_USER=admin

# App settings
APP_ENV=production
APP_DEBUG=false
APP_NAME='My Application'
EOF

cat >"${_CFG_TMP}/sample.ini" <<'EOF'
; Global settings
global_key=global_value

[database]
host=127.0.0.1
port=3306
name=testdb
pass=s3cr3t

[cache]
driver=redis
ttl=3600
host=localhost

[app]
name=MyApp
version=1.2.3
EOF

cat >"${_CFG_TMP}/sample.kv" <<'EOF'
# simple key/value
name=AstraBash
version=2.0.0
author=shell
EOF

# ────────────────────────────────────────────────────────────────────────────
_t_section "load_env — basic parsing"
ab::config::clear
ab::config::load_env "${_CFG_TMP}/sample.env"

_t_eq "$(ab::config::get DB_HOST)" "localhost" "DB_HOST"
_t_eq "$(ab::config::get DB_PORT)" "5432" "DB_PORT"
_t_eq "$(ab::config::get DB_PASS)" "secret with spaces" "DB_PASS (quoted)"
_t_eq "$(ab::config::get DB_USER)" "admin" "DB_USER (export prefix)"
_t_eq "$(ab::config::get APP_NAME)" "My Application" "APP_NAME (single-quoted)"
_t_eq "$(ab::config::get APP_ENV)" "production" "APP_ENV"

# ────────────────────────────────────────────────────────────────────────────
_t_section "has / unset / count"
ab::config::has DB_HOST && _t_ok "has DB_HOST" || _t_fail "has DB_HOST"
ab::config::has MISSING && _t_fail "has MISSING" || _t_ok "!has MISSING"
_t_eq "$(ab::config::count)" "8" "count=8"
ab::config::unset APP_DEBUG
ab::config::has APP_DEBUG && _t_fail "has after unset" || _t_ok "!has after unset"
_t_eq "$(ab::config::count)" "7" "count=7 after unset"

# ────────────────────────────────────────────────────────────────────────────
_t_section "set / overwrite"
ab::config::set MY_KEY "hello world"
_t_eq "$(ab::config::get MY_KEY)" "hello world" "set new key"
ab::config::set DB_PORT "9999"
_t_eq "$(ab::config::get DB_PORT)" "9999" "overwrite existing key"

# ────────────────────────────────────────────────────────────────────────────
_t_section "keys"
keys_out="$(ab::config::keys)"
_t_contains "${keys_out}" "DB_HOST" "keys contains DB_HOST"
_t_contains "${keys_out}" "APP_ENV" "keys contains APP_ENV"
_t_contains "${keys_out}" "MY_KEY" "keys contains set key"

# ────────────────────────────────────────────────────────────────────────────
_t_section "dump"
dump_out="$(ab::config::dump)"
_t_contains "${dump_out}" "DB_HOST=localhost" "dump contains DB_HOST"
_t_contains "${dump_out}" "MY_KEY=hello world" "dump contains MY_KEY"

# ────────────────────────────────────────────────────────────────────────────
_t_section "load_ini — sections"
ab::config::clear
ab::config::load_ini "${_CFG_TMP}/sample.ini"

_t_eq "$(ab::config::get host database)" "127.0.0.1" "ini db host"
_t_eq "$(ab::config::get port database)" "3306" "ini db port"
_t_eq "$(ab::config::get name database)" "testdb" "ini db name"
_t_eq "$(ab::config::get driver cache)" "redis" "ini cache driver"
_t_eq "$(ab::config::get ttl cache)" "3600" "ini cache ttl"
_t_eq "$(ab::config::get version app)" "1.2.3" "ini app version"
_t_eq "$(ab::config::get global_key)" "global_value" "ini flat key"

# ────────────────────────────────────────────────────────────────────────────
_t_section "sections"
secs="$(ab::config::sections)"
_t_contains "${secs}" "database" "sections: database"
_t_contains "${secs}" "cache" "sections: cache"
_t_contains "${secs}" "app" "sections: app"

# ────────────────────────────────────────────────────────────────────────────
_t_section "keys with section filter"
db_keys="$(ab::config::keys database)"
_t_contains "${db_keys}" "host" "db keys: host"
_t_contains "${db_keys}" "port" "db keys: port"
_t_contains "${db_keys}" "name" "db keys: name"

# ────────────────────────────────────────────────────────────────────────────
_t_section "count with section"
_t_eq "$(ab::config::count database)" "4" "db section count=4"
_t_eq "$(ab::config::count cache)" "3" "cache section count=3"

# ────────────────────────────────────────────────────────────────────────────
_t_section "load_kv"
ab::config::clear
ab::config::load_kv "${_CFG_TMP}/sample.kv"
_t_eq "$(ab::config::get name)" "AstraBash" "kv name"
_t_eq "$(ab::config::get version)" "2.0.0" "kv version"
_t_eq "$(ab::config::get author)" "shell" "kv author"

# ────────────────────────────────────────────────────────────────────────────
_t_section "load auto-detect"
ab::config::clear
ab::config::load "${_CFG_TMP}/sample.env"
_t_eq "$(ab::config::get DB_HOST)" "localhost" "auto-detect env"

ab::config::clear
ab::config::load "${_CFG_TMP}/sample.ini"
_t_eq "$(ab::config::get host database)" "127.0.0.1" "auto-detect ini"

# ────────────────────────────────────────────────────────────────────────────
_t_section "merge"
ab::config::clear
ab::config::load_ini "${_CFG_TMP}/sample.ini"
ab::config::merge "database" "cache"
_t_eq "$(ab::config::get host cache)" "127.0.0.1" "merge: host copied"
_t_eq "$(ab::config::get driver cache)" "redis" "merge: original preserved"

# ────────────────────────────────────────────────────────────────────────────
_t_section "export"
ab::config::clear
ab::config::load_env "${_CFG_TMP}/sample.env"
ab::config::export "" "TESTPFX_"
_t_eq "${TESTPFX_DB_HOST:-}" "localhost" "export TESTPFX_DB_HOST"
_t_eq "${TESTPFX_APP_ENV:-}" "production" "export TESTPFX_APP_ENV"

# ────────────────────────────────────────────────────────────────────────────
_t_section "write_env"
ab::config::clear
ab::config::set KEY_A "alpha"
ab::config::set KEY_B "beta value"
ab::config::write_env "${_CFG_TMP}/out.env"
written="$(cat "${_CFG_TMP}/out.env")"
_t_contains "${written}" "KEY_A=alpha" "write_env KEY_A"
_t_contains "${written}" 'KEY_B="beta value"' "write_env KEY_B (spaces → quoted)"

# ────────────────────────────────────────────────────────────────────────────
_t_section "write_ini"
ab::config::clear
ab::config::set host "db.local" "database"
ab::config::set port "5432" "database"
ab::config::set host "redis.local" "cache"
ab::config::write_ini "${_CFG_TMP}/out.ini"
ini_out="$(cat "${_CFG_TMP}/out.ini")"
_t_contains "${ini_out}" "[database]" "write_ini [database]"
_t_contains "${ini_out}" "host = db.local" "write_ini db host"
_t_contains "${ini_out}" "[cache]" "write_ini [cache]"

# ────────────────────────────────────────────────────────────────────────────
_t_section "from_env"
ab::config::clear
AB_TEST_FOO="bar_from_env" AB_TEST_NUM="42" \
  bash -c '
    source "'"${AB_ROOT_DIR}"'/astrabash.sh"
    ab::import config
    ab::config::from_env "AB_TEST_"
    echo "$(ab::config::get FOO):$(ab::config::get NUM)"
  '
# Since from_env runs in current shell with AB_TEST_* already set:
export _TESTENV_ALPHA="valueA"
export _TESTENV_BETA="valueB"
ab::config::from_env "_TESTENV_"
_t_eq "$(ab::config::get ALPHA)" "valueA" "from_env ALPHA"
_t_eq "$(ab::config::get BETA)" "valueB" "from_env BETA"

# ────────────────────────────────────────────────────────────────────────────
_t_section "clear section"
ab::config::clear
ab::config::load_ini "${_CFG_TMP}/sample.ini"
total_before="$(ab::config::count)"
ab::config::clear "database"
total_after="$(ab::config::count)"
diff=$((total_before - total_after))
_t_eq "${diff}" "4" "clear section removes 4 db keys"
_t_eq "$(ab::config::get driver cache)" "redis" "cache section intact after clear"

# ────────────────────────────────────────────────────────────────────────────
_t_section "Module Registration"
_t_true ab::registry::is_loaded "config"
for fn in load load_env load_ini load_kv get set has unset keys sections dump export merge clear write_env write_ini from_env count; do
  ab::compat::function_exists "ab::config::${fn}" &&
    _t_ok "ab::config::${fn} registered" ||
    _t_fail "ab::config::${fn} NOT registered"
done

# ────────────────────────────────────────────────────────────────────────────

# ────────────────────────────────────────────────────────────────────────────
# Regression (2.3.29): inline comments used to truncate values at their
# FIRST space (`val%%[[:space:]]*#*` matched a space, then anything, then
# '#'). The fix strips a comment only where whitespace is ATTACHED to the
# starter and only OUTSIDE the quoted span of a value that opens with a
# quote. Every documented case is asserted against the real parser.
# ────────────────────────────────────────────────────────────────────────────
cat >"${_CFG_TMP}/comments.env" <<'EOF'
# Inline-comment contract (2.3.29)
C1 = hello world
C2 = hello world # comment
C3 = "hello world"  # note
C4 = /a b/c #d
C5 = multi  space  # tail
C6 = value#nospace
C7 = http://x.com/#anchor
C8 = "my #tag"
C9 = it's a # test
C10 = "unterminated # value
C11 = "esc\" quote"  # c
EOF
# C12 needs a literal tab — heredocs above avoid embedded tabs, so append
# this line with printf instead (the adjacency pattern treats tabs as
# whitespace exactly like spaces).
printf 'C12 = tab\tvalue # c\n' >> "${_CFG_TMP}/comments.env"

_t_section "Regression 2.3.29: inline comments (load_env)"
ab::config::clear
ab::config::load_env "${_CFG_TMP}/comments.env"
_t_eq "$(ab::config::get C1)" "hello world" "C1 spaces, no comment → intact"
_t_eq "$(ab::config::get C2)" "hello world" "C2 comment after spaces → value kept"
_t_eq "$(ab::config::get C3)" "hello world" "C3 quoted + comment → unquoted clean"
_t_eq "$(ab::config::get C4)" "/a b/c" "C4 path + comment → value kept"
_t_eq "$(ab::config::get C5)" "multi  space" "C5 double spaces + comment → inner spacing kept"
_t_eq "$(ab::config::get C6)" "value#nospace" "C6 no whitespace before # → '#' is data"
_t_eq "$(ab::config::get C7)" "http://x.com/#anchor" "C7 URL fragment kept"
_t_eq "$(ab::config::get C8)" "my #tag" "C8 '#' inside quotes kept"
_t_eq "$(ab::config::get C9)" "it's a" "C9 mid-value apostrophe hides nothing"
_t_eq "$(ab::config::get C10)" '"unterminated # value' "C10 unterminated quote → whole value literal"
_t_eq "$(ab::config::get C11)" 'esc" quote' "C11 escaped quote survives, comment stripped"
_t_eq "$(ab::config::get C12)" "$(printf 'tab\tvalue')" "C12 tab before comment"

cat >"${_CFG_TMP}/comments.ini" <<'EOF'
[inline]
b1 = hello world ; note
b2 = "a; b"
b3 = "my #tag"
b4 = "hello ; world"  # c
b5 = keep ;nospace
flag: true  # flag
url=http://y/#frag
EOF

_t_section "Regression 2.3.29: inline comments (load_ini)"
ab::config::clear
ab::config::load_ini "${_CFG_TMP}/comments.ini"
_t_eq "$(ab::config::get b1 inline)" "hello world" "b1 ';' comment after spaces → value kept"
_t_eq "$(ab::config::get b2 inline)" "a; b" "b2 ';' inside quotes kept"
_t_eq "$(ab::config::get b3 inline)" "my #tag" "b3 '#' inside quotes kept"
_t_eq "$(ab::config::get b4 inline)" "hello ; world" "b4 quoted ';' + trailing comment"
_t_eq "$(ab::config::get b5 inline)" "keep" "b5 whitespace-adjacent ';' is a comment"
_t_eq "$(ab::config::get flag inline)" "true" "b6 ':' separator + comment"
_t_eq "$(ab::config::get url inline)" "http://y/#frag" "b7 fragment without whitespace kept"

_t_section "Regression: set -e hardening (2.3.10)"

# 1) clear on a section with zero matches used to return 1 (trailing
#    `[[ ]] && unset`) and killed bare callers under set -e.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import config >/dev/null 2>&1
  ab::config::set a 1
  ab::config::set b 2
  ab::config::clear nosuchsec
  echo ALIVE
' 2>/dev/null)"
_t_eq "${_T_R}" "ALIVE" "clear zero-match section survives set -e"

# 2) export with an invalid identifier key (from arbitrary files) used to
#    kill callers under set -e; now warn+skip, valid keys still export.
_T_R="$(bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import config >/dev/null 2>&1
  ab::config::set "my-key" v1
  ab::config::set "good_key" v2
  ab::config::export "" "T2_"
  printf "%s|%s" "ALIVE" "${T2_good_key:-}"
' 2>/dev/null)"
_t_eq "${_T_R}" "ALIVE|v2" "export invalid identifier survives set -e"

# 3) write_env auto-creates the target directory (store::set convention).
ab::config::set cfg_a 1
ab::config::write_env "${_CFG_TMP}/newdir/sub/x.env"
[[ -s "${_CFG_TMP}/newdir/sub/x.env" ]] && _t_ok "write_env creates missing directories" || _t_fail "write_env dir creation" "file" "missing"

# 4) write_env to an impossible target returns rc=1 cleanly (no abort).
_CFG_BAD_RC=0
ab::config::write_env "/dev/null/nope/x.env" >/dev/null 2>&1 || _CFG_BAD_RC=$?
_t_eq "${_CFG_BAD_RC}" "1" "write_env impossible target rc=1"

# 5) write_ini auto-creates directories too.
ab::config::write_ini "${_CFG_TMP}/newdir/sub/y.ini"
[[ -s "${_CFG_TMP}/newdir/sub/y.ini" ]] && _t_ok "write_ini creates missing directories" || _t_fail "write_ini dir creation" "file" "missing"

printf "\n── Results ──\n"
printf "  Passed:  %d\n" "${_t_pass}"
printf "  Failed:  %d\n" "${_t_fail}"
[[ "${_t_fail}" -eq 0 ]]
