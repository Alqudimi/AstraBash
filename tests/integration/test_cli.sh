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
# ab outdated (deterministic: origin state comes from a stub git on PATH)
# ---------------------------------------------------------------------------
_t_hdr "ab outdated"

# The local version must be read from the CLI itself, never hardcoded —
# this suite outlives version bumps.
_cur_ver="$(AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" version | sed 's/^AstraBash v//')"
[[ "${_cur_ver}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  printf '  cannot determine CLI version — aborting outdated tests\n'
  exit 1
}

_out_mock="${_TMPDIR}/mockbin"
mkdir -p "${_out_mock}"

# Stub git: answers only the two calls `ab outdated` makes. The canned tag
# set deliberately includes v2.3.9 vs v2.10.0 — a LEXICAL sort would crown
# v2.3.9 ("10" < "3"); the numeric comparator must pick v2.10.0.
cat >"${_out_mock}/git" <<'MOCKGIT'
#!/usr/bin/env bash
case "$*" in
  *"rev-parse --is-inside-work-tree"*) printf 'true\n'; exit 0 ;;
  *"ls-remote --tags"*)
    printf '1111\trefs/tags/v2.3.9\n'
    printf '2222\trefs/tags/v2.3.26\n'
    printf '3333\trefs/tags/v2.3.26^{}\n'
    printf '4444\trefs/tags/v2.10.0\n'
    printf '5555\trefs/tags/v2.3.26-rc1\n'
    exit 0
    ;;
  *) exit 9 ;;
esac
MOCKGIT
chmod +x "${_out_mock}/git"

out_rc=0
out_json="$(PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --json 2>/dev/null)" || out_rc=$?
_t_eq "outdated --json (mocked origin): exits 0" "0" "${out_rc}"
_t_contains "outdated --json: valid JSON fields" "${out_json}" '"current"'
_t_contains "outdated --json: current version echoed" "${out_json}" "\"current\":\"${_cur_ver}\""
_t_contains "outdated --json: numeric compare picks v2.10.0" "${out_json}" '"latest":"v2.10.0"'
_t_contains "outdated --json: detects update_available" "${out_json}" '"status":"update_available"'

out_rc=0
out_plain="$(PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated 2>/dev/null)" || out_rc=$?
_t_eq "outdated (plain): exits 0" "0" "${out_rc}"
_t_contains "outdated: prints current version" "${out_plain}" "Current:      v${_cur_ver}"
_t_contains "outdated: prints latest tag" "${out_plain}" "Latest tag:   v2.10.0"

# Up-to-date path: origin only carries the current version's tag.
cat >"${_out_mock}/git" <<'MOCKGIT2'
#!/usr/bin/env bash
case "$*" in
  *"rev-parse --is-inside-work-tree"*) printf 'true\n'; exit 0 ;;
  *"ls-remote --tags"*) printf '2222\trefs/tags/__CURVER__\n'; exit 0 ;;
  *) exit 9 ;;
esac
MOCKGIT2
sed -i "s/__CURVER__/v${_cur_ver}/" "${_out_mock}/git"
out_rc=0
out_json="$(PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --json 2>/dev/null)" || out_rc=$?
_t_eq "outdated: current release tag exits 0" "0" "${out_rc}"
_t_contains "outdated: reports up_to_date" "${out_json}" '"status":"up_to_date"'
_t_contains "outdated: latest equals current tag" "${out_json}" "\"latest\":\"v${_cur_ver}\""

# Failure paths must exit 1 and NEVER claim "up to date".
cat >"${_out_mock}/git" <<'MOCKGIT3'
#!/usr/bin/env bash
if [[ "$*" == *"rev-parse --is-inside-work-tree"* ]]; then exit 1; fi
exit 0
MOCKGIT3
out_rc=0
PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --json >/dev/null 2>&1 || out_rc=$?
_t_eq "outdated: not a git checkout exits 1" "1" "${out_rc}"

cat >"${_out_mock}/git" <<'MOCKGIT4'
#!/usr/bin/env bash
case "$*" in
  *"rev-parse --is-inside-work-tree"*) printf 'true\n'; exit 0 ;;
  *"ls-remote --tags"*) exit 7 ;;
  *) exit 0 ;;
esac
MOCKGIT4
out_rc=0
PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --json >/dev/null 2>&1 || out_rc=$?
_t_eq "outdated: unreachable origin exits 1" "1" "${out_rc}"

cat >"${_out_mock}/git" <<'MOCKGIT5'
#!/usr/bin/env bash
case "$*" in
  *"rev-parse --is-inside-work-tree"*) printf 'true\n'; exit 0 ;;
  *"ls-remote --tags"*) printf '1111\trefs/tags/nightly\n'; exit 0 ;;
  *) exit 0 ;;
esac
MOCKGIT5
out_rc=0
PATH="${_out_mock}:${PATH}" AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --json >/dev/null 2>&1 || out_rc=$?
_t_eq "outdated: no vX.Y.Z release tags exits 1" "1" "${out_rc}"

out_rc=0
AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" outdated --bogus-flag >/dev/null 2>&1 || out_rc=$?
_t_eq "outdated: unknown option exits 1" "1" "${out_rc}"

# ---------------------------------------------------------------------------
# ab doctor --fix (exercised in a scratch root — never mutates the real repo)
# ---------------------------------------------------------------------------
_t_hdr "ab doctor --fix"

_fix_root="${_TMPDIR}/fixroot"
mkdir -p "${_fix_root}/bin" "${_fix_root}/runtime" "${_fix_root}/modules" "${_fix_root}/docs" "${_fix_root}/tests"
cp "${AB_CMD}" "${_fix_root}/bin/ab"
cp "${AB_ROOT_DIR}"/runtime/*.sh "${_fix_root}/runtime/"
cp -r "${AB_ROOT_DIR}/modules/." "${_fix_root}/modules/"

# Break everything doctor --fix can repair: no generated/, no plugins/ dir,
# no exec bit on bin/ab (run via `bash` so the missing bit does not matter).
rm -rf "${_fix_root}/generated" "${_fix_root}/plugins"
chmod -x "${_fix_root}/bin/ab"
fix_rc=0
AB_PLUGINS_ENABLED=0 bash "${_fix_root}/bin/ab" doctor --fix >/dev/null 2>&1 || fix_rc=$?
_t_eq "doctor --fix: exits 0 after repairs" "0" "${fix_rc}"
_t_true "doctor --fix: regenerated generated/" bash -c "[[ -f '${_fix_root}/generated/autoload.map' ]]"
_t_true "doctor --fix: created missing plugins/" bash -c "[[ -d '${_fix_root}/plugins' ]]"
_t_true "doctor --fix: restored exec bit on bin/ab" bash -c "[[ -x '${_fix_root}/bin/ab' ]]"

# Second pass on the now-healthy root: nothing left to repair, exits 0.
fix_rc=0
fix_out="$(AB_PLUGINS_ENABLED=0 bash "${_fix_root}/bin/ab" doctor --fix 2>/dev/null)" || fix_rc=$?
_t_eq "doctor --fix: healthy root exits 0" "0" "${fix_rc}"
_t_contains "doctor --fix: healthy summary" "${fix_out}" "All checks passed"

# Stale tombstones: past the runtime TTL get removed, fresh ones are kept.
_tomb_locks="${_TMPDIR}/fixlocks"
mkdir -p "${_tomb_locks}/.dead.oldcase.1" "${_tomb_locks}/.dead.freshcase.2"
touch -d '2 hours ago' "${_tomb_locks}/.dead.oldcase.1"
AB_PLUGINS_ENABLED=0 AB_LOCK_DIR="${_tomb_locks}" bash "${_fix_root}/bin/ab" doctor --fix >/dev/null 2>&1
_t_false "doctor --fix: stale tombstone removed" bash -c "[[ -d '${_tomb_locks}/.dead.oldcase.1' ]]"
_t_true "doctor --fix: fresh tombstone kept" bash -c "[[ -d '${_tomb_locks}/.dead.freshcase.2' ]]"

# Contract guards.
fix_rc=0
AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" doctor --bogus >/dev/null 2>&1 || fix_rc=$?
_t_eq "doctor: unknown option exits 1" "1" "${fix_rc}"
fix_rc=0
AB_PLUGINS_ENABLED=0 bash "${AB_CMD}" doctor >/dev/null 2>&1 || fix_rc=$?
_t_eq "doctor: healthy repo exits 0" "0" "${fix_rc}"

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── CLI Test Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
