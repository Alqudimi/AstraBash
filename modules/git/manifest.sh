#!/usr/bin/env bash
# Manifest: git — Git repository integration utilities

AB_MODULE_ID="git"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Git integration: repo info, branch ops, status, log, tags, stash, hooks"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str" "semver")
AB_MODULE_REQUIRES=("git")
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("git" "vcs" "devtools")
AB_MODULE_CAPABILITIES=("git")
AB_MODULE_EXPORTS=(
  "ab::git::is_repo"
  "ab::git::root"
  "ab::git::branch"
  "ab::git::branches"
  "ab::git::current_branch"
  "ab::git::remote"
  "ab::git::remotes"
  "ab::git::status"
  "ab::git::is_clean"
  "ab::git::is_dirty"
  "ab::git::staged_files"
  "ab::git::unstaged_files"
  "ab::git::untracked_files"
  "ab::git::commit"
  "ab::git::commit_hash"
  "ab::git::commit_short"
  "ab::git::commit_msg"
  "ab::git::commit_author"
  "ab::git::commit_date"
  "ab::git::log"
  "ab::git::log_count"
  "ab::git::log_since"
  "ab::git::tag"
  "ab::git::tags"
  "ab::git::latest_tag"
  "ab::git::describe"
  "ab::git::diff"
  "ab::git::diff_stat"
  "ab::git::show"
  "ab::git::stash"
  "ab::git::stash_pop"
  "ab::git::stash_list"
  "ab::git::checkout"
  "ab::git::fetch"
  "ab::git::pull"
  "ab::git::push"
  "ab::git::merge"
  "ab::git::rebase"
  "ab::git::clone"
  "ab::git::config_get"
  "ab::git::config_set"
  "ab::git::contributors"
  "ab::git::blame"
  "ab::git::hook_install"
  "ab::git::hook_exists"
)
