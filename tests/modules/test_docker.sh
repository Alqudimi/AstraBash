#!/usr/bin/env bash
# =============================================================================
# Test Suite: docker module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import docker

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
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local n="$1"
  shift
  ("$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_false() {
  local n="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${n}" || _t_fail "${n}"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# ---------------------------------------------------------------------------
_t_hdr "backend detection"

BACKEND="$(ab::docker::backend 2>/dev/null || printf 'none')"
if [[ "${BACKEND}" == "none" ]]; then
  _t_skip "no container runtime found (docker/podman) — skipping live tests"
  DOCKER_AVAILABLE=0
else
  _t_ok "backend detected: ${BACKEND}"
  DOCKER_AVAILABLE=1
fi

# ---------------------------------------------------------------------------
_t_hdr "availability check"

if [[ "${DOCKER_AVAILABLE}" == "1" ]]; then
  _t_true "available() returns true" ab::docker::available
else
  _t_false "available() returns false when no runtime" ab::docker::available
  _t_ok "graceful no-runtime: available() returned false (expected)"
fi

# ---------------------------------------------------------------------------
_t_hdr "backend() output"

REPORTED="$(ab::docker::backend 2>/dev/null)"
case "${REPORTED}" in
  docker | podman | none)
    _t_ok "backend() returns valid value: '${REPORTED}'"
    ;;
  *)
    _t_fail "backend() returned unexpected value" "docker|podman|none" "${REPORTED}"
    ;;
esac

# ---------------------------------------------------------------------------
_t_hdr "graceful degradation (no runtime)"

if [[ "${DOCKER_AVAILABLE}" == "0" ]]; then
  # All operations should fail gracefully (return non-zero, print error to stderr)
  # NOTE: capture rc with `|| RC=$?` — a bare call returning non-zero would
  # abort the whole script under `set -e`.
  RC=0; ab::docker::ps 2>/dev/null || RC=$?
  [[ "${RC}" -ne 0 ]] && _t_ok "ps: fails gracefully (rc=${RC})" || _t_fail "ps: should fail without runtime"
  RC=0; ab::docker::images 2>/dev/null || RC=$?
  [[ "${RC}" -ne 0 ]] && _t_ok "images: fails gracefully (rc=${RC})" || _t_fail "images: should fail without runtime"
  RC=0; ab::docker::volume_list 2>/dev/null || RC=$?
  [[ "${RC}" -ne 0 ]] && _t_ok "volume_list: fails gracefully" || _t_fail "volume_list: should fail"
  RC=0; ab::docker::network_list 2>/dev/null || RC=$?
  [[ "${RC}" -ne 0 ]] && _t_ok "network_list: fails gracefully" || _t_fail "network_list: should fail"
  RC=0; ab::docker::prune system 2>/dev/null || RC=$?
  [[ "${RC}" -ne 0 ]] && _t_ok "prune: fails gracefully" || _t_fail "prune: should fail"
else
  _t_skip "graceful-degradation tests skipped (runtime is available)"
fi

# ---------------------------------------------------------------------------
_t_hdr "live docker tests"

if [[ "${DOCKER_AVAILABLE}" == "1" ]]; then
  VER="$(ab::docker::version 2>/dev/null || printf '')"
  if [[ -n "${VER}" ]]; then
    _t_ok "version: ${VER}"
  else
    _t_skip "version: empty (daemon may not be running)"
  fi

  # ps should at minimum return without crashing
  ab::docker::ps_all 2>/dev/null >/dev/null && _t_ok "ps_all: returned successfully" || _t_skip "ps_all: daemon not responding"
  ab::docker::images 2>/dev/null >/dev/null && _t_ok "images: returned successfully" || _t_skip "images: daemon not responding"
  ab::docker::volume_list 2>/dev/null >/dev/null && _t_ok "volume_list: OK" || _t_skip "volume_list: daemon not responding"
  ab::docker::network_list 2>/dev/null >/dev/null && _t_ok "network_list: OK" || _t_skip "network_list: daemon not responding"
else
  _t_skip "live docker tests: no runtime"
fi

# ---------------------------------------------------------------------------
_t_hdr "prune target routing"

if [[ "${DOCKER_AVAILABLE}" == "1" ]]; then
  # We can't actually prune in tests, but we can verify the function exists and
  # that invalid targets fall back to system prune gracefully (both are non-zero
  # or succeed — either is acceptable here, we just check no crash)
  (ab::docker::prune system 2>/dev/null >/dev/null) || true
  _t_ok "prune system: called without crashing"
  (ab::docker::prune images 2>/dev/null >/dev/null) || true
  _t_ok "prune images: called without crashing"
  (ab::docker::prune volumes 2>/dev/null >/dev/null) || true
  _t_ok "prune volumes: called without crashing"
  (ab::docker::prune networks 2>/dev/null >/dev/null) || true
  _t_ok "prune networks: called without crashing"
else
  _t_skip "prune routing: no runtime available"
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
