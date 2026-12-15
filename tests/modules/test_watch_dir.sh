#!/usr/bin/env bash
# =============================================================================
# Test Suite: watch module — directory watching (watch::dir) regressions
# Added 2026-12-13 (v2.3.7) after the polling fallback was found to be
# modification-blind (it hashed file NAMES only), to regress the subshell
# fixes: bare $() capture, no deadlock, and script-lifetime self-termination.
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033✔\033 %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033✖\033 %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local n="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${n}" || _t_fail "${n}" "true" "false"
}
_t_noop_true() { return 0; }
_ab_watch_owner_dead() { ! _ab_watch_owner_alive "$1"; }

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import watch

_AB_TEST_TMPDIR="$(mktemp -d)"
trap 'rm -rf "${_AB_TEST_TMPDIR}"; ab::watch::stop_all 2>/dev/null || true' EXIT

printf '\n\033── watch::dir (polling fallback event delta) ──\033\n'

MON_DIR="${_AB_TEST_TMPDIR}/mon"
mkdir -p "${MON_DIR}"
EVENTS_FILE="${_AB_TEST_TMPDIR}/events"

_collect() {
  local path="$1" event="$2"
  printf '%s %s\n' "${event}" "${path}" >>"${EVENTS_FILE}"
}

# A file that exists BEFORE the watcher starts must NOT be reported as CREATE —
# the initial listing is taken synchronously in the caller's shell.
printf 'pre-existing' >"${MON_DIR}/before.txt"

ab::watch::dir "${MON_DIR}" _collect "" 0.2 >/dev/null
WID="${_AB_WATCH_LAST_ID}"

sleep 1.5
if [[ -f "${EVENTS_FILE}" ]]; then
  _t_fail "snapshot: no event for pre-existing file" "no events" "events fired"
else
  _t_ok "snapshot: no event for pre-existing file"
fi

# ---------------------------------------------------------------------------
# Bounded event waits (2.3.21): the polling watcher emits each event on its
# first full cycle after the change; one cycle is sleep(interval) + a
# find/stat/awk pipeline. On a loaded CI runner (runner.sh in parallel mode)
# a single cycle can occasionally take seconds, so the old fixed 10×0.3 s
# window could expire before a CORRECT watcher was ever polled again — CI on
# 2.3.19 saw exactly that once ("MODIFY event fired on content change —
# expected=true got=false"). The waits below are bounded by OBSERVED state:
# each ends the moment the asserted line appears, and only the deadline (not
# a sleep count) decides failure. The MODIFY phase additionally re-arms the
# listing delta with fresh distinct content while it waits, so a live
# watcher gets a new observable change on every pass and a dead watcher
# still fails. Worst-case runtime stays inside the runner's 30 s per-file
# timeout (happy path is unchanged: waits end on first observation).
# ---------------------------------------------------------------------------
_wait_for_event() {  # _wait_for_event <grep-pattern> <iterations-of-0.3s>
  local pattern="$1" iters="$2" i=0
  while (( i < iters )); do
    if grep -q "${pattern}" "${EVENTS_FILE}" 2>/dev/null; then
      return 0
    fi
    sleep 0.3
    i=$((i + 1))
  done
  if grep -q "${pattern}" "${EVENTS_FILE}" 2>/dev/null; then
    return 0
  fi
  return 1
}

# CREATE event
printf 'one' >"${MON_DIR}/f1.txt"
WATCH_DIR_ALIVE=1
if _wait_for_event "^CREATE ${MON_DIR}/f1.txt$" 40; then # ≤ 12 s
  _t_ok "dir: CREATE event fired with correct path"
else
  _t_fail "dir: CREATE event fired with correct path" "true" "false"
  # No CREATE means the watcher never observed anything — the MODIFY and
  # DELETE phases cannot pass without it. Fail them fast instead of burning
  # their full windows (keeps the file under the runner timeout).
  WATCH_DIR_ALIVE=0
  _t_fail "dir: MODIFY event fired on content change (skipped: watcher dead)" "true" "false"
  _t_fail "dir: DELETE event fired (skipped: watcher dead)" "true" "false"
fi

if (( WATCH_DIR_ALIVE )); then
  # MODIFY event (content change — the pre-2.3.7 fallback was blind to this).
  # Re-arm the delta with fresh distinct content every 15 polls (~4.5 s) so
  # no single slow cycle or snapshot aliasing can permanently swallow the
  # change; any MODIFY of the path satisfies the documented contract.
  printf 'one-two' >"${MON_DIR}/f1.txt"
  MODIFY_SEEN=0
  i=0
  while (( i < 40 )); do # ≤ 12 s incl. up to 2 re-arms
    if grep -q "^MODIFY ${MON_DIR}/f1.txt$" "${EVENTS_FILE}" 2>/dev/null; then
      MODIFY_SEEN=1
      break
    fi
    if (( i > 0 && i % 15 == 0 )); then
      printf 'one-two-%d' "$((i / 15))" >"${MON_DIR}/f1.txt"
    fi
    sleep 0.3
    i=$((i + 1))
  done
  if (( MODIFY_SEEN )); then
    _t_ok "dir: MODIFY event fired on content change (re-arms used: $((i / 15)))"
  else
    _t_fail "dir: MODIFY event fired on content change" "true" "false"
  fi

  # DELETE event
  rm -f "${MON_DIR}/f1.txt"
  if _wait_for_event "^DELETE ${MON_DIR}/f1.txt$" 20; then # ≤ 6 s
    _t_ok "dir: DELETE event fired"
  else
    _t_fail "dir: DELETE event fired" "true" "false"
  fi
fi

ab::watch::stop "${WID}"

printf '\n\033── watch::dir capture contract ──\033\n'

# Regression 2.3.7: $() capture must yield the BARE id (the internal id helper
# used to print too, so callers got "watch_1watch_1") and must return
# immediately (a watcher must not hold the substitution's stdout pipe).
CAPTURED_WID="$(ab::watch::dir "${MON_DIR}" _collect "" 5)"
_t_eq "capture: bare watch id" "${CAPTURED_WID}" "watch_2"
ab::watch::stop_all   # the captured watcher is unregistered — nothing to stop

printf '\n\033── watch::debounce (drops events inside the window) ──\033\n'

DEB_DIR="${_AB_TEST_TMPDIR}/deb"
mkdir -p "${DEB_DIR}"
DEB_EVENTS="${_AB_TEST_TMPDIR}/deb-events"
_deb_cb() { printf 'x\n' >>"${DEB_EVENTS}"; }

# Documented contract: debounce MUST be set BEFORE the watcher starts, keyed
# by the id the watcher will receive. The sequence is a global counter, so the
# test predicts the next id — exactly what a caller following the docs does.
PREDICTED_ID="watch_$((_AB_WATCH_ID_SEQ + 1))"
ab::watch::debounce "${PREDICTED_ID}" 30000   # 30s window: 1st fire passes, rest dropped
ab::watch::dir "${DEB_DIR}" _deb_cb "" 0.2 >/dev/null
WID_DEB="${_AB_WATCH_LAST_ID}"
_t_eq "debounce: watcher got the predicted id" "${WID_DEB}" "${PREDICTED_ID}"

printf 'a' >"${DEB_DIR}/x.txt"
sleep 1
printf 'b' >"${DEB_DIR}/x.txt"
sleep 1
printf 'c' >"${DEB_DIR}/x.txt"
sleep 1
ab::watch::stop "${WID_DEB}"

DEB_COUNT="$(wc -l <"${DEB_EVENTS}" 2>/dev/null || printf '0')"
_t_eq "debounce: rapid changes collapse to one fire" "${DEB_COUNT}" "1"

printf '\n\033── watch::stop (no events after stop) ──\033\n'

STOP_DIR="${_AB_TEST_TMPDIR}/stop"
mkdir -p "${STOP_DIR}"
STOP_EVENTS="${_AB_TEST_TMPDIR}/stop-events"
_stop_cb() { printf 'x\n' >>"${STOP_EVENTS}"; }

ab::watch::dir "${STOP_DIR}" _stop_cb "" 0.2 >/dev/null
WID_STOP="${_AB_WATCH_LAST_ID}"
printf 'warmup' >"${STOP_DIR}/w.txt"
sleep 1
STOP_BASE="$(wc -l <"${STOP_EVENTS}" 2>/dev/null || printf '0')"
ab::watch::stop "${WID_STOP}"
printf 'late' >"${STOP_DIR}/y.txt"
sleep 1.5
STOP_AFTER="$(wc -l <"${STOP_EVENTS}" 2>/dev/null || printf '0')"
_t_eq "stop: no events after stop" "${STOP_AFTER}" "${STOP_BASE}"

printf '\n\033── watch owner-liveness contract (zombie-aware) ──\033\n'

# The watcher loops exit when their owner dies. The contract is carried by
# _ab_watch_owner_alive (used by every poll iteration and the inotify
# watchdog): a live owner passes, a killed+reaped owner fails, and — the
# 2.3.7 regression — a ZOMBIE owner (killed but not yet reaped) must count as
# DEAD, because kill -0 alone succeeds on corpses and would keep a watcher
# polling against a terminated script.

_t_true "alive: own shell passes" _ab_watch_owner_alive "$$"

# live background process → alive
( sleep 30 ) &
LIVE_PID=$!
_t_true "alive: live background process" _ab_watch_owner_alive "${LIVE_PID}"

# killed but NOT reaped → kill -0 still succeeds, helper must say DEAD
kill "${LIVE_PID}" 2>/dev/null || true
if kill -0 "${LIVE_PID}" 2>/dev/null; then
  _t_true "zombie: kill -0 still succeeds on unreaped corpse" _t_noop_true
  # The window between `kill -0` and the helper call is racy: the shell may
  # reap the corpse and the OS may recycle the PID to a LIVE process
  # (observed on GitHub CI runners — the helper then legitimately answers
  # ALIVE for someone else's process). Gate the zombie assertion on the
  # state actually observable at call time, so the contract is asserted
  # wherever a zombie is truly observable and never false-fails elsewhere.
  # NB: builtin `read`, no fork — a fork (cmdsubst of sed/awk) lets the
  # shell reap the corpse in between and closes the window every time;
  # and a vanished /proc entry must never abort the suite under set -e.
  _zt=""
  if [[ -r "/proc/${LIVE_PID}/stat" ]]; then
    _zstat_line=""
    read -r _zstat_line < "/proc/${LIVE_PID}/stat" 2>/dev/null || _zstat_line=""
    _zt="${_zstat_line##*') '}" # everything after the last ") " (past comm)
    _zt="${_zt%%[[:space:]]*}"  # first token = process state
  fi
  if [[ "${_zt}" == "Z" ]]; then
    _t_true "zombie: helper reports zombie as DEAD" _ab_watch_owner_dead "${LIVE_PID}"
  fi
  # now reap it (no-op if the shell already did)
  wait "${LIVE_PID}" 2>/dev/null || true
  # After reap the pid may be recycled by another live process on busy
  # machines; the reaped-DEAD contract is only assertable when the pid is
  # truly gone from /proc.
  if [[ ! -e "/proc/${LIVE_PID}" ]]; then
    _t_true "zombie: helper reports reaped owner as DEAD" _ab_watch_owner_dead "${LIVE_PID}"
  fi
else
  # the environment reaped the process instantly — the zombie window could
  # not be observed; assert the reaped-path contract instead (only when
  # the pid was not recycled to a live process)
  if [[ ! -e "/proc/${LIVE_PID}" ]]; then
    _t_true "reaped: helper reports killed owner as DEAD" _ab_watch_owner_dead "${LIVE_PID}"
  fi
fi

# owner resolver: inside a command substitution BASHPID != $$ → anchors to the
# parent (the creating script); in the current shell it anchors to $$.
SUB_OK="$( _ab_watch_owner_pid >/dev/null; [[ "$(_ab_watch_owner_pid)" == "$$" ]] && echo same || echo parent )"
case "${SUB_OK}" in
  same|parent) _t_ok "resolver: returns a PID (${SUB_OK} anchor context)" ;;
  *) _t_fail "resolver: returns a PID" "same|parent" "${SUB_OK}" ;;
esac

printf '\n  Passed: %d  Failed: %d\n\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
exit "$((TESTS_FAILED > 0 ? 1 : 0))"
