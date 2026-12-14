#!/usr/bin/env bash
# =============================================================================
# verify_log_doc.sh — execute every claim of docs/api/modules/log.md
# before it is published. Each check prints PASS/FAIL; exit 1 on any FAIL.
# Run: bash scripts/verify_log_doc.sh
# =============================================================================
set -u
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PASS=0
FAIL=0
_tmp="$(mktemp -d /tmp/ab_verify_log.XXXXXX)"
trap 'rm -rf "$_tmp" 2>/dev/null' EXIT

ok()   { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; }
has()  { # name needle haystack
  if [[ "$3" == *"$2"* ]]; then ok "$1"; else bad "$1" "wanted [$(printf %q "$2")] got [$(printf %q "$3")]"; fi
}
lacks() {
  if [[ "$3" != *"$2"* ]]; then ok "$1"; else bad "$1" "unwanted [$(printf %q "$2")] present"; fi
}
eq() {
  if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1" "wanted [$(printf %q "$2")] got [$(printf %q "$3")]"; fi
}
rc() { # name expected_rc cmd...
  local name="$1" want="$2"; shift 2
  "$@" >/dev/null 2>&1; local got=$?
  if [[ "$got" == "$want" ]]; then ok "$1"; else bad "$name" "wanted rc=$want got rc=$got"; fi
}

reset_log() {
  ab::log::set_level INFO
  ab::log::set_format text
  ab::log::enable_timestamps
  ab::log::disable_color
  ab::log::set_file ""
  _AB_LOG_PREFIX=""
}

# --- boot (quiet) ------------------------------------------------------------
export AB_BOOT_MODE="fast"
export AB_PLUGINS_ENABLED=0
# shellcheck source=astrabash.sh
source ./astrabash.sh
ab::import log

# =============================================================================
_t() { printf '\n== %s ==\n' "$1"; }

# --- 1. default state ---------------------------------------------------------
_t "default level is INFO"
reset_log
eq "get_level default" "INFO" "$(ab::log::get_level)"
out="$(ab::log::debug "hidden by default"; ab::log::info "visible by default")"
lacks "debug hidden at INFO" "hidden" "$out"
has  "info shown at INFO"  "visible by default" "$out"

# --- 2. set_level / get_level -------------------------------------------------
_t "set_level / get_level"
reset_log
ab::log::set_level DEBUG
eq "set_level DEBUG"   "DEBUG" "$(ab::log::get_level)"
ab::log::set_level warn     # lowercase accepted
eq "lowercase accepted" "WARN" "$(ab::log::get_level)"
out="$(ab::log::set_level bogus 2>&1 1>/dev/null)"
has "invalid level warns"   "[log] WARN: invalid log level: bogus" "$out"
eq "invalid level keeps old" "WARN" "$(ab::log::get_level)"
ab::log::set_level FATAL
eq "set_level FATAL" "FATAL" "$(ab::log::get_level)"

# --- 3. streams ----------------------------------------------------------------
_t "streams: debug/info -> stdout, warn/error -> stderr"
reset_log
out="$(ab::log::info  "to-stdout")"
has "info on stdout" "to-stdout" "$out"
out="$(ab::log::warn "to-stderr" 2>&1 1>/dev/null)"
has "warn on stderr" "to-stderr" "$out"
out="$(ab::log::error "to-stderr2" 2>&1 1>/dev/null)"
has "error on stderr" "to-stderr2" "$out"

# --- 4. fatal exits 1 -----------------------------------------------------------
_t "fatal emits FATAL then exits 1"
cat >"${_tmp}/fatal.sh" <<'EOF'
set -euo pipefail
AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
source "$1/astrabash.sh"
ab::import log
ab::log::info "before-fatal"
ab::log::fatal "cannot continue"
EOF
out="$(bash "${_tmp}/fatal.sh" "$PWD" 2>&1)"; got_rc=$?
eq "fatal exit code" "1" "$got_rc"
has "fatal line on stderr" "FATAL cannot continue" "$out"
has "fatal killed caller" "before-fatal" "$out"

# --- 5. text format / timestamps -------------------------------------------------
_t "text format and timestamps"
reset_log
out="$(ab::log::info "plain line")"
has "text has level"      "INFO plain line"   "$out"
has "text has timestamp"  "T" "$out"          # e.g. 2026-12-15T03:00:00
ab::log::disable_timestamps
out="$(ab::log::info "no-ts line")"
eq "timestamps removed" "INFO no-ts line" "$out"
ab::log::enable_timestamps
out="$(ab::log::info "ts back")"
has "timestamps restored" "T" "$out"

# --- 6. prefix -------------------------------------------------------------------
_t "prefix via _AB_LOG_PREFIX"
reset_log
_AB_LOG_PREFIX="[deploy] "
out="$(ab::log::info "starting")"
has "prefix prepended" "INFO [deploy] starting" "$out"
reset_log

# --- 7. json format ----------------------------------------------------------------
_t "json format"
reset_log
ab::log::set_format json
out="$(ab::log::info "Backup complete")"
has "json level" '"level":"INFO"' "$out"
has "json msg"   '"msg":"Backup complete"' "$out"
has "json ts key" '"ts":"' "$out"
out="$(ab::log::info "quote \" and backslash \\ inside")"
has "json escapes quote"    "$(printf '\\"')" "$out"
has "json escapes backslash" "$(printf '\\\\')" "$out"
ab::log::disable_timestamps
out="$(ab::log::info "no ts")"
has "json keeps ts key" '"ts":""' "$out"
ab::log::enable_timestamps
reset_log

# --- 8. structured format -----------------------------------------------------------
_t "structured format"
reset_log
ab::log::set_format structured
out="$(ab::log::info "structured line")"
eq "structured layout" "level=INFO msg=\"structured line\"" "${out#ts=* }"
reset_log

# --- 9. structured fields ------------------------------------------------------------
_t "ab::log::structured k=v fields"
reset_log
out="$(ab::log::structured INFO "Backup done" bytes=34359738368 duration=41s)"
has "fields appended" "INFO Backup done bytes=34359738368 duration=41s" "$out"

# --- 10. set_file ---------------------------------------------------------------------
_t "set_file writes plain lines"
reset_log
ab::log::set_file "${_tmp}/logs/app.log"   # parent dir auto-created
[[ -d "${_tmp}/logs" ]] && ok "parent dir created" || bad "parent dir created" "missing"
ab::log::set_level INFO
ab::log::debug "file-debug"          # below level: filtered everywhere
ab::log::info  "file-info"
ab::log::warn  "file-warn"
file_out="$(cat "${_tmp}/logs/app.log")"
lacks "debug filtered (level INFO)" "file-debug" "$file_out"
has  "info in file"   "INFO file-info" "$file_out"
has  "warn in file"   "WARN file-warn" "$file_out"

# --- 11. rotate -------------------------------------------------------------------------
_t "rotate"
reset_log
ab::log::set_file "${_tmp}/rot/app.log"
dd if=/dev/zero of="${_tmp}/rot/app.log" bs=1 count=2000 2>/dev/null
out="$(ab::log::rotate 1000 2>&1)"
has "rotate message" "Log rotated:" "$out"
backups="$(find "${_tmp}/rot" -name '*.bak' | wc -l | tr -d ' ')"
eq "backup created" "1" "$backups"
out2="$(ab::log::rotate 10485760)"
lacks "no rotate under limit" "Log rotated" "$out2"

# --- 12. audit ---------------------------------------------------------------------------
_t "audit bypasses level"
reset_log
ab::log::set_level FATAL
out="$(ab::log::audit "config_changed key=timeout")"
has "audit printed at any level" "AUDIT " "$out"
has "audit has user"  "user=" "$out"
has "audit payload"   "config_changed key=timeout" "$out"
ab::log::set_file "${_tmp}/logs/audit.log"
ab::log::audit "second_audit_entry"
has "audit written to file" "AUDIT " "$(cat "${_tmp}/logs/audit.log")"
has "audit payload in file" "second_audit_entry" "$(cat "${_tmp}/logs/audit.log")"
reset_log

# --- 13. trace ----------------------------------------------------------------------------
_t "trace only at DEBUG, shows call chain"
reset_log
out="$(ab::log::trace "not visible at INFO")"
eq "trace silent at INFO" "" "$out"
ab::log::set_level DEBUG
out="$(ab::log::trace "chain")"
has "trace visible at DEBUG" "TRACE" "$out"
has "trace shows caller (main)" "TRACE → main: chain" "$out"
_t_caller() { ab::log::trace "inside"; }
out="$(_t_caller)"
has "trace shows function chain" "TRACE → _t_caller → main: inside" "$out"
ab::log::set_level INFO

# --- 14. flush is a no-op -------------------------------------------------------------------
_t "flush no-op"
reset_log
rc "flush rc=0" 0 ab::log::flush

# --- 15. color control ------------------------------------------------------------------------
_t "enable_color forces ANSI even when piped"
reset_log
out="$(ab::log::enable_color; ab::log::info "colored")"
has "forced ANSI escape" $'\033[' "$out"
ab::log::disable_color
out="$(ab::log::info "plain again")"
lacks "disable_color removes ANSI" $'\033[' "$out"

# --- 16. dead env vars are NOT read ------------------------------------------------------------
_t "AB_LOG_LEVEL / AB_LOG_FILE are not read by the module"
reset_log
export AB_LOG_LEVEL=debug
out="$(ab::log::debug "still filtered")"
eq "env AB_LOG_LEVEL ignored" "" "$out"
unset AB_LOG_LEVEL
export AB_LOG_FILE="${_tmp}/never.log"
ab::log::info "no env file"
[[ -e "${_tmp}/never.log" ]] && bad "env AB_LOG_FILE ignored" "file created" || ok "env AB_LOG_FILE ignored"
unset AB_LOG_FILE

# --- 17. ghosts do not exist --------------------------------------------------------------------
_t "ghost functions are absent"
for g in success section step field push_context pop_context is_debug at_level; do
  if declare -F "ab::log::${g}" >/dev/null; then bad "ab::log::${g} absent" "exists!"; else ok "ab::log::${g} absent"; fi
done

# --- summary -------------------------------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
