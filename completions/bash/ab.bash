#!/usr/bin/env bash
# =============================================================================
# AstraBash — bash completion for the `ab` CLI
# =============================================================================
# Try it for the current session:
#
#   source /path/to/AstraBash/completions/bash/ab.bash
#   ab build<TAB>
#
# Install permanently (pick one):
#
#   echo 'source ~/.local/share/astrabash/completions/bash/ab.bash' >> ~/.bashrc
#   sudo cp completions/bash/ab.bash /etc/bash_completion.d/ab
#
# Design notes:
#   * The command list is STATIC on purpose — completion must never depend
#     on running `ab` (slow, and impossible inside the completion itself).
#     Keep it in sync with the dispatcher at the bottom of bin/ab.
#   * `ab inspect <TAB>` / `ab deps <TAB>` additionally complete MODULE ids
#     when a modules/ tree can be located: $AB_ROOT_DIR, the default
#     install prefix, or the current directory — best effort, degrades
#     silently to nothing when none is found. Completion never prints
#     errors or fails the shell.
#   * No set -e here: a completion function runs inside the user's
#     interactive shell and must be failure-tolerant by construction.
# =============================================================================

_ab_cli_commands="build generate gen bundle doctor outdated validate optimize upgrade health info list inspect deps graph search changelog new profile bench test lint run repl watch-mode init version help"
_ab_cli_flags="--no-color --debug --json --help -h --version -v"

# Fill COMPREPLY with the words matching the current prefix. Uses a while-read
# loop instead of the classic `COMPREPLY=($(compgen ...))` to avoid word
# splitting on module ids (they are identifiers, but stay defensive).
_ab_completions_from_words() {
  COMPREPLY=()
  local _w
  while IFS= read -r _w; do
    COMPREPLY+=("${_w}")
  done < <(compgen -W "$1" -- "$2")
}

# Complete module ids for inspect/deps from the first modules/ tree found.
_ab_completions_modules() {
  COMPREPLY=()
  local _candidate _mf _id
  for _candidate in "${AB_ROOT_DIR:-}" "${HOME}/.local/share/astrabash" "${PWD}"; do
    [[ -n "${_candidate}" && -d "${_candidate}/modules" ]] || continue
    while IFS= read -r -d '' _mf; do
      # Read the module id out of the manifest without sourcing it: sourcing
      # arbitrary manifests inside an interactive shell is exactly what the
      # completion must NOT do.
      _id="$(sed -n 's/^AB_MODULE_ID=//p' "${_mf}" 2>/dev/null | head -1)"
      _id="${_id%\"}"
      _id="${_id#\"}"
      _id="${_id%\'}"
      _id="${_id#\'}"
      if [[ -n "${_id}" ]]; then
        COMPREPLY+=("${_id}")
      fi
    done < <(find "${_candidate}/modules" -maxdepth 2 -name manifest.sh -print0 2>/dev/null)
    if (( ${#COMPREPLY[@]} > 0 )); then
      return 0
    fi
  done
  return 0
}

_ab_completions() {
  local cur prev
  cur="${COMP_WORDS[COMP_CWORD]}"
  if (( COMP_CWORD > 0 )); then
    prev="${COMP_WORDS[COMP_CWORD-1]}"
  else
    prev=""
  fi

  # `ab inspect <TAB>` / `ab deps <TAB>` — module ids
  if [[ "${prev}" == "inspect" || "${prev}" == "deps" ]]; then
    _ab_completions_modules
    return 0
  fi

  # `ab new <TAB>` — scaffold targets
  if [[ "${prev}" == "new" ]]; then
    _ab_completions_from_words "module plugin" "${cur}"
    return 0
  fi

  # `ab list <TAB>` — list targets
  if [[ "${prev}" == "list" ]]; then
    _ab_completions_from_words "modules plugins caps" "${cur}"
    return 0
  fi

  # `ab doctor <TAB>` — repair flag
  if [[ "${prev}" == "doctor" ]]; then
    _ab_completions_from_words "--fix" "${cur}"
    return 0
  fi

  # `ab outdated <TAB>` — output flag
  if [[ "${prev}" == "outdated" ]]; then
    _ab_completions_from_words "--json" "${cur}"
    return 0
  fi

  # First word: the command set; deeper words: global flags.
  if (( COMP_CWORD == 1 )); then
    _ab_completions_from_words "${_ab_cli_commands}" "${cur}"
  else
    _ab_completions_from_words "${_ab_cli_flags}" "${cur}"
  fi
  return 0
}

complete -F _ab_completions ab
