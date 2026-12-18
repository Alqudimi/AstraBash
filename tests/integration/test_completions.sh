#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/integration/test_completions.sh
# =============================================================================
# Shell completions shipped in completions/: the bash completion function is
# exercised for real (registration + every context), the zsh file is checked
# against its structural contract (zsh -n when zsh is available), and the
# installer integration is asserted statically.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033✔\033 %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033✖\033 %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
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
_t_hdr() { printf '\n\033── %s ──\033\n' "$1"; }
_t_contains() {
  local name="$1" haystack="$2" needle="$3"
  [[ "${haystack}" == *"${needle}"* ]] && _t_ok "${name}" || _t_fail "${name}" "*${needle}*" "${haystack:0:60}"
}

_BASH_COMP="${AB_ROOT_DIR}/completions/bash/ab.bash"
_ZSH_COMP="${AB_ROOT_DIR}/completions/zsh/_ab"

# Run the completion function inside a clean shell and print one COMPREPLY
# entry per line. Arguments: the fake COMP_WORDS array contents.
_comp_run() {
  local -a words=()
  local cword
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --cword) cword="$2"; shift 2 ;;
      *) words+=("$1"); shift ;;
    esac
  done
  bash -c "
    source '${_BASH_COMP}'
    COMP_WORDS=(${words[*]+"${words[*]}"}); COMP_CWORD=${cword}
    AB_ROOT_DIR='${AB_ROOT_DIR}'
    _ab_completions
    printf '%s\n' \"\${COMPREPLY[@]}\"
  "
}

# ---------------------------------------------------------------------------
# Files and syntax
# ---------------------------------------------------------------------------
_t_hdr "completions: files"
_t_true "bash completion file exists" bash -c "[[ -f '${_BASH_COMP}' ]]"
_t_true "zsh completion file exists" bash -c "[[ -f '${_ZSH_COMP}' ]]"
_t_true "bash completion: bash -n clean" bash -n "${_BASH_COMP}"
_t_true "zsh completion: #compdef ab header" \
  bash -c "head -1 '${_ZSH_COMP}' | grep -q '^#compdef ab\$'"

# ---------------------------------------------------------------------------
# Registration
# ---------------------------------------------------------------------------
_t_hdr "completions: bash registration"
comp_out="$(bash -c "source '${_BASH_COMP}' && complete -p ab 2>/dev/null")"
_t_contains "complete -p ab points at _ab_completions" "${comp_out}" "_ab_completions"

# ---------------------------------------------------------------------------
# First word: the command set
# ---------------------------------------------------------------------------
_t_hdr "completions: first word"
first_word="$(_comp_run --cword 1 ab '')"
_t_contains "completes build" "${first_word}" "build"
_t_contains "completes doctor" "${first_word}" "doctor"
_t_contains "completes outdated" "${first_word}" "outdated"
_t_contains "completes watch-mode" "${first_word}" "watch-mode"
_t_contains "completes version" "${first_word}" "version"

prefix_word="$(_comp_run --cword 1 ab bu)"
_t_contains "prefix bu: build" "${prefix_word}" "build"
_t_contains "prefix bu: bundle" "${prefix_word}" "bundle"
_t_false "prefix bu: not doctor" bash -c "[[ '$(printf '%s\n' "${prefix_word}")' == *doctor* ]]"

# ---------------------------------------------------------------------------
# Subcommand contexts
# ---------------------------------------------------------------------------
_t_hdr "completions: subcommand contexts"
new_word="$(_comp_run --cword 2 ab new '')"
_t_contains "ab new: module" "${new_word}" "module"
_t_contains "ab new: plugin" "${new_word}" "plugin"

list_word="$(_comp_run --cword 2 ab list '')"
_t_contains "ab list: modules" "${list_word}" "modules"
_t_contains "ab list: plugins" "${list_word}" "plugins"
_t_contains "ab list: caps" "${list_word}" "caps"

doc_word="$(_comp_run --cword 2 ab doctor '')"
_t_eq "ab doctor: --fix" "--fix" "${doc_word}"

out_word="$(_comp_run --cword 2 ab outdated '')"
_t_eq "ab outdated: --json" "--json" "${out_word}"

# ---------------------------------------------------------------------------
# Dynamic module ids for inspect/deps
# ---------------------------------------------------------------------------
_t_hdr "completions: module ids"
mod_word="$(_comp_run --cword 2 ab inspect '')"
_t_contains "ab inspect: completes task" "${mod_word}" "task"
_t_contains "ab inspect: completes str" "${mod_word}" "str"
deps_word="$(_comp_run --cword 2 ab deps '')"
_t_contains "ab deps: completes json" "${deps_word}" "json"

# Without a resolvable modules/ tree the completion degrades silently.
mod_empty="$(bash -c "
  source '${_BASH_COMP}'
  COMP_WORDS=(ab inspect ''); COMP_CWORD=2
  AB_ROOT_DIR='/nonexistent-root'
  cd /
  _ab_completions
  printf 'count=%d' \"\${#COMPREPLY[@]}\"
" 2>/dev/null)"
_t_eq "ab inspect: no modules tree degrades to empty" "count=0" "${mod_empty}"

# ---------------------------------------------------------------------------
# zsh file
# ---------------------------------------------------------------------------
_t_hdr "completions: zsh"
if command -v zsh >/dev/null 2>&1; then
  _t_true "zsh -n passes" zsh -n "${_ZSH_COMP}"
else
  _t_ok "zsh not installed — zsh -n skipped (header contract checked above)"
fi

# ---------------------------------------------------------------------------
# Installer integration
# ---------------------------------------------------------------------------
_t_hdr "completions: installer"
_t_true "install.sh installs bash completion" \
  bash -c "grep -q 'completions/bash/ab.bash' '${AB_ROOT_DIR}/install.sh'"
_t_true "install.sh installs zsh completion" \
  bash -c "grep -q 'completions/zsh/_ab' '${AB_ROOT_DIR}/install.sh'"
_t_true "install.sh mentions completions hint" \
  bash -c "grep -q 'Shell completions (optional)' '${AB_ROOT_DIR}/install.sh'"

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Completions Test Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
