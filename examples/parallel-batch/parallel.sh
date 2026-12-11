#!/usr/bin/env bash
# ============================================================================
# examples/parallel-batch/parallel.sh — process many items N at a time
# Run:  bash examples/parallel-batch/parallel.sh [CONCURRENCY]
# ============================================================================
set -euo pipefail

AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT}/astrabash.sh" 2>/dev/null
ab::import task log fmt str

CONCURRENCY="${1:-4}"

# ---------------------------------------------------------------------------
# The worker. It runs in a background subshell, so plain functions are fine.
# Keep it self-contained: print results to stdout, errors to stderr.
# ---------------------------------------------------------------------------
process_item() {
  local item="$1"
  sleep 0.3                                        # simulate real work
  printf 'processed %s (worker pid %d)\n' "${item}" "${BASHPID}"
}

# ---------------------------------------------------------------------------
# Pattern A — ab::task::run_pool: one stdin item per worker call.
#   ab::task::run_pool CONCURRENCY WORKER_FN  < items.txt
# The pool keeps CONCURRENCY jobs in flight and waits for all of them.
# Worker output is captured per task; pool stdout stays clean.
# ---------------------------------------------------------------------------
ITEMS=$(printf 'site-alpha\nsite-beta\nsite-gamma\nsite-delta\nsite-epsilon\nsite-zeta\nsite-eta\nsite-theta\n')

ab::log::info "Pattern A: run_pool — 8 items, concurrency ${CONCURRENCY}"
if ab::task::run_pool "${CONCURRENCY}" process_item <<< "${ITEMS}"; then
  ab::log::info "run_pool: all items succeeded"
else
  ab::log::error "run_pool: some items failed"
fi

# To inspect what a pool worker printed, list the captured task files:
#   ls "$(dirname "$(ab::task::output task_1 2>/dev/null || true)")"   # advanced
# For per-item results, prefer Pattern B.

# ---------------------------------------------------------------------------
# Pattern B — explicit run_async + wait_all + per-task results.
#   ab::task::run_async --label LABEL CMD ARGS...   → prints a unique task id
#   ab::task::wait_all                              → block until all finish
#   ab::task::output TASK_ID                        → that task's stdout
# Capturing the id with "$(...)" is safe: task ids are minted from a
# file-backed counter, so concurrent subshells never collide.
# ---------------------------------------------------------------------------
ab::log::info "Pattern B: run_async + wait_all — 3 distinct jobs"
T1="$(ab::task::run_async --label "whoami"  bash -c 'echo user=$USER')"
T2="$(ab::task::run_async --label "counter" bash -c 'seq 1 100000 | tail -1')"
T3="$(ab::task::run_async --label "fail-demo" bash -c 'exit 3')"   # intentionally fails

ab::task::wait_all || true                          # rc reflects failures

# ---- Per-task results -------------------------------------------------------
echo ""
echo "Results:"
for tid in "${T1}" "${T2}" "${T3}"; do
  ST="$(ab::task::status "${tid}")"
  EC="$(ab::task::exit_code "${tid}")"
  OUT="$(ab::task::output "${tid}" | head -1)"
  printf '  %-8s status=%-7s exit=%-3s output=%s\n' "${tid}" "${ST}" "${EC}" "${OUT}"
done

# ---- Report -----------------------------------------------------------------
ab::log::info "done — demo complete."
