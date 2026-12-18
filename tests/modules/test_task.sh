#!/usr/bin/env bash
# =============================================================================
# Test Suite: task module
# =============================================================================
#
# IMPORTANT: Do NOT call ab::task::run_async via command substitution:
#   BAD:  TID="$(ab::task::run_async sleep 5)"
#   GOOD: ab::task::run_async sleep 5; TID="${_AB_TASK_LAST_ID}"
#
# Reason: bash's $() waits for ALL background jobs inside the subshell before
# returning, which defeats the purpose of async execution.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import task

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local n="$1"
  shift
  if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_false() {
  local n="$1"
  shift
  if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ---------------------------------------------------------------------------
_t_hdr "Synchronous run"

RESULT="$(ab::task::run printf '%s' hello)"
_t_eq "sync run: captures output" "hello" "${RESULT}"

RC=0
ab::task::run true || RC=$?
_t_eq "sync run: true returns 0" "0" "${RC}"

RC=0
ab::task::run false 2>/dev/null || RC=$?
[[ "${RC}" -ne 0 ]] && _t_ok "sync run: false returns non-0" || _t_fail "sync run: false returns non-0"

# ---------------------------------------------------------------------------
_t_hdr "Configuration"

ab::task::set_max_jobs 8
_t_eq "set_max_jobs" "8" "$(ab::task::get_max_jobs)"
ab::task::set_max_jobs 4

# ---------------------------------------------------------------------------
_t_hdr "Async run"

# Use direct call + _AB_TASK_LAST_ID — never use TID=$(run_async ...) because
# bash $() waits for background jobs before returning.
ab::task::run_async sleep 2
TID="${_AB_TASK_LAST_ID}"
[[ -n "${TID}" ]] && _t_ok "run_async returns task ID: ${TID}" || _t_fail "run_async returns task ID"
_t_true "is_running: task is running" ab::task::is_running "${TID}"
ab::task::wait "${TID}"
_t_true "is_done after wait" ab::task::is_done "${TID}"
EC="$(ab::task::exit_code "${TID}")"
_t_eq "exit_code: 0 for sleep" "0" "${EC}"

# ---------------------------------------------------------------------------
_t_hdr "Task output capture"

ab::task::run_async printf '%s' "captured_output"
TID2="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID2}"
OUTPUT="$(ab::task::output "${TID2}")"
_t_eq "output captured" "captured_output" "${OUTPUT}"

RESULT2="$(ab::task::result "${TID2}")"
_t_eq "result == output" "captured_output" "${RESULT2}"

# ---------------------------------------------------------------------------
_t_hdr "Failed task"

ab::task::run_async false
TID3="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID3}" 2>/dev/null || true
_t_true "is_failed: false task" ab::task::is_failed "${TID3}"
EC3="$(ab::task::exit_code "${TID3}")"
[[ "${EC3}" -ne 0 ]] && _t_ok "exit_code non-0 for failed task: ${EC3}" || _t_fail "exit_code non-0"

# ---------------------------------------------------------------------------
_t_hdr "Parallel run"

CMDS=("printf '%s' a" "printf '%s' b" "printf '%s' c")
ab::task::run_parallel --jobs 3 "${CMDS[@]}" 2>/dev/null
_t_ok "parallel run completed without error"

# ---------------------------------------------------------------------------
_t_hdr "Callbacks"

_CALLBACK_FIRED=0
_test_done_cb() { _CALLBACK_FIRED=1; }
ab::task::run_async --done _test_done_cb printf '%s' x
TID4="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID4}"
_t_eq "on_complete callback fired" "1" "${_CALLBACK_FIRED}"

_FAIL_CB_FIRED=0
_test_fail_cb() { _FAIL_CB_FIRED=1; }
ab::task::run_async --fail _test_fail_cb false
TID5="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID5}" 2>/dev/null || true
_t_eq "on_fail callback fired" "1" "${_FAIL_CB_FIRED}"

# ---------------------------------------------------------------------------
_t_hdr "Map / filter / reduce"

_double() { printf '%d' $(($1 * 2)); }
RESULT="$(_double 5)"
_t_eq "map helper works: double(5)" "10" "${RESULT}"

_is_even() { (($1 % 2 == 0)); }
EVENS="$(ab::task::filter _is_even 1 2 3 4 5 6)"
[[ "${EVENS}" == *"2"* && "${EVENS}" == *"4"* && "${EVENS}" == *"6"* ]] &&
  _t_ok "filter: keeps evens" || _t_fail "filter: keeps evens"
[[ "${EVENS}" != *"1"* && "${EVENS}" != *"3"* ]] &&
  _t_ok "filter: removes odds" || _t_fail "filter: removes odds"

_add() { printf '%d' $(($1 + $2)); }
SUM="$(ab::task::reduce _add 0 1 2 3 4 5)"
_t_eq "reduce: sum 0..5" "15" "${SUM}"

# ---------------------------------------------------------------------------
_t_hdr "Unique task IDs (regression: subshell counter)"

# The documented pattern TID="$(ab::task::run_async ...)" runs inside a
# command-substitution subshell. The counter used to be in-memory only, so
# EVERY task minted the same id "task_1" and their status/rc/output files
# collided. Regression: ids captured via $() must be unique and concurrent
# tasks must keep separate status files.
A="$(ab::task::run_async sleep 0.15)"
B="$(ab::task::run_async sleep 0.15)"
C="$(ab::task::run_async sleep 0.15)"
[[ -n "${A}" && -n "${B}" && -n "${C}" && "${A}" != "${B}" && "${B}" != "${C}" && "${A}" != "${C}" ]] &&
  _t_ok "ids unique across \$() calls: ${A} ${B} ${C}" ||
  _t_fail "ids unique across \$() calls" "${A} ${B} ${C} distinct" "${A} ${B} ${C}"

ab::task::wait_all
_t_true "wait_all: all three finished" ab::task::is_done "${A}"
_t_true "wait_all: B done" ab::task::is_done "${B}"
_t_true "wait_all: C done" ab::task::is_done "${C}"

# ---------------------------------------------------------------------------
_t_hdr "Robustness: reduce propagates callback failure (v2.3.6)"
# Regression: a failing callback used to abort the caller's whole script
# under set -e before reduce could print the accumulator or return. Now the
# rc propagates as reduce's rc and the last accumulator is still printed.

_rb_combine() { # fails (rc=3) when the ITEM is "boom" (2nd callback call)
  if [[ "${2}" == "boom" ]]; then printf '%s' "${1}-${2}"; return 3; fi
  printf '%s' "${1}-${2}"
}
out="$(ab::task::reduce _rb_combine start a boom b)" && rb_rc=0 || rb_rc=$?
_t_eq "reduce: rc propagated on callback failure" "3" "${rb_rc}"
_t_eq "reduce: accumulator still printed" "start-a-boom" "${out}"
_rb_sum() { printf '%d' "$(($1 + $2))"; }
out="$(ab::task::reduce _rb_sum 0 1 2 3)" && rb_ok_rc=0 || rb_ok_rc=$?
_t_eq "reduce: healthy run rc=0" "0" "${rb_ok_rc}"
_t_eq "reduce: healthy sum" "6" "${out}"

# ---------------------------------------------------------------------------
_t_hdr "Robustness: throttle degrades on invalid rate (v2.3.6)"
# Regression: awk "1.0/${rate}" aborted the caller's script under set -e
# when the rate was 0, empty, or non-numeric. Now: warn on stderr,
# delay=0, rc=0 — the pipeline keeps running.
_tb_hit=0
_tb_fn() { _tb_hit=$((_tb_hit + 1)); }
ab::task::throttle 0 _tb_fn item1 item2 && th_rc0=0 || th_rc0=$?
_t_eq "throttle: rate=0 rc=0 (no abort)" "0" "${th_rc0}"
_t_eq "throttle: rate=0 items still processed" "2" "${_tb_hit}"
ab::task::throttle abc _tb_fn item3 && th_rc1=0 || th_rc1=$?
_t_eq "throttle: non-numeric rate rc=0 (no abort)" "0" "${th_rc1}"
_t_eq "throttle: non-numeric rate items processed" "3" "${_tb_hit}"
ab::task::throttle "" _tb_fn item4 && th_rc2=0 || th_rc2=$?
_t_eq "throttle: empty rate rc=0 (no abort)" "0" "${th_rc2}"
ab::task::throttle 0.5 _tb_fn item5 && th_rc3=0 || th_rc3=$?
_t_eq "throttle: fractional rate works" "0" "${th_rc3}"
_t_eq "throttle: fractional rate items processed (cumulative)" "5" "${_tb_hit}"

# ---------------------------------------------------------------------------
_t_hdr "counter: atomic mkdir lock for parallel spawning (2.3.8)"

# Pre-fix, the file counter had no lock; the documented pattern
#   ab::task::run_async ... &
# could race between concurrent subshells and mint duplicate ids.
# mkdir(2) is atomic, so exactly one contender wins.

# 1) A foreign lock holder is NOT stolen: new_id degrades after a bounded
#    wait and still mints an id, leaving the foreign lock in place.
_ab_foreign_lock="${_AB_TASK_TMPDIR}/.counter.lock.d"
mkdir -p "${_ab_foreign_lock}"
_ab_task_new_id
_t_eq "counter: id minted under foreign lock" "yes" \
  "$( [[ "${_AB_TASK_NEW_ID}" =~ ^task_[0-9]+$ ]] && echo yes || echo no )"
_t_true "counter: foreign lock dir preserved (not stolen)" test -d "${_ab_foreign_lock}"
rmdir "${_ab_foreign_lock}"

# 1b) 2.3.17 regression: a DEAD holder is recovered via the claim protocol
#    (atomic rename → re-verify inside the tomb → remove) — the runtime/
#    lock.sh 2.3.16 pattern backported to the task counter. After recovery
#    the winner mints the id and cleans up, and NO .dead.* tombstone is
#    left orphaned in the tmpdir.
_claim_lock="${_AB_TASK_TMPDIR}/.counter.lock.d"
mkdir -p "${_claim_lock}"
printf '%s' "999999" >"${_claim_lock}/pid"
_ab_task_new_id
_t_eq "counter: id minted past dead holder (claim protocol)" "yes" \
  "$( [[ "${_AB_TASK_NEW_ID}" =~ ^task_[0-9]+$ ]] && echo yes || echo no )"
_t_false "counter: recovered dead-holder dir removed by winner" test -d "${_claim_lock}"
_ab_leftover_tomb="no"
for _d in "${_AB_TASK_TMPDIR}"/.counter.lock.d.dead.*; do
  [[ -d "${_d}" ]] && _ab_leftover_tomb="yes"
done
_t_eq "counter: no orphan tombstone left after claim" "no" "${_ab_leftover_tomb}"

# 2) Sequential minting increments the file counter by the number of calls.
_counter_before="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
_ab_task_new_id
_ab_task_new_id
_counter_after="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
_t_eq "counter: sequential calls increment by 2" "$(( ${_counter_before} + 2 ))" "${_counter_after}"

# 3) The documented parallel pattern: 10 spawns from the same shell at
#    once — every id unique, counter file == 10.
#    (run_async prints ids WITHOUT a trailing newline, so each spawn
#    writes to its own file and the ids are collected into an array.)
_conc_dir="${_AB_TASK_TMPDIR}/conc.$$"
mkdir -p "${_conc_dir}"
for _i in 1 2 3 4 5 6 7 8 9 10; do
  ab::task::run_async true >"${_conc_dir}/${_i}" 2>/dev/null &
done
wait
_conc_all=()
for _f in "${_conc_dir}"/*; do
  _conc_all+=("$( <"${_f}" )")
done
_t_eq "counter: 10 parallel spawns produce 10 ids" "10" "${#_conc_all[@]}"
_t_eq "counter: all 10 parallel ids are unique" "10" \
  "$( printf '%s\n' "${_conc_all[@]}" | sort -u | wc -l | tr -d ' ' )"
rm -rf "${_conc_dir}"

# 4) 2.3.15 regression: a LIVE (merely slow) holder must be waited for,
#    not degraded past. The old 250ms budget let a loaded runner mint a
#    duplicate id while the holder was still mid-increment.
_slow_lock="${_AB_TASK_TMPDIR}/.counter.lock.d"
_counter_before="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
mkdir "${_slow_lock}" 2>/dev/null || true
( sleep 0.15; rm -rf "${_slow_lock}" ) 2>/dev/null &
_slow_t0="${EPOCHREALTIME:-${SECONDS}}"
_ab_task_new_id
_slow_t1="${EPOCHREALTIME:-${SECONDS}}"
# elapsed in seconds (EPOCHREALTIME is "sec.usec"; awk handles the
# floats natively — no python3 dependency in the suite)
if [[ "${EPOCHREALTIME:-}" != "" ]]; then
  _slow_elapsed="$(awk -v a="${_slow_t0}" -v b="${_slow_t1}" 'BEGIN{print b - a}')"
  _slow_waited="$(awk -v e="${_slow_elapsed}" 'BEGIN{print (e >= 0.1) ? "yes" : "no"}')"
else
  _slow_waited="yes" # SECONDS granularity too coarse; skip strictness
fi
_t_eq "counter: waits for a live slow holder (>=0.1s)" "yes" "${_slow_waited}"
_counter_after="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
_t_eq "counter: slow holder path increments exactly once" "$(( ${_counter_before} + 1 ))" "${_counter_after}"

# 5) 2.3.15 regression: a DEAD holder's lock dir must be stolen (not
#    waited out, not degraded).
_dead_dir="${_AB_TASK_TMPDIR}/.counter.lock.d"
mkdir "${_dead_dir}" 2>/dev/null || true
printf '%d' 999999999 >"${_dead_dir}/pid" 2>/dev/null || true
_counter_before="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
_ab_task_new_id
_counter_after="$(cat "${_AB_TASK_TMPDIR}/.counter" 2>/dev/null || printf '0')"
_t_eq "counter: dead holder stolen, id minted" "$(( ${_counter_before} + 1 ))" "${_counter_after}"
_t_false "counter: dead holder lock dir removed after steal" test -d "${_dead_dir}"

# ---------------------------------------------------------------------------
_t_hdr "fingerprint: own starttime is genuinely ours (2.3.26)"

# Root cause of the once-observed "counter: all 10 parallel ids are unique
# expected=10 got=9": the holder fingerprint was consumed through a command
# substitution, whose fork reads ITS OWN /proc/self — a FOREIGN process's
# starttime. Under load the fork crosses a 10 ms scheduler tick from the
# caller, contenders compare the record against the live holder's real
# /proc/<pid>/stat, judge a LIVE holder dead, and the claim protocol
# destroys a live lock — two contenders inside the counter critical
# section at once mint the same id. Reproduced 4/40 batches before the
# fix; deterministic afterwards. Regression pins (both deterministic):
# 1) the fingerprint equals the process's TRUE starttime read by
#    addressing /proc/<pid> EXPLICITLY (a substitution is harmless when
#    the pid is spelled out — the fork cannot change the target pid):
_ab_task_own_starttime
_fp="${_AB_TASK_OWN_STARTTIME}"
# Ground truth: address /proc/<pid> EXPLICITLY with a pid captured OUTSIDE
# any command substitution — ${BASHPID} expanded INSIDE "$( … )" would be
# the transient fork's own pid (its starttime is milliseconds later), which
# is exactly the false-dead class this section pins.
_ab_fp_pid="${BASHPID:-${$}}"
_true_raw="$(cat "/proc/${_ab_fp_pid}/stat" 2>/dev/null || printf '')"
_true_start="$(printf '%s' "${_true_raw##*) }" | awk '{print $20}')"
_t_eq "fingerprint: recorded starttime == true /proc/<pid> starttime" \
  "${_true_start}" "${_fp}"
# ...and the record must name OUR pid, not a transient fork's:
_t_eq "fingerprint: ground-truth pid is this shell" \
  "${_ab_fp_pid}" "$(printf '%s' "${_true_raw%% *}")"
# 2) therefore a LIVE holder carrying that record is never judged dead:
_t_true "fingerprint: live self recognized as holder" \
  _ab_task_record_is_holder "${BASHPID}:${_fp}"

# ---------------------------------------------------------------------------
_t_hdr "Cleanup"

ab::task::cleanup
_t_ok "cleanup ran without error"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
