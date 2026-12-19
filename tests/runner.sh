#!/usr/bin/env bash
# =============================================================================
# AstraBash — Unified Test Runner
# =============================================================================
# Discovers and runs all test_*.sh files under tests/.
# Supports filtering by pattern, parallel execution, and TAP output.
#
# Usage:
#   tests/runner.sh              # run all tests
#   tests/runner.sh str          # run tests matching "str"
#   tests/runner.sh --parallel   # run in parallel (max 4 jobs)
#   tests/runner.sh --tap        # output in TAP format
#   tests/runner.sh --fail-fast  # stop on first failure
#   tests/runner.sh --verbose    # verbose output per test file
#
# Per-file timeout declaration (v2.3.28):
#   A test file that legitimately needs longer than the default ceiling —
#   e.g. a live-network smoke suite — declares its own ceiling in its header:
#     # runner-timeout: 120
#   The declaration overrides the --timeout default for that file only;
#   every other file keeps the global default. The value must be an integer
#   between 1 and 600 seconds; anything else is ignored (default applies).
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

_C_RESET="\033[0m"
_C_GREEN="\033[0;32m"
_C_RED="\033[0;31m"
_C_YELLOW="\033[0;33m"
_C_CYAN="\033[1;36m"
_C_GRAY="\033[0;90m"
_C_BOLD="\033[1m"

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------
PATTERN=""
PARALLEL=0
TAP_MODE=0
FAIL_FAST=0
VERBOSE=0
MAX_JOBS=4
_RUNNER_TIMEOUT=30

# Per-file declared ceilings: FILE_TIMEOUT["/abs/path"] = seconds.
# Populated at discovery time from the "# runner-timeout: N" header
# convention; files without a declaration use _RUNNER_TIMEOUT.
declare -A FILE_TIMEOUT=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --parallel) PARALLEL=1 ;;
    --jobs)
      MAX_JOBS="$2"
      shift
      ;;
    --tap) TAP_MODE=1 ;;
    --fail-fast) FAIL_FAST=1 ;;
    --verbose) VERBOSE=1 ;;
    --timeout)
      _RUNNER_TIMEOUT="$2"
      shift
      ;;
    # NB: --timeout sets the DEFAULT ceiling only. A file that declares its
    # own "# runner-timeout: N" keeps that ceiling regardless of --timeout —
    # the file knows its own worst case better than the invocation does.
    --no-color) _C_RESET="" _C_GREEN="" _C_RED="" _C_YELLOW="" _C_CYAN="" _C_GRAY="" _C_BOLD="" ;;
    --help | -h)
      cat <<EOF

Usage: tests/runner.sh [OPTIONS] [PATTERN]

Options:
  --parallel      Run test files in parallel (up to --jobs N)
  --jobs N        Max parallel jobs (default: 4)
  --tap           TAP output format
  --fail-fast     Stop on first failure
  --verbose       Show full test output for each file
  --no-color      Disable color output
  --help          Show this help

Timeout:
  Default ceiling: 30s per file (override with --timeout N).
  A file may declare its own ceiling in its header — "# runner-timeout: N"
  (integer 1..600). The declaration wins for that file regardless of
  --timeout, which only changes the default for undeclared files.

Pattern:
  Filter test files by glob pattern (e.g., "str", "runtime")

EOF
      exit 0
      ;;
    -*)
      printf 'Unknown option: %s\n' "$1" >&2
      exit 1
      ;;
    *) PATTERN="$1" ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# Discover test files
# ---------------------------------------------------------------------------
declare -a TEST_FILES=()

while IFS= read -r -d '' f; do
  [[ -n "${PATTERN}" ]] && [[ "${f}" != *"${PATTERN}"* ]] && continue
  TEST_FILES+=("${f}")
done < <(find "${SCRIPT_DIR}" -name "test_*.sh" -print0 2>/dev/null | sort -z)

if [[ ${#TEST_FILES[@]} -eq 0 ]]; then
  printf '%b⚠ No test files found%b' "${_C_YELLOW}" "${_C_RESET}"
  [[ -n "${PATTERN}" ]] && printf ' matching: %s' "${PATTERN}"
  printf '\n'
  exit 0
fi

# ---------------------------------------------------------------------------
# Parse per-file "# runner-timeout: N" declarations (header convention).
# Only the first _DECL_SCAN_LINES lines are scanned — the declaration is a
# header comment by definition, so no full-file read is needed. Values must
# be integers in [1,600]; anything else (missing, zero, huge, malformed) is
# ignored and the global default applies.
# ---------------------------------------------------------------------------
_DECL_SCAN_LINES=12
for _decl_file in "${TEST_FILES[@]}"; do
  _decl="$(head -n "${_DECL_SCAN_LINES}" "${_decl_file}" 2>/dev/null \
    | sed -n 's/^#[[:space:]]*runner-timeout:[[:space:]]*\([0-9][0-9]*\).*/\1/p' \
    | head -1)" || _decl=""
  if [[ "${_decl}" =~ ^[0-9]+$ ]] && (( _decl >= 1 && _decl <= 600 )); then
    FILE_TIMEOUT["${_decl_file}"]="${_decl}"
  fi
done
unset _decl_file _decl

# ---------------------------------------------------------------------------
# Millisecond clock
# GNU date supports %3N (ms); some implementations (BSD/busybox) emit a
# literal 'N' or fail. Validate that the output is numeric with millisecond
# precision before trusting it, otherwise fall back to seconds padded to ms.
# The previous code appended '000' unconditionally to the %3N output,
# inflating every duration by a factor of 1000 (e.g. 42s shown as 41,614,000ms).
# ---------------------------------------------------------------------------
_runner_now_ms() {
  local ts
  ts="$(date +%s%3N 2>/dev/null)" || ts=""
  if [[ "${ts}" =~ ^[0-9]{13,}$ ]]; then
    printf '%s' "${ts}"
  else
    ts="$(date +%s 2>/dev/null)" || ts="0"
    printf '%s000' "${ts}"
  fi
}

# ---------------------------------------------------------------------------
# Header
# ---------------------------------------------------------------------------
START_TIME="$(_runner_now_ms)"

if [[ "${TAP_MODE}" == "0" ]]; then
  printf '\n%b══ AstraBash Test Runner ══%b\n' "${_C_CYAN}${_C_BOLD}" "${_C_RESET}"
  printf '%b  Found: %d test file(s)%b\n' "${_C_GRAY}" "${#TEST_FILES[@]}" "${_C_RESET}"
  [[ -n "${PATTERN}" ]] && printf '%b  Filter: %s%b\n' "${_C_GRAY}" "${PATTERN}" "${_C_RESET}"
  [[ "${PARALLEL}" == "1" ]] && printf '%b  Mode: parallel (max %d jobs)%b\n' "${_C_GRAY}" "${MAX_JOBS}" "${_C_RESET}"
  printf '\n'
elif [[ "${TAP_MODE}" == "1" ]]; then
  printf 'TAP version 13\n'
  printf '1..%d\n' "${#TEST_FILES[@]}"
fi

# ---------------------------------------------------------------------------
# Run a single test file
# ---------------------------------------------------------------------------
_run_test() {
  local test_file="$1" test_num="${2:-0}"
  local test_name
  test_name="$(basename "${test_file}" .sh)"
  local label="${test_file#${SCRIPT_DIR}/}"

  # Ceiling: the file's own declared runner-timeout when present, else the
  # global default. (The associative array is inherited by parallel-mode
  # subshells via fork, so the lookup is safe in both execution modes.)
  local file_timeout="${FILE_TIMEOUT[${test_file}]:-${_RUNNER_TIMEOUT}}"

  local tmpout
  tmpout="$(mktemp)"
  local rc=0

  timeout "${file_timeout}" bash "${test_file}" >"${tmpout}" 2>&1 || rc=$?
  if [[ "${rc}" -eq 124 ]]; then
    printf '  %b⏱ TIMEOUT%b  %s (exceeded %ds)\n' \
      "${_C_RED}" "${_C_RESET}" "${label}" "${file_timeout}" >&2
  fi

  if [[ "${rc}" -eq 0 ]]; then
    if [[ "${TAP_MODE}" == "1" ]]; then
      printf 'ok %d - %s\n' "${test_num}" "${test_name}"
    else
      printf '  %b✔ PASS%b  %s\n' "${_C_GREEN}" "${_C_RESET}" "${label}"
    fi
    if [[ "${VERBOSE}" == "1" ]]; then
      while IFS= read -r line; do
        printf '    %b%s%b\n' "${_C_GRAY}" "${line}" "${_C_RESET}"
      done <"${tmpout}"
    fi
  else
    if [[ "${TAP_MODE}" == "1" ]]; then
      printf 'not ok %d - %s\n' "${test_num}" "${test_name}"
      printf '# exit code: %d\n' "${rc}"
    else
      printf '  %b✖ FAIL%b  %s (exit %d)\n' "${_C_RED}" "${_C_RESET}" "${label}" "${rc}"
    fi
    if [[ "${VERBOSE}" == "1" ]] || [[ "${TAP_MODE}" == "0" ]]; then
      while IFS= read -r line; do
        printf '    %s\n' "${line}"
      done <"${tmpout}"
    fi
  fi

  rm -f "${tmpout}"
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Execute tests
# ---------------------------------------------------------------------------
PASS=0
FAIL=0
declare -a FAILED_FILES=()

if [[ "${PARALLEL}" == "1" ]]; then
  # Parallel execution using background jobs
  declare -a PIDS=()
  declare -a PID_FILES=()
  declare -a PID_TESTS=()
  RUNNING=0
  TEST_NUM=0

  _wait_one() {
    while ((RUNNING >= MAX_JOBS)); do
      local i
      for ((i = 0; i < ${#PIDS[@]}; i++)); do
        local pid="${PIDS[$i]:-}"
        [[ -z "${pid}" ]] && continue
        if ! kill -0 "${pid}" 2>/dev/null; then
          local rc_file="${PID_FILES[$i]}"
          local test_label="${PID_TESTS[$i]}"
          local rc=0
          [[ -f "${rc_file}" ]] && rc="$(cat "${rc_file}" 2>/dev/null || echo 1)"
          if [[ "${rc}" -eq 0 ]]; then
            PASS=$((PASS + 1))
          else
            FAIL=$((FAIL + 1))
            FAILED_FILES+=("${test_label}")
          fi
          rm -f "${rc_file}"
          unset 'PIDS[$i]' 'PID_FILES[$i]' 'PID_TESTS[$i]'
          RUNNING=$((RUNNING - 1))
          return 0
        fi
      done
      sleep 0.05 2>/dev/null || sleep 1
    done
  }

  for tf in "${TEST_FILES[@]}"; do
    TEST_NUM=$((TEST_NUM + 1))
    _wait_one

    rc_file="$(mktemp)"
    {
      _run_test "${tf}" "${TEST_NUM}"
      printf '%d' $? >"${rc_file}"
    } &

    PIDS+=($!)
    PID_FILES+=("${rc_file}")
    PID_TESTS+=("${tf}")
    RUNNING=$((RUNNING + 1))
  done

  # Wait for remaining
  for pid in "${PIDS[@]:-}"; do
    [[ -z "${pid}" ]] && continue
    wait "${pid}" 2>/dev/null || true
  done
  for ((i = 0; i < ${#PID_FILES[@]}; i++)); do
    rf="${PID_FILES[$i]:-}"
    [[ -z "${rf}" || ! -f "${rf}" ]] && continue
    rc="$(cat "${rf}" 2>/dev/null || echo 1)"
    if [[ "${rc}" -eq 0 ]]; then
      PASS=$((PASS + 1))
    else
      FAIL=$((FAIL + 1))
      FAILED_FILES+=("${PID_TESTS[$i]}")
    fi
    rm -f "${rf}"
  done

else
  # Sequential execution
  TEST_NUM=0
  for tf in "${TEST_FILES[@]}"; do
    TEST_NUM=$((TEST_NUM + 1))
    rc=0
    _run_test "${tf}" "${TEST_NUM}" || rc=$?
    if [[ "${rc}" -eq 0 ]]; then
      PASS=$((PASS + 1))
    else
      FAIL=$((FAIL + 1))
      FAILED_FILES+=("${tf#${SCRIPT_DIR}/}")
      if [[ "${FAIL_FAST}" == "1" ]]; then
        printf '\n%b  FAIL-FAST: stopping after first failure%b\n' "${_C_RED}" "${_C_RESET}"
        break
      fi
    fi
  done
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
END_TIME="$(_runner_now_ms)"
ELAPSED_MS=$(((END_TIME - START_TIME)))
[[ "${ELAPSED_MS}" -lt 0 ]] && ELAPSED_MS=0

if [[ "${TAP_MODE}" == "0" ]]; then
  printf '\n%b══ Results ══%b\n' "${_C_CYAN}${_C_BOLD}" "${_C_RESET}"
  printf '  %bPassed:  %d%b\n' "${_C_GREEN}" "${PASS}" "${_C_RESET}"
  printf '  %bFailed:  %d%b\n' "${_C_RED}" "${FAIL}" "${_C_RESET}"
  printf '  %bTotal:   %d in %dms%b\n\n' "${_C_GRAY}" "$((PASS + FAIL))" "${ELAPSED_MS}" "${_C_RESET}"

  if [[ "${#FAILED_FILES[@]}" -gt 0 ]]; then
    printf '  %bFailed test files:%b\n' "${_C_RED}" "${_C_RESET}"
    for _ff in "${FAILED_FILES[@]}"; do
      printf '    %b✖ %s%b\n' "${_C_RED}" "${_ff}" "${_C_RESET}"
    done
    printf '\n'
  fi

  if [[ "${FAIL}" -eq 0 ]]; then
    printf '%bAll tests passed%b\n\n' "${_C_GREEN}" "${_C_RESET}"
  fi
else
  printf '# passed: %d\n' "${PASS}"
  printf '# failed: %d\n' "${FAIL}"
  printf '# duration: %dms\n' "${ELAPSED_MS}"
fi

exit $((FAIL > 0 ? 1 : 0))
