#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: git — Git Repository Integration
# =============================================================================
# Wraps common git operations with error handling, capability checks,
# and structured output. All functions gracefully handle non-git contexts.
# =============================================================================

[[ -n "${_AB_MOD_GIT_LOADED:-}" ]] && return 0
readonly _AB_MOD_GIT_LOADED=1

# ---------------------------------------------------------------------------
# Internal: check if git is available
# ---------------------------------------------------------------------------
_ab_git_available() {
  command -v git &>/dev/null
}

_ab_git_require() {
  _ab_git_available || {
    printf '[git] ERROR: git is not installed\n' >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# Repository detection
# ---------------------------------------------------------------------------

# ab::git::is_repo [DIR] — true if directory is inside a git repo
ab::git::is_repo() {
  local dir="${1:-.}"
  _ab_git_available || return 1
  git -C "${dir}" rev-parse --is-inside-work-tree &>/dev/null
}

# ab::git::root [DIR] — print root of git repository
# shellcheck disable=SC2120
ab::git::root() {
  local dir="${1:-.}"
  _ab_git_require || return 1
  git -C "${dir}" rev-parse --show-toplevel 2>/dev/null
}

# ---------------------------------------------------------------------------
# Branch operations
# ---------------------------------------------------------------------------

ab::git::current_branch() {
  _ab_git_require || return 1
  git rev-parse --abbrev-ref HEAD 2>/dev/null || printf 'HEAD'
}

ab::git::branch() { ab::git::current_branch; }

ab::git::branches() {
  _ab_git_require || return 1
  git branch --format='%(refname:short)' 2>/dev/null
}

ab::git::checkout() {
  local branch="$1"
  _ab_git_require || return 1
  git checkout "${branch}" 2>&1
}

# ---------------------------------------------------------------------------
# Remote operations
# ---------------------------------------------------------------------------

ab::git::remote() {
  _ab_git_require || return 1
  local name="${1:-origin}"
  git remote get-url "${name}" 2>/dev/null
}

ab::git::remotes() {
  _ab_git_require || return 1
  git remote -v 2>/dev/null
}

ab::git::fetch() {
  _ab_git_require || return 1
  local remote="${1:-origin}"
  git fetch "${remote}" 2>&1
}

ab::git::pull() {
  _ab_git_require || return 1
  local remote="${1:-origin}" branch="${2:-}"
  if [[ -n "${branch}" ]]; then
    git pull "${remote}" "${branch}" 2>&1
  else
    git pull 2>&1
  fi
}

ab::git::push() {
  _ab_git_require || return 1
  local remote="${1:-origin}" branch="${2:-}"
  if [[ -n "${branch}" ]]; then
    git push "${remote}" "${branch}" 2>&1
  else
    git push 2>&1
  fi
}

ab::git::clone() {
  _ab_git_require || return 1
  local url="$1" dest="${2:-}"
  if [[ -n "${dest}" ]]; then
    git clone "${url}" "${dest}" 2>&1
  else
    git clone "${url}" 2>&1
  fi
}

# ---------------------------------------------------------------------------
# Working tree status
# ---------------------------------------------------------------------------

ab::git::status() {
  _ab_git_require || return 1
  local short="${1:-}"
  if [[ "${short}" == "--short" || "${short}" == "-s" ]]; then
    git status --short 2>/dev/null
  else
    git status 2>/dev/null
  fi
}

ab::git::is_clean() {
  _ab_git_require || return 1
  [[ -z "$(git status --porcelain 2>/dev/null)" ]]
}

ab::git::is_dirty() {
  ! ab::git::is_clean
}

ab::git::staged_files() {
  _ab_git_require || return 1
  git diff --name-only --cached 2>/dev/null
}

ab::git::unstaged_files() {
  _ab_git_require || return 1
  git diff --name-only 2>/dev/null
}

ab::git::untracked_files() {
  _ab_git_require || return 1
  git ls-files --others --exclude-standard 2>/dev/null
}

# ---------------------------------------------------------------------------
# Commit information
# ---------------------------------------------------------------------------

ab::git::commit_hash() {
  _ab_git_require || return 1
  git rev-parse HEAD 2>/dev/null
}

ab::git::commit_short() {
  _ab_git_require || return 1
  git rev-parse --short HEAD 2>/dev/null
}

ab::git::commit() {
  _ab_git_require || return 1
  local msg="$1" flags=("${@:2}")
  git commit -m "${msg}" "${flags[@]}" 2>&1
}

ab::git::commit_msg() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}"
  git log -1 --format='%s' "${ref}" 2>/dev/null
}

ab::git::commit_author() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}"
  git log -1 --format='%an <%ae>' "${ref}" 2>/dev/null
}

ab::git::commit_date() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}" fmt="${2:-%Y-%m-%d %H:%M:%S}"
  git log -1 --format="%ad" --date="format:${fmt}" "${ref}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Log
# ---------------------------------------------------------------------------

ab::git::log() {
  _ab_git_require || return 1
  local n="${1:-10}" fmt="${2:-%h %ad %an: %s}"
  git log --format="${fmt}" --date=short -n "${n}" 2>/dev/null
}

ab::git::log_count() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}"
  git rev-list --count "${ref}" 2>/dev/null || printf '0'
}

ab::git::log_since() {
  _ab_git_require || return 1
  local since="$1" fmt="${2:-%h %ad %an: %s}"
  git log --format="${fmt}" --date=short --since="${since}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Tags
# ---------------------------------------------------------------------------

ab::git::tag() {
  _ab_git_require || return 1
  local name="$1" msg="${2:-}"
  if [[ -n "${msg}" ]]; then
    git tag -a "${name}" -m "${msg}" 2>&1
  else
    git tag "${name}" 2>&1
  fi
}

ab::git::tags() {
  _ab_git_require || return 1
  git tag --sort=-version:refname 2>/dev/null
}

ab::git::latest_tag() {
  _ab_git_require || return 1
  git describe --tags --abbrev=0 2>/dev/null || printf ''
}

ab::git::describe() {
  _ab_git_require || return 1
  git describe --tags --always 2>/dev/null
}

# ---------------------------------------------------------------------------
# Diff
# ---------------------------------------------------------------------------

ab::git::diff() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}" flags=("${@:2}")
  git diff "${ref}" "${flags[@]}" 2>/dev/null
}

ab::git::diff_stat() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}"
  git diff --stat "${ref}" 2>/dev/null
}

ab::git::show() {
  _ab_git_require || return 1
  local ref="${1:-HEAD}"
  git show "${ref}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Stash
# ---------------------------------------------------------------------------

ab::git::stash() {
  _ab_git_require || return 1
  local msg="${1:-}"
  if [[ -n "${msg}" ]]; then
    git stash push -m "${msg}" 2>&1
  else
    git stash push 2>&1
  fi
}

ab::git::stash_pop() {
  _ab_git_require || return 1
  git stash pop 2>&1
}

ab::git::stash_list() {
  _ab_git_require || return 1
  git stash list 2>/dev/null
}

# ---------------------------------------------------------------------------
# Merge/Rebase
# ---------------------------------------------------------------------------

ab::git::merge() {
  _ab_git_require || return 1
  local branch="$1" flags=("${@:2}")
  git merge "${branch}" "${flags[@]}" 2>&1
}

ab::git::rebase() {
  _ab_git_require || return 1
  local branch="$1"
  git rebase "${branch}" 2>&1
}

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

ab::git::config_get() {
  _ab_git_require || return 1
  local key="$1" scope="${2:---local}"
  git config "${scope}" "${key}" 2>/dev/null
}

ab::git::config_set() {
  _ab_git_require || return 1
  local key="$1" value="$2" scope="${3:---local}"
  git config "${scope}" "${key}" "${value}" 2>&1
}

# ---------------------------------------------------------------------------
# Contributors
# ---------------------------------------------------------------------------

ab::git::contributors() {
  _ab_git_require || return 1
  git shortlog -sne --all 2>/dev/null
}

ab::git::blame() {
  _ab_git_require || return 1
  local file="$1" flags=("${@:2}")
  git blame "${flags[@]}" "${file}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Hooks
# ---------------------------------------------------------------------------

ab::git::hook_exists() {
  local hook="$1"
  local root
  root="$(ab::git::root 2>/dev/null)" || return 1
  [[ -x "${root}/.git/hooks/${hook}" ]]
}

ab::git::hook_install() {
  local hook="$1" content="$2"
  local root
  root="$(ab::git::root 2>/dev/null)" || return 1
  local hook_file="${root}/.git/hooks/${hook}"
  printf '%s\n' "${content}" >"${hook_file}"
  chmod +x "${hook_file}" 2>/dev/null
}
