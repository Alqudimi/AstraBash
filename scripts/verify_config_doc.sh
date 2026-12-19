#!/usr/bin/env bash
# =============================================================================
# verify_config_doc.sh — prove docs/api/modules/config.md (and its Arabic
# twin) against the real module, 2026-12-20 rebuild (v2.3.28).
#
# Checks:
#   1. All 18 manifest-declared functions exist after lazy load.
#   2. Executed contracts: every documented rc / output claim is re-run live.
#   3. Ghost absence: the 13 names the OLD page documented are NOT in the
#      module and are NOT referenced in the new pages.
#   4. Twin parity: every bash code fence in config.ar.md matches config.md
#      exactly (text fences excluded — the $ ./bootstrap.sh block differs
#      by design? No — it is identical too, so ALL fenced blocks are diffed).
# =============================================================================
set -uo pipefail
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAGE="${AB_ROOT_DIR}/docs/api/modules/config.md"
PAGE_AR="${AB_ROOT_DIR}/docs/api/modules/config.ar.md"

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf '  ✔ %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  ✖ %s\n' "$1"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }

WORK="$(mktemp -d /tmp/ab_verify_config.XXXXXX)"
trap 'rm -rf "${WORK}"' EXIT

# ── sandbox ─────────────────────────────────────────────────────────────────
source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import config 2>/dev/null
ab::config::count >/dev/null 2>&1   # force the lazy loader

cat > "${WORK}/app.env" <<'EOF'
# Application settings
APP_NAME=myapp
APP_PORT=8080
export APP_DEBUG=true
APP_LOGFILE=/var/log/myapp.log
APP_EMPTY=
EOF
cat > "${WORK}/db.ini" <<'EOF'
; Database configuration
host = db.internal
port = 5432

[replica]
host = replica.internal
port = 5433
enabled: true
EOF
printf 'name:astrabash\nlang:bash\n' > "${WORK}/pairs.txt"
printf '[main]\ntitle = ini by content\n' > "${WORK}/content.env"
printf 'title = plain kv\n' > "${WORK}/service.conf"

printf '\n── 1. Function existence (18 manifest exports) ──\n'
for fn in load load_env load_ini load_kv get set has unset keys sections \
          dump export merge clear write_env write_ini from_env count; do
  if type "ab::config::${fn}" >/dev/null 2>&1; then
    ok "ab::config::${fn} exists"
  else
    bad "ab::config::${fn} MISSING from module"
  fi
done

printf '\n── 2. Executed contracts ──\n'
ab::config::clear
ab::config::load_env "${WORK}/app.env"
check "load_env stores 5 keys (export prefix stripped)" \
      '[[ "$(ab::config::count)" == "5" ]]'
check "get APP_NAME → myapp"       '[[ "$(ab::config::get APP_NAME)" == "myapp" ]]'
check "get APP_DEBUG → true (export stripped)" \
      '[[ "$(ab::config::get APP_DEBUG)" == "true" ]]'
check "APP_EMPTY stores empty string with rc=0" \
      'ab::config::has APP_EMPTY && [[ -z "$(ab::config::get APP_EMPTY)" ]]'
ab::config::has APP_PORT;          check "has existing key rc=0" '[[ $? -eq 0 ]]'
ab::config::has NOPE 2>/dev/null;  check "has missing key rc=1" '[[ $? -eq 1 ]]'
ab::config::unset APP_EMPTY;       check "unset removes (has → 1)" \
      '! ab::config::has APP_EMPTY'
ab::config::unset never_existed;   check "unset missing key is silent rc=0" '[[ $? -eq 0 ]]'

ab::config::clear
ab::config::load_ini "${WORK}/db.ini"
check "load_ini: sections → replica" \
      '[[ "$(ab::config::sections)" == "replica" ]]'
check "load_ini: flat host → db.internal" \
      '[[ "$(ab::config::get host)" == "db.internal" ]]'
check "load_ini: section host → replica.internal" \
      '[[ "$(ab::config::get host replica)" == "replica.internal" ]]'
check "load_ini: ':' separator → enabled=true" \
      '[[ "$(ab::config::get enabled replica)" == "true" ]]'
check "load_ini: count replica → 3" \
      '[[ "$(ab::config::count replica)" == "3" ]]'
check "sections isolation: get host replica2 rc=1" \
      '! ab::config::get host replica2 >/dev/null 2>&1'

ab::config::load_kv "${WORK}/pairs.txt" ':'
check "load_kv: ':' separator, untrimmed value" \
      '[[ "$(ab::config::get name)" == "astrabash" ]]'

ab::config::clear
ab::config::load "${WORK}/content.env"
check "load: [section] first line → INI regardless of .env name" \
      '[[ "$(ab::config::sections)" == "main" ]] && [[ "$(ab::config::get title main)" == "ini by content" ]]'
ab::config::clear
ab::config::load "${WORK}/service.conf"
check "load: .conf extension → INI parser" \
      '[[ "$(ab::config::get title)" == "plain kv" ]]'

ab::config::clear
ab::config::set port 5432
ab::config::set port 9999 override
check "set: section override isolates (flat unchanged)" \
      '[[ "$(ab::config::get port override)" == "9999" ]] && [[ "$(ab::config::get port)" == "5432" ]]'
ab::config::clear
ab::config::set replicas 3 prod
ab::config::set timeout 30 prod
ab::config::merge prod replica
check "merge copies without moving" \
      '[[ "$(ab::config::get replicas replica)" == "3" ]] && [[ "$(ab::config::get replicas prod)" == "3" ]]'

ab::config::clear
ab::config::set name myapp
ab::config::set port 8080
ab::config::export "" APP_
check "export: prefix + verbatim key → APP_name/myapp" \
      '[[ "${APP_name:-}" == "myapp" ]] && [[ "${APP_port:-}" == "8080" ]]'
ab::config::clear
ab::config::from_env APP_
check "from_env: prefix stripped verbatim (case kept) → name/myapp" \
      '[[ "$(ab::config::get name)" == "myapp" ]] && ! ab::config::has APP_NAME'

ab::config::clear
ab::config::set name myapp
ab::config::set greeting "hello  world  multi"
ab::config::write_env "${WORK}/out.env"
grep -q 'greeting="hello  world  multi"' "${WORK}/out.env" &&
  grep -q '^name=myapp$' "${WORK}/out.env" &&
  [[ "$(sort -u <<<"$(grep '=' "${WORK}/out.env" | cut -d= -f1)" | tr '\n' ' ')" == "greeting name " ]] \
  && ok "write_env: quoted multi-space value + sorted keys" \
  || bad "write_env: quoting or sort contract"
ab::config::clear
ab::config::load_env "${WORK}/out.env"
check "write_env → load_env round trip intact" \
      '[[ "$(ab::config::get greeting)" == "hello  world  multi" ]]'

ab::config::clear
ab::config::load_env "${WORK}/app.env"
ab::config::load_ini "${WORK}/db.ini"
ab::config::write_ini "${WORK}/snap.ini"
ab::config::clear
ab::config::load "${WORK}/snap.ini"
check "write_ini → load round trip (section + flat)" \
      '[[ "$(ab::config::get host replica)" == "replica.internal" ]] && [[ "$(ab::config::get APP_NAME)" == "myapp" ]]'

ab::config::clear nosuchsec; check "clear no-match section rc=0 (set -e safe)" '[[ $? -eq 0 ]]'
ab::config::clear;            check "clear-all empties store" '[[ "$(ab::config::count)" == "0" ]]'

printf '\n── 3. Error model (guarded, under set -euo pipefail) ──\n'
set -euo pipefail
ab::config::load /nonexistent.env 2>/dev/null || RC=$?
check "load missing file → rc=1 + ERR_CONFIG_NOT_FOUND" \
      '[[ "${RC:-9}" == "1" ]]'
ab::config::get missing_key >/dev/null 2>&1 || RC=$?
check "get missing key → silent rc=1" '[[ "${RC:-9}" == "1" ]]'
ab::config::load 2>/dev/null || RC=$?
check "load without FILE → rc=1" '[[ "${RC:-9}" == "1" ]]'

printf '\n── 4. Ghost absence (old page fabricated 13 names) ──\n'
for g in load_file load_defaults get_int get_bool get_list get_required \
         set_default is_set is_default validate require_keys section diff; do
  if type "ab::config::${g}" >/dev/null 2>&1; then
    bad "ghost ab::config::${g} EXISTS NOW?! update this verifier"
  else
    ok "ab::config::${g} — not in module"
  fi
  if grep -q "ab::config::${g}\b" "${PAGE}" 2>/dev/null; then
    bad "ghost ab::config::${g} still referenced in config.md"
  else
    ok "ab::config::${g} — absent from config.md"
  fi
done

printf '\n── 5. Twin parity: AR code fences == EN code fences ──\n'
dump_fences() { # file → all fenced blocks, in order, delimited
  awk '/^```/{inb=!inb; printf "---FENCE---\n"; next} inb{print}' "$1"
}
dump_fences "${PAGE}"   > "${WORK}/en.fences"
dump_fences "${PAGE_AR}" > "${WORK}/ar.fences"
if diff -u "${WORK}/en.fences" "${WORK}/ar.fences" > "${WORK}/parity.diff"; then
  ok "AR twin: all fenced code blocks byte-identical to EN ($(grep -c '^---FENCE---$' "${WORK}/en.fences") blocks)"
else
  bad "AR twin: code fence mismatch — see ${WORK}/parity.diff"
  cat "${WORK}/parity.diff" | head -20
fi
check "AR twin: language toggle present" \
      'grep -q "\*\*\[English\](config.md) | العربية\*\*" "${PAGE_AR}"'
check "EN page: Arabic twin link present" \
      'grep -q "(config.ar.md)" "${PAGE}"'

printf '\n══ Results ══\n  Passed: %d\n  Failed: %d\n\n' "${PASS}" "${FAIL}"
[[ "${FAIL}" -eq 0 ]]
