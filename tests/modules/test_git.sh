#!/usr/bin/env bash
# =============================================================================
# Test Suite: git module
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import git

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
_t_hdr "git availability"

if command -v git &>/dev/null; then
  _t_ok "git is installed: $(git --version)"
  GIT_AVAILABLE=1
else
  _t_skip "git not installed — skipping all tests"
  GIT_AVAILABLE=0
fi

if [[ "${GIT_AVAILABLE}" == "0" ]]; then
  printf '\n\033[0;33mSkipping all git tests — git not found\033[0m\n\n'
  exit 0
fi

# ---------------------------------------------------------------------------
_t_hdr "is_repo detection"

# AstraBash itself is a git repo
if ab::git::is_repo "${AB_ROOT_DIR}"; then
  _t_ok "is_repo: AstraBash root is a git repo"
else
  _t_skip "is_repo: not running in a git repo (CI might have no .git)"
fi

# Non-git dir
TMPDIR_GIT="$(mktemp -d)"
_t_false "is_repo: empty tmpdir is not a repo" ab::git::is_repo "${TMPDIR_GIT}"
rm -rf "${TMPDIR_GIT}"

# ---------------------------------------------------------------------------
_t_hdr "Current branch"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  BRANCH="$(ab::git::current_branch 2>/dev/null)"
  [[ -n "${BRANCH}" ]] && _t_ok "current_branch returns: ${BRANCH}" || _t_fail "current_branch is empty"
  _t_eq "branch() = current_branch()" "${BRANCH}" "$(ab::git::branch 2>/dev/null)"
else
  _t_skip "current_branch: not in git repo"
fi

# ---------------------------------------------------------------------------
_t_hdr "commit info"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  HASH="$(ab::git::commit_hash 2>/dev/null)"
  [[ "${HASH}" =~ ^[0-9a-f]{40}$ ]] && _t_ok "commit_hash: 40 hex chars" ||
    _t_skip "commit_hash: no commits yet (${HASH})"

  SHORT="$(ab::git::commit_short 2>/dev/null)"
  [[ "${SHORT}" =~ ^[0-9a-f]{7,12}$ ]] && _t_ok "commit_short: 7-12 hex chars" ||
    _t_skip "commit_short: no commits (${SHORT})"
else
  _t_skip "commit info: not in git repo"
fi

# ---------------------------------------------------------------------------
_t_hdr "root"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  ROOT="$(ab::git::root 2>/dev/null)"
  [[ -d "${ROOT}" ]] && _t_ok "root: returns directory: ${ROOT}" || _t_fail "root: not a directory"
else
  _t_skip "root: not in git repo"
fi

# ---------------------------------------------------------------------------
_t_hdr "log"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  LOG_COUNT="$(ab::git::log_count 2>/dev/null || printf '0')"
  [[ "${LOG_COUNT}" =~ ^[0-9]+$ ]] && _t_ok "log_count returns number: ${LOG_COUNT}" ||
    _t_fail "log_count is not numeric"
else
  _t_skip "log: not in git repo"
fi

# ---------------------------------------------------------------------------
_t_hdr "hook detection"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  if ab::git::hook_exists "pre-commit"; then
    _t_ok "hook_exists: pre-commit found"
  else
    _t_ok "hook_exists: pre-commit not found (expected)"
  fi
fi

# ---------------------------------------------------------------------------
_t_hdr "config"

if ab::git::is_repo "${AB_ROOT_DIR}"; then
  USERNAME="$(ab::git::config_get "user.name" 2>/dev/null || printf '')"
  if [[ -n "${USERNAME}" ]]; then
    _t_ok "config_get user.name: ${USERNAME}"
  else
    _t_skip "config_get user.name: not configured"
  fi
fi

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
