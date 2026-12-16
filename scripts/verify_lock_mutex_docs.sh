#!/usr/bin/env bash
# verify_lock_mutex_docs.sh — execute every example claim that will go into
# docs/api/modules/lock.md and docs/api/modules/mutex.md. Each check prints
# VERIFY-OK / VERIFY-FAIL; exit code is 0 only when everything passed.
set -u
AB_ROOT_DIR="/home/z/my-project/AstraBash"
FAILS=0

_v() {  # _v "claim" rc_expected rc_actual
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want rc=%s got rc=%s)\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_ve() {  # _ve "claim" expected actual (string equality)
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want [%s] got [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}

# ══ lock subsystem ══
export AB_LOCK_DIR="$(mktemp -d)"
AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
source "${AB_ROOT_DIR}/runtime/lock.sh"

ab::lock::acquire "my-resource" 5; _v "lock acquire free → 0" 0 $?
ab::lock::is_locked "my-resource"; _v "lock is_locked while held → 0" 0 $?
_lock_owner="$(ab::lock::owner "my-resource")"
_ve "lock owner prints a numeric pid" "yes" "$( [[ "${_lock_owner}" =~ ^[0-9]+$ ]] && echo yes || echo no )"
ab::lock::release "my-resource"; _v "lock release → 0" 0 $?
ab::lock::is_locked "my-resource"; _v "lock is_locked after release → rc1" 1 $?

ab::lock::acquire "deployment" 60 2>/dev/null; _v "lock acquire with explicit 60s → 0" 0 $?
ab::lock::release "deployment"

_w_rc=0
ab::lock::with "db-migration" true 2>/dev/null || _w_rc=$?
_v "lock with runs function and releases → 0" 0 "${_w_rc}"
ab::lock::is_locked "db-migration"; _v "lock with released afterwards → rc1" 1 $?

ab::lock::acquire "held-resource" 5
_t_rc=0
ab::lock::try "held-resource" true 2>/dev/null || _t_rc=$?
_v "lock try on held lock → 1 (non-blocking)" 1 "${_t_rc}"
ab::lock::release "held-resource"
_try_out="$(ab::lock::try "free-resource" echo busy-ok)" && _t2_rc=0 || _t2_rc=$?
_ve "lock try on free lock runs CMD" "busy-ok" "${_try_out}"
_v "lock try rc propagation" 0 "${_t2_rc}"

ab::lock::acquire "timeout-probe" 5 2>/dev/null; _v "lock acquire (hold for zero-timeout probe) → 0" 0 $?
_ab_rc=0
ab::lock::acquire "timeout-probe" 0 2>/dev/null || _ab_rc=$?
_v "lock acquire TIMEOUT=0 on held lock → 1 immediately" 1 "${_ab_rc}"
ab::lock::release "timeout-probe"

# with_timeout: held lock + 1s → fails; free → runs
ab::lock::acquire "wt-probe" 5
_wt_rc=0
ab::lock::with_timeout 1 "wt-probe" true 2>/dev/null || _wt_rc=$?
_v "lock with_timeout on held lock (1s) → nonzero" 1 "${_wt_rc}"
ab::lock::release "wt-probe"
_wt2_rc=0
ab::lock::with_timeout 2 "wt-free" true 2>/dev/null || _wt2_rc=$?
_v "lock with_timeout on free lock → 0" 0 "${_wt2_rc}"

_list_out="$(ab::lock::acquire "list-probe" 5; ab::lock::list; ab::lock::release "list-probe")"
_ve "lock list shows held entry" "yes" "$( [[ "${_list_out}" == *"list-probe"* ]] && echo yes || echo no )"

# stale recovery with claim protocol: dead holder dir is recovered
_stale="${AB_LOCK_DIR}/stale-doc-probe"
mkdir -p "${_stale}"; printf '%s' "999999" >"${_stale}/pid"
ab::lock::acquire "stale-doc-probe" 5 2>/dev/null; _v "lock recovers dead holder → 0" 0 $?
ab::lock::release "stale-doc-probe"

ab::lock::cleanup 2>/dev/null || true
rm -rf "${AB_LOCK_DIR}"

# ══ mutex module ══
export AB_MUTEX_DIR="$(mktemp -d)"
ab::import mutex 2>/dev/null || source "${AB_ROOT_DIR}/modules/mutex/mutex.sh"

ab::mutex::acquire "database" 5; _v "mutex acquire free → 0" 0 $?
ab::mutex::is_held "database"; _v "mutex is_held while held → 0" 0 $?
_m_owner="$(ab::mutex::owner "database")"
_ve "mutex owner prints numeric pid" "yes" "$( [[ "${_m_owner}" =~ ^[0-9]+$ ]] && echo yes || echo no )"
ab::mutex::release "database"; _v "mutex release → 0" 0 $?
ab::mutex::is_held "database"; _v "mutex is_held after release → rc1" 1 $?

_mw_rc=0
ab::mutex::with "config-file" 5 true 2>/dev/null || _mw_rc=$?
_v "mutex with (timeout arg) runs function → 0" 0 "${_mw_rc}"

ab::mutex::acquire "zto-held" 5
_mz_rc=0
ab::mutex::acquire "zto-held" 0 2>/dev/null || _mz_rc=$?
_v "mutex acquire TIMEOUT=0 on held lock → 1 immediately" 1 "${_mz_rc}"
_mwait_rc=0
ab::mutex::wait "zto-held" 0 2>/dev/null || _mwait_rc=$?
_v "mutex wait TIMEOUT=0 on held lock → 1" 1 "${_mwait_rc}"
ab::mutex::release "zto-held"
_mwait2_rc=0
ab::mutex::wait "zto-held" 0 2>/dev/null || _mwait2_rc=$?
_v "mutex wait TIMEOUT=0 on free lock → 0" 0 "${_mwait2_rc}"

_mta_rc=0
ab::mutex::try_acquire "opt-resource" 2>/dev/null || _mta_rc=$?
_v "mutex try_acquire free → 0" 0 "${_mta_rc}"
_mta2_rc=0
ab::mutex::try_acquire "opt-resource" 2>/dev/null || _mta2_rc=$?
_v "mutex try_acquire held → 1" 1 "${_mta2_rc}"
ab::mutex::release "opt-resource"

# subshell same-subshell cycle works; parent-owned release refused
_sub_out="$( ab::mutex::acquire "sub-doc" 5 2>/dev/null; _r1=$?; ab::mutex::release "sub-doc" 2>/dev/null; _r2=$?; printf '%d/%d' "${_r1}" "${_r2}" )"
_ve "mutex acquire+release inside SAME subshell" "0/0" "${_sub_out}"

ab::mutex::acquire "parent-lock" 5
_psub_rc=0
( ab::mutex::release "parent-lock" 2>/dev/null ) || _psub_rc=$?
_v "mutex release from child subshell refused → 1" 1 "${_psub_rc}"
_tamper_rc=0
printf 'tampered' >"${AB_MUTEX_DIR}/parent-lock.lock/.token"
( ab::mutex::release "parent-lock" 2>/dev/null ) || _tamper_rc=$?
_v "mutex release with tampered dir token refused → 1" 1 "${_tamper_rc}"
_v "mutex real owner refused on tampered dir token (token is the proof)" 1 "$( ab::mutex::release "parent-lock" 2>/dev/null; echo $? )"
rm -rf "${AB_MUTEX_DIR}/parent-lock.lock"   # tampered dir removed by the test, not by release

# stale recovery (dead holder) + live holder untouched
_stale_m="${AB_MUTEX_DIR}/stale-doc.lock"
mkdir -p "${_stale_m}"; printf '%s' "999999" >"${_stale_m}/pid"; printf 'tok' >"${_stale_m}/.token"
ab::mutex::acquire "stale-doc" 5 2>/dev/null; _v "mutex recovers dead holder → 0" 0 $?
ab::mutex::release "stale-doc"
sleep 30 & _live=$!
_mlive="${AB_MUTEX_DIR}/live-doc.lock"
mkdir -p "${_mlive}"; printf '%s' "${_live}" >"${_mlive}/pid"
_mlv_rc=0
ab::mutex::try_acquire "live-doc" 2>/dev/null || _mlv_rc=$?
_v "mutex try_acquire refuses live holder → 1" 1 "${_mlv_rc}"
_ve "mutex live holder dir untouched" "yes" "$( [[ -d "${_mlive}" ]] && echo yes || echo no )"
kill "${_live}" 2>/dev/null || true; wait "${_live}" 2>/dev/null || true
rm -rf "${_mlive}"

# list output shape: NAME  pid=N  alive=yes/no
ab::mutex::acquire "list-doc" 5 2>/dev/null
_mlist="$(ab::mutex::list)"
ab::mutex::release "list-doc"
_ve "mutex list shows entry with pid=" "yes" "$( [[ "${_mlist}" == *"list-doc"*pid=*alive=* ]] && echo yes || echo no )"

ab::mutex::release_all 2>/dev/null || true
rm -rf "${AB_MUTEX_DIR}"

# ══ non-reentrancy contract (documented in lock.md since 2.3.23) ══
export AB_LOCK_DIR="$(mktemp -d)"
ab::lock::acquire "reentr-doc" 0; _v "non-reentrancy: first acquire → 0" 0 $?
_ab_r1=0; ab::lock::acquire "reentr-doc" 0 2>/dev/null || _ab_r1=$?
_v "non-reentrancy: same process re-acquire (0s) → 1 immediately" 1 "${_ab_r1}"
ab::lock::release "reentr-doc"
ab::lock::acquire "reentr-doc" 0; _v "non-reentrancy: re-acquire after release → 0" 0 $?
ab::lock::release "reentr-doc"
_ve "lock.md documents non-re-entrancy" "yes" \
  "$( grep -q 'not re-entrant' "${AB_ROOT_DIR}/docs/api/modules/lock.md" && echo yes || echo no )"
rm -rf "${AB_LOCK_DIR}"

echo "VERIFY_RESULT: fails=${FAILS}"
exit "${FAILS}"
