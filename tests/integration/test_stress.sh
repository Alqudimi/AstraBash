#!/usr/bin/env bash
# runner-timeout: 240
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import str
ab::import math
ab::import arr
ab::import store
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
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "High-volume str operations (1000 iterations)"
ok=1
for i in $(seq 1 1000); do
  result="$(ab::str::trim "  val${i}  ")"
  [[ "${result}" == "val${i}" ]] || {
    ok=0
    break
  }
done
[[ "${ok}" -eq 1 ]] && _t_ok "1000 str::trim iterations correct" || _t_fail "1000 str::trim" "all correct" "some failed"

_t_hdr "Math operations: 500 additions"
sum=0
for i in $(seq 1 100); do
  sum="$(ab::math::add "${sum}" "${i}")"
done
_t_eq "sum 1..100 = 5050" "5050" "${sum}"

_t_hdr "Array: push/pop 200 elements"
declare -a _stress_arr=()
for i in $(seq 1 200); do
  ab::arr::push "_stress_arr" "item${i}"
done
count="$(ab::arr::count "_stress_arr")"
_t_eq "arr: 200 pushed" "200" "${count}"
for i in $(seq 1 100); do
  ab::arr::pop "_stress_arr"
done
count2="$(ab::arr::count "_stress_arr")"
_t_eq "arr: 100 popped, 100 remain" "100" "${count2}"
first="$(ab::arr::first "_stress_arr")"
_t_eq "arr: first element is item1" "item1" "${first}"

_t_hdr "Store: 50 concurrent keys"
ab::store::open "stress_test"
for i in $(seq 1 50); do
  ab::store::set "key${i}" "value${i}" 0 "stress_test"
done
stored_count="$(ab::store::count "stress_test")"
_t_eq "store: 50 keys written" "50" "${stored_count}"
ok=1
for i in $(seq 1 50); do
  v="$(ab::store::get "key${i}" "stress_test")"
  [[ "${v}" == "value${i}" ]] || {
    ok=0
    break
  }
done
[[ "${ok}" -eq 1 ]] && _t_ok "store: all 50 values correct" || _t_fail "store: values" "all correct" "some wrong"
ab::store::destroy "stress_test"

_t_hdr "Parallel tasks: 5 concurrent sleep tasks"
TIDs=()
for i in 1 2 3 4 5; do
  ab::task::run_async sleep 0.3
  TIDs+=("${_AB_TASK_LAST_ID}")
done
for tid in "${TIDs[@]}"; do
  ab::task::wait "${tid}" 2>/dev/null || true
done
all_done=1
for tid in "${TIDs[@]}"; do
  [[ "$(ab::task::status "${tid}")" == "done" ]] || {
    all_done=0
    break
  }
done
[[ "${all_done}" -eq 1 ]] && _t_ok "5 parallel tasks all completed" || _t_fail "parallel tasks" "all done" "some not done"

_t_hdr "Task: output capture under load"
ab::task::run_async bash -c 'for i in 1 2 3 4 5; do printf "%d\n" $i; done'
load_tid="${_AB_TASK_LAST_ID}"
ab::task::wait "${load_tid}"
load_out="$(ab::task::output "${load_tid}")"
line_count="$(printf '%s\n' "${load_out}" | wc -l | tr -d ' ')"
_t_eq "output: 5 lines captured" "5" "${line_count}"

_t_hdr "Events: high-volume emit (100 events)"
_EVT_STRESS_COUNT=0
_stress_evt_handler() { _EVT_STRESS_COUNT=$((_EVT_STRESS_COUNT + 1)); }
ab::events::on "STRESS_EVENT" "_stress_evt_handler"
for i in $(seq 1 100); do
  ab::events::emit "STRESS_EVENT"
done
_t_eq "100 events fired" "100" "${_EVT_STRESS_COUNT}"
ab::events::off "STRESS_EVENT" "_stress_evt_handler"

_t_hdr "Str operations with special chars"
result="$(ab::str::trim "  hello world  ")"
_t_eq "trim with spaces" "hello world" "${result}"
result="$(ab::str::upper "hello")"
_t_eq "upper" "HELLO" "${result}"
result="$(ab::str::replace_all "hello world" "o" "0")"
_t_eq "replace_all" "hell0 w0rld" "${result}"

_t_hdr "Nested module imports under stress"
for i in $(seq 1 20); do
  ab::import str
  ab::import math
  ab::import arr
done
_t_ok "20 repeated imports: no errors"

_t_hdr "Lock mutual exclusion under concurrent writes"
export AB_LOCK_DIR
AB_LOCK_DIR="$(mktemp -d)"
COUNTER_FILE="$(mktemp)"
printf '0' >"${COUNTER_FILE}"
PROCS=5
for _s in $(seq 1 ${PROCS}); do
  (
    export AB_LOCK_DIR
    source "${AB_ROOT_DIR}/runtime/lock.sh"
    # 2.3.29 hardening (mirrors tests/runtime/test_lock.sh): never increment
    # without HOLDING the lock. A timed-out acquire under load used to fall
    # through to an UNLOCKED increment — the CI "5 concurrent writers" flake
    # ("release refused ... token=mismatch" warnings in the log). Retry
    # until acquired; starvation exits loudly (97) instead of racing.
    acquired=0
    try=0
    while (( try < 6 )); do
      if ab::lock::acquire "stress_counter" 30; then
        acquired=1
        break
      fi
      try=$((try + 1))
    done
    if (( ! acquired )); then
      printf '[test_stress] FATAL: writer starved: no lock after %d tries\n' "${try}" >&2
      exit 97
    fi
    current="$(cat "${COUNTER_FILE}")"
    printf '%d' $((current + 1)) >"${COUNTER_FILE}"
    ab::lock::release "stress_counter"
  ) &
done
wait
final_count="$(cat "${COUNTER_FILE}")"
rm -f "${COUNTER_FILE}"
rm -rf "${AB_LOCK_DIR}"
_t_eq "lock: ${PROCS} concurrent writers = ${PROCS}" "${PROCS}" "${final_count}"

ab::task::cleanup

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
