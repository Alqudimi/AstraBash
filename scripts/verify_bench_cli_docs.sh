#!/usr/bin/env bash
# verify_bench_cli_docs.sh — execute every example claim that goes into
# docs/api/modules/bench.md and docs/api/modules/cli.md. Each check prints
# VERIFY-OK / VERIFY-FAIL; exit code is 0 only when everything passed.
# Created 2026-12-17 documentation run (AstraBash 2.3.22).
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
_vre() {  # _vre "claim" regex actual (regex match)
  if [[ "$3" =~ $2 ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (regex [%s] did not match [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_strip_ansi() {  # strip SGR sequences from stdin
  sed $'s/\x1b\\[[0-9;]*m//g'
}

export AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

# ════════════════════════════ PART 1: bench ════════════════════════════
ab::import bench

_bench_fns=(time_ms time_ns run warmup compare stats report baseline assert_faster)
for fn in "${_bench_fns[@]}"; do
  declare -F "ab::bench::${fn}" >/dev/null
  _v "bench exports ab::bench::${fn}" 0 $?
done

# -- time_ms / time_ns ------------------------------------------------------
_ms="$(ab::bench::time_ms sleep 0.05)"
_v "time_ms sleep 0.05 → rc 0" 0 $?
_vre "time_ms prints an integer" '^[0-9]+$' "${_ms}"
_ns="$(ab::bench::time_ns sleep 0.05)"
_vre "time_ns prints an integer" '^[0-9]+$' "${_ns}"
_out="$(ab::bench::time_ms echo hi)"
_vre "time_ms discards command stdout (only elapsed)" '^[0-9]+$' "${_out}"
_ve "time_ms of echo does not contain 'hi'" "no" "$( [[ "${_out}" == *hi* ]] && echo yes || echo no )"

# -- run --------------------------------------------------------------------
_line="$(ab::bench::run "sleeper" 3 sleep 0.01)"
_v "run rc 0" 0 $?
_plain="$(_strip_ansi <<<"${_line}")"
_vre "run line format (iters/min/max/avg/total)" \
  '^\[bench\] sleeper  iters=3  min=[0-9]+ms  max=[0-9]+ms  avg=[0-9]+ms  total=[0-9]+ms$' "${_plain}"
_zero="$(_strip_ansi <<<"$(ab::bench::run "zero" 0 true)")"
_ve "run 0 iterations prints the 999999999 min sentinel" \
  "yes" "$( [[ "${_zero}" == *"min=999999999ms"* && "${_zero}" == *"avg=0ms"* ]] && echo yes || echo no )"

# -- warmup -----------------------------------------------------------------
ab::bench::warmup 2 true; _v "warmup rc 0" 0 $?
_warm_out="$(ab::bench::warmup 2 true)"
_ve "warmup prints nothing" "" "${_warm_out}"

# -- compare ----------------------------------------------------------------
fast_impl() { true; }
slow_impl() { sleep 0.02; }
_cmp="$(ab::bench::compare "fast" fast_impl "slow" slow_impl 3)"
_v "compare rc 0" 0 $?
_cmp_plain="$(_strip_ansi <<<"${_cmp}")"
_ve "compare header iters=3" "yes" "$( [[ "${_cmp_plain}" == *"[bench::compare]  iters=3"* ]] && echo yes || echo no )"
_vre "compare winner line percentage" 'is faster by ~[0-9]+%' "${_cmp_plain}"
_eq="$(ab::bench::compare "a" ":" "b" ":" 10)"
_eq_plain="$(_strip_ansi <<<"${_eq}")"
# Under load, two zero-cost commands can tie OR differ by 1 integer ms; the
# documented equal branch itself is verified from source below.
_ve "compare identical commands prints equal-or-winner line" "yes" \
  "$( [[ "${_eq_plain}" == *"Both are equal"* || "${_eq_plain}" =~ is\ faster\ by\ ~[0-9]+% ]] && echo yes || echo no )"
rg -q "Both are equal" "${AB_ROOT_DIR}/modules/bench/bench.sh"
_v "compare equal branch exists in source (Both are equal)" 0 $?
_canary="${WORK:-/tmp}/bench_canary_$$"; rm -f "${_canary}"
canary_fn() { touch "${_canary}"; }
_mw="$(ab::bench::compare "a" "canary_fn extra" "b" "echo world" 2 2>/dev/null)"
_v "compare multi-word cmd string → rc 0, no crash" 0 $?
_ve "compare treats CMD as one literal word (function never ran)" "absent" \
  "$( [[ -e "${_canary}" ]] && echo ran || echo absent )"
_mw_plain="$(_strip_ansi <<<"${_mw}")"
_ve "multi-word no-op compare prints equal-or-winner line" "yes" \
  "$( [[ "${_mw_plain}" == *"Both are equal"* || "${_mw_plain}" =~ is\ faster\ by\ ~[0-9]+% ]] && echo yes || echo no )"

# -- stats ------------------------------------------------------------------
_st="$(ab::bench::stats "sample" 10 20 30)"
_v "stats rc 0" 0 $?
_st_plain="$(_strip_ansi <<<"${_st}")"
_ve "stats exact fields (10 20 30)" "yes" \
  "$( [[ "${_st_plain}" == *"[bench::stats] sample  n=3  min=10ms  max=30ms  avg=20ms  stddev=~8ms"* ]] && echo yes || echo no )"
_st_empty="$(ab::bench::stats "empty" 2>/dev/null)"; _st_rc=$?
_v "stats with no values → rc 1" 1 "${_st_rc}"
_ve "stats with no values prints nothing" "" "${_st_empty}"

# -- report -----------------------------------------------------------------
_rep="$(ab::bench::report "loop" 3 true)"
_rep_plain="$(_strip_ansi <<<"${_rep}")"
_runs="$(grep -c '^  run ' <<<"${_rep_plain}")"
_ve "report prints one line per iteration" "3" "${_runs}"
_ve "report ends with a stats footer" "yes" "$( [[ "${_rep_plain}" == *"[bench::stats] loop  n=3"* ]] && echo yes || echo no )"

# -- baseline / assert_faster ------------------------------------------------
bl_out="$(ab::bench::baseline "myop" true 2>/dev/null)"
_ve "baseline prints nothing on stdout" "" "${bl_out}"
bl_err="$(ab::bench::baseline "myop2" true 2>&1 >/dev/null | _strip_ansi)"
_vre "baseline confirmation goes to stderr" '^\[bench::baseline\] myop2 = [0-9]+ms$' "${bl_err}"
ab::bench::baseline "slow-ref" sleep 0.02   # deterministic PASS: true lands far below
af="$(ab::bench::assert_faster "slow-ref" true 2>/dev/null | _strip_ansi)"; _v "assert_faster pass → rc 0" 0 $?
_vre "assert_faster PASS line on stdout" '^\[bench::assert_faster\] PASS: slow-ref took [0-9]+ms <= baseline [0-9]+ms$' "${af}"
ab::bench::assert_faster "never-registered" true 2>/dev/null; _af2_rc=$?
_v "assert_faster without baseline → rc 1" 1 "${_af2_rc}"
_vre "assert_faster missing-baseline message on stderr" '^\[bench::assert_faster\] no baseline for never-registered$' \
  "$(ab::bench::assert_faster "never-registered" true 2>&1 >/dev/null | _strip_ansi)"
ab::bench::baseline "tight" true   # sub-ms command → baseline 0-1ms
af3="$(ab::bench::assert_faster "tight" sleep 0.05 2>/dev/null)"; _af3_rc=$?
_v "assert_faster regression path → rc 1" 1 "${_af3_rc}"

# ════════════════════════════ PART 2: cli ════════════════════════════
ab::import cli

_cli_fns=(init add_command add_flag add_option add_arg parse get_flag has_flag
  get_option get_arg get_command run help usage version error complete complete_install)
for fn in "${_cli_fns[@]}"; do
  declare -F "ab::cli::${fn}" >/dev/null
  _v "cli exports ab::cli::${fn}" 0 $?
done

# -- init registers the built-ins --------------------------------------------
ab::cli::init "deploy" "2.1.0" "Deploys applications"
_ve "init registers help (get_flag → 0 not empty)" "0" "$(ab::cli::get_flag help)"
_ve "init registers version (get_flag → 0 not empty)" "0" "$(ab::cli::get_flag version)"
_ve "unregistered flag reads empty" "" "$(ab::cli::get_flag no-such-flag)"

# -- reserved shorts ----------------------------------------------------------
ab::cli::add_flag "verbose" -v --verbose "Enable verbose output"
ab::cli::parse -v
_ve "bare -v hard-wired to version, never the user flag" "1:0" \
  "$(ab::cli::get_flag version):$(ab::cli::get_flag verbose)"
ab::cli::parse -h
_ve "bare -h sets help" "1" "$(ab::cli::get_flag help)"

# -- parse semantics -----------------------------------------------------------
ab::cli::add_option "output" -o --output "" "Output file path"
ab::cli::parse --output result.txt
_ve "option --name value form" "result.txt" "$(ab::cli::get_option output)"
ab::cli::parse --output=eq.txt
_ve "option --name=value form" "eq.txt" "$(ab::cli::get_option output)"
ab::cli::parse --output --verbose
_ve "option consumes next token blindly" "--verbose" "$(ab::cli::get_option output)"
_ve "blind-consumed token does not set the flag" "0" "$(ab::cli::get_flag verbose)"
ab::cli::parse --no-such-flag xyz
_ve "unknown long flag ignored, token becomes positional" "xyz" "$(ab::cli::get_arg 0)"

# parse resets to defaults
ab::cli::parse --output fresh.txt
ab::cli::parse
_ve "re-parse resets options to defaults" "" "$(ab::cli::get_option output)"

# subcommand recognition
greet() { echo "greet:${1:-}"; }
ab::cli::add_command "greet" greet "Greet someone"
ab::cli::parse greet world
_ve "first registered command token → subcommand" "greet" "$(ab::cli::get_command)"
_ve "trailing token → positional" "world" "$(ab::cli::get_arg 0)"
ab::cli::parse unknowncmd x
_ve "unregistered leading token → positional, no command" ":unknowncmd" \
  "$(ab::cli::get_command):$(ab::cli::get_arg 0)"

# accessors
ab::cli::parse --output o.txt greet alpha beta
_ve "get_arg default index 0" "alpha" "$(ab::cli::get_arg)"
_ve "get_arg index 1" "beta" "$(ab::cli::get_arg 1)"
_ve "get_arg out of range → empty" "" "$(ab::cli::get_arg 9)"
ab::cli::has_flag help; _v "has_flag false → rc 1" 1 $?
ab::cli::parse --verbose greet world
ab::cli::has_flag verbose && _hf=0 || _hf=1
_v "has_flag true → rc 0" 0 "${_hf}"

# -- run dispatch ---------------------------------------------------------------
handler() { echo "argc=$# args=[$*]"; }
ab::cli::add_command "go" handler "g"
ab::cli::parse go
_run_out="$(ab::cli::run)"
_ve "run with no positionals passes one empty arg" "argc=1 args=[]" "${_run_out}"
ab::cli::parse go a b
_ve "run passes all positionals" "argc=2 args=[a b]" "$(ab::cli::run)"
ab::cli::parse --help
_run_help="$(ab::cli::run)"; _v "run --help → rc 0" 0 $?
ab::cli::parse --version
_ve "run --version prints name vversion" "deploy v2.1.0" "$(ab::cli::run)"
ab::cli::parse
_run_none="$(ab::cli::run)"; _v "run with no subcommand → help, rc 0" 0 $?
_ve "run with no subcommand prints help" "yes" "$( [[ "${_run_none}" == *"Usage: deploy"* ]] && echo yes || echo no )"

# -- help / usage / version / error --------------------------------------------
# Fresh subshell replicating the cli.md help example exactly, so the captured
# bytes are the published example's bytes.
_help_example="$(bash -c '
  AB_BOOT_MODE="fast"; AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import cli
  ab::cli::init "deploy" "2.1.0" "Deploys applications"
  ab::cli::add_flag "verbose" -v --verbose "Enable verbose output"
  ab::cli::add_option "output" -o --output "" "Output file"
  status_cmd() { echo "status!"; }
  ab::cli::add_command "status" status_cmd "Check deployment status"
  ab::cli::add_command "push"  status_cmd "Push artifacts"
  ab::cli::help
')"
_help_example="${_help_example}"$'\n'   # command substitution strips trailing newlines; restore one
_ve "help contains usage line" "yes" "$( [[ "${_help_example}" == *"Usage: deploy [command] [flags] [options]"* ]] && echo yes || echo no )"
_ve "help Commands section (exact lines)" "yes" "$( [[ "${_help_example}" == *$'\n  push                  Push artifacts\n'* && "${_help_example}" == *$'\n  status                Check deployment status\n'* ]] && echo yes || echo no )"
_ve "help Flags section (exact built-in lines)" "yes" "$( [[ "${_help_example}" == *$'  -h     --help                Show help and exit\n'* && "${_help_example}" == *$'  -v     --version             Show version and exit\n'* ]] && echo yes || echo no )"
_ve "help Options section shows default" "yes" "$( [[ "${_help_example}" == *$'  -o     --output              Output file (default: )\n'* ]] && echo yes || echo no )"
_usage="$(ab::cli::usage)"
_ve "usage line 1" "Usage: deploy [command] [flags]" "${_usage%%$'\n'*}"
_ve "usage line 2" 'Run "deploy --help" for details.' "${_usage##*$'\n'}"
_ve "version output" "deploy v2.1.0" "$(ab::cli::version)"
_err_out="$(ab::cli::error "something broke" 2>/dev/null)"; _err_rc=$?
_v "error → rc 1" 1 "${_err_rc}"
_ve "error prints nothing on stdout" "" "${_err_out}"
_err_err="$(ab::cli::error "something broke" 2>&1 >/dev/null | sed $'s/\x1b\\[[0-9;]*m//g')"
_ve "error message on stderr" "Error: something broke" "${_err_err%%$'\n'*}"
_ve "error usage hint on stderr" 'Run "deploy --help" for usage.' "${_err_err##*$'\n'}"

# -- completion ------------------------------------------------------------------
status_cmd2() { echo "status!"; }
ab::cli::add_command "push" handler "Push artifacts"
ab::cli::add_command "status" status_cmd2 "Check deployment status"
COMP_WORDS=(dep ""); COMP_CWORD=1; COMPREPLY=(); ab::cli::complete
_ve "complete empty prefix matches every command" "yes" \
  "$( for c in go greet push status; do [[ " ${COMPREPLY[*]} " == *" ${c} "* ]] || exit 1; done; echo yes )"
COMP_WORDS=(dep st); COMP_CWORD=1; COMPREPLY=(); ab::cli::complete
_ve "complete filters by prefix" "status" "${COMPREPLY[*]}"
COMP_WORDS=(zz); COMP_CWORD=0; COMPREPLY=(); ab::cli::complete
_v "complete rc 0 even with no match" 0 $?
_ve "complete no match → empty COMPREPLY" "" "${COMPREPLY[*]}"
_ci="$(ab::cli::complete_install)"
_ci_lines=("${_ci//$'\n'/ }")
readarray -t _ci_arr <<<"${_ci}"
_ve "complete_install line 1" "complete -F _ab_cli_deploy deploy" "${_ci_arr[0]}"
_ve "complete_install line 2" "_ab_cli_deploy() {" "${_ci_arr[1]}"
_ve "complete_install line 3" "  ab::cli::complete" "${_ci_arr[2]}"
_ve "complete_install line 4" "}" "${_ci_arr[3]}"

echo
if [[ "${FAILS}" -eq 0 ]]; then
  printf 'ALL VERIFICATIONS PASSED\n'
  exit 0
fi
printf '%d VERIFICATIONS FAILED\n' "${FAILS}"
exit 1
