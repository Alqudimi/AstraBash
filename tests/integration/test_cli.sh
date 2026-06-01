#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/integration/test_cli.sh
# =============================================================================
# Tests for the bin/ab CLI tool — every subcommand must produce correct
# output and exit 0 (or expected non-zero for error paths).
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
AB_CMD="${AB_ROOT_DIR}/bin/ab"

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
_t_contains() {
  local name="$1" haystack="$2" needle="$3"
  [[ "${haystack}" == *"${needle}"* ]] && _t_ok "${name}" || _t_fail "${name}" "*${needle}*" "${haystack:0:60}"
}

_TMPDIR="$(mktemp -d)"
trap 'rm -rf "${_TMPDIR}"' EXIT

# ---------------------------------------------------------------------------
# Prerequisite: bin/ab must be executable
# ---------------------------------------------------------------------------
_t_hdr "bin/ab prerequisites"
_t_true "bin/ab exists" bash -c "[[ -f '${AB_CMD}' ]]"
_t_true "bin/ab is executable" bash -c "[[ -x '${AB_CMD}' ]]"
_t_true "bin/ab has bash shebang" bash -c "head -1 '${AB_CMD}' | grep -q bash"

# ---------------------------------------------------------------------------
# ab version
# ---------------------------------------------------------------------------
_t_hdr "ab version"
ver_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" version 2>/dev/null)"
_t_true "version: exits 0" bash -c "[[ -n '${ver_out}' ]]"
_t_contains "version: contains 'AstraBash'" "${ver_out}" "AstraBash"
_t_true "version: contains 2.x.x" bash -c "[[ '${ver_out}' =~ [0-9]+\.[0-9]+\.[0-9]+ ]]"

# ---------------------------------------------------------------------------
# ab help
# ---------------------------------------------------------------------------
_t_hdr "ab help"
help_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" help 2>/dev/null || true)"
_t_true "help: produces output" bash -c "[[ -n '${help_out}' ]]"
_t_contains "help: lists commands" "${help_out}" "version"

# ---------------------------------------------------------------------------
# ab list
# ---------------------------------------------------------------------------
_t_hdr "ab list"
list_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" list 2>/dev/null)"
_t_true "list: exits 0" bash -c "[[ -n '${list_out}' ]]"
_t_contains "list: shows str" "${list_out}" "str"
_t_contains "list: shows arr" "${list_out}" "arr"
_t_contains "list: shows log" "${list_out}" "log"
_t_contains "list: shows math" "${list_out}" "math"
_t_contains "list: shows store" "${list_out}" "store"
_t_contains "list: shows task" "${list_out}" "task"

# ---------------------------------------------------------------------------
# ab inspect
# ---------------------------------------------------------------------------
_t_hdr "ab inspect"
insp_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" inspect str 2>/dev/null)"
_t_true "inspect str: produces output" bash -c "[[ -n '${insp_out}' ]]"
_t_contains "inspect str: shows functions" "${insp_out}" "ab::str"

# ---------------------------------------------------------------------------
# ab doctor
# ---------------------------------------------------------------------------
_t_hdr "ab doctor"
doc_rc=0
doc_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" doctor 2>/dev/null)" || doc_rc=$?
_t_eq "doctor: exits 0" "0" "${doc_rc}"
_t_true "doctor: produces output" bash -c "[[ -n '${doc_out}' ]]"
_t_contains "doctor: shows Shell" "${doc_out}" "Shell"
_t_contains "doctor: shows Module" "${doc_out}" "Module"

# ---------------------------------------------------------------------------
# ab generate (regenerates autoload.map + manifests.cache)
# ---------------------------------------------------------------------------
_t_hdr "ab generate"
gen_rc=0
gen_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=scan bash "${AB_CMD}" generate 2>/dev/null)" || gen_rc=$?
_t_eq "generate: exits 0" "0" "${gen_rc}"
_t_true "generate: autoload.map exists" bash -c "[[ -f '${AB_ROOT_DIR}/generated/autoload.map' ]]"
_t_true "generate: autoload.map non-empty" bash -c "[[ -s '${AB_ROOT_DIR}/generated/autoload.map' ]]"
_t_true "generate: manifests.cache exists" bash -c "[[ -f '${AB_ROOT_DIR}/generated/manifests.cache' ]]"

map_count="$(grep -c '|' "${AB_ROOT_DIR}/generated/autoload.map" 2>/dev/null || echo 0)"
_t_true "generate: autoload.map has >=100 entries" bash -c "[[ ${map_count} -ge 100 ]]"

# ---------------------------------------------------------------------------
# ab search
# ---------------------------------------------------------------------------
_t_hdr "ab search"
search_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" search trim 2>/dev/null || true)"
_t_true "search 'trim': produces output" bash -c "[[ -n '${search_out}' ]]"
_t_contains "search 'trim': finds str module" "${search_out}" "str"

# ---------------------------------------------------------------------------
# ab health
# ---------------------------------------------------------------------------
_t_hdr "ab health"
health_rc=0
health_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" health 2>/dev/null)" || health_rc=$?
_t_eq "health: exits 0" "0" "${health_rc}"
_t_true "health: produces output" bash -c "[[ -n '${health_out}' ]]"

# ---------------------------------------------------------------------------
# ab run (run a bash script file — ab run takes a FILE not inline code)
# ---------------------------------------------------------------------------
_t_hdr "ab run"
_run_tmp="$(mktemp /tmp/ab_cli_test_XXXXXX.sh)"
trap 'rm -f "${_run_tmp}"' EXIT
cat >"${_run_tmp}" <<'ABRUNEOF'
ab::import str
ab::str::upper hello
ABRUNEOF
run_rc=0
run_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" run \
  "${_run_tmp}" 2>/dev/null)" || run_rc=$?
_t_eq "run: exits 0" "0" "${run_rc}"
_t_eq "run: ab::str::upper hello = HELLO" "HELLO" "${run_out}"

# ---------------------------------------------------------------------------
# ab graph (dependency graph — should not crash)
# ---------------------------------------------------------------------------
_t_hdr "ab graph"
graph_rc=0
AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" graph >/dev/null 2>&1 || graph_rc=$?
_t_eq "graph: exits 0" "0" "${graph_rc}"

# ---------------------------------------------------------------------------
# ab validate (validate a module manifest)
# ---------------------------------------------------------------------------
_t_hdr "ab validate"
val_rc=0
AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" validate str 2>/dev/null || val_rc=$?
_t_eq "validate str: exits 0" "0" "${val_rc}"

# ---------------------------------------------------------------------------
# ab changelog (should not crash)
# ---------------------------------------------------------------------------
_t_hdr "ab changelog"
cl_rc=0
cl_out="$(AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" changelog 2>/dev/null)" || cl_rc=$?
_t_eq "changelog: exits 0" "0" "${cl_rc}"
[[ -n "${cl_out}" ]] && _t_ok "changelog: produces output" || _t_fail "changelog: produces output"

# ---------------------------------------------------------------------------
# Error paths
# ---------------------------------------------------------------------------
_t_hdr "CLI error paths"
bad_rc=0
AB_PLUGINS_ENABLED=0 AB_BOOT_MODE=fast bash "${AB_CMD}" this_command_does_not_exist \
  >/dev/null 2>&1 || bad_rc=$?
_t_true "unknown command: exits non-zero" bash -c "[[ ${bad_rc} -ne 0 ]]"

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── CLI Test Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
