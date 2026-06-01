#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Execution Context Manager
# =============================================================================
# Provides a scoped key-value context stack similar to Python's contextvars
# or Go's context.Context. Components can push/pop frames, set/get values,
# and execute code blocks within a named context scope.
#
# Use cases:
#   - Propagating request IDs, correlation tokens, trace IDs across calls
#   - Scoped configuration overrides (e.g., temp log level for a block)
#   - Clean resource management (push resources → pop → auto-cleanup)
#
# Public API:
#   ab::context::push  FRAME_NAME [KEY VALUE ...]
#   ab::context::pop
#   ab::context::get   KEY
#   ab::context::set   KEY VALUE
#   ab::context::unset KEY
#   ab::context::has   KEY
#   ab::context::frame_name
#   ab::context::depth
#   ab::context::with  FRAME_NAME FUNC [ARGS...] — scoped execution
#   ab::context::dump
# =============================================================================

[[ -n "${_AB_CONTEXT_LOADED:-}" ]] && return 0
readonly _AB_CONTEXT_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"

# ---------------------------------------------------------------------------
# Context stack storage
# _AB_CTX_STACK_NAMES  — indexed array of frame names (stack order)
# _AB_CTX_DATA_<depth> — flat key=value store per depth level (assoc array)
# _AB_CTX_DEPTH        — current stack depth (0 = empty)
# ---------------------------------------------------------------------------

ab::compat::declare_array  _AB_CTX_STACK_NAMES
_AB_CTX_DEPTH=0

# ---------------------------------------------------------------------------
# Internal: get the assoc-array name for the current or given depth
# ---------------------------------------------------------------------------
_ab_ctx_arr_name() {
  printf '_AB_CTX_D%d' "${1:-${_AB_CTX_DEPTH}}"
}

# ---------------------------------------------------------------------------
# ab::context::push FRAME_NAME [KEY VALUE ...]
# Push a new context frame. Optional KEY VALUE pairs initialize the frame.
# ---------------------------------------------------------------------------
ab::context::push() {
  local frame_name="${1:-unnamed}"
  shift

  _AB_CTX_DEPTH=$(( _AB_CTX_DEPTH + 1 ))
  _AB_CTX_STACK_NAMES[${_AB_CTX_DEPTH}]="${frame_name}"

  local arr_name
  arr_name="$(_ab_ctx_arr_name "${_AB_CTX_DEPTH}")"
  ab::compat::declare_assoc "${arr_name}"

  # Initialize with provided key-value pairs
  while [[ $# -ge 2 ]]; do
    local k="$1" v="$2"
    shift 2
    ab::compat::assoc_set "${arr_name}" "${k}" "${v}"
  done
}

# ---------------------------------------------------------------------------
# ab::context::pop
# Pop the current context frame. Clears all its data.
# ---------------------------------------------------------------------------
ab::context::pop() {
  if [[ "${_AB_CTX_DEPTH}" -le 0 ]]; then
    printf '[context] WARN: pop() called on empty stack\n' >&2
    return 1
  fi

  local arr_name
  arr_name="$(_ab_ctx_arr_name "${_AB_CTX_DEPTH}")"

  # Clear the frame data
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    eval "typeset -gA ${arr_name}=()"
  else
    eval "${arr_name}=()"
  fi

  unset "_AB_CTX_STACK_NAMES[${_AB_CTX_DEPTH}]"
  _AB_CTX_DEPTH=$(( _AB_CTX_DEPTH - 1 ))
}

# ---------------------------------------------------------------------------
# ab::context::get KEY
# Get value for KEY. Walks the stack from top to bottom (lexical scoping).
# Returns empty string and exit code 1 if not found.
# ---------------------------------------------------------------------------
ab::context::get() {
  local key="$1"
  local d

  for (( d = _AB_CTX_DEPTH; d >= 1; d-- )); do
    local arr_name
    arr_name="$(_ab_ctx_arr_name "${d}")"
    if ab::compat::assoc_has "${arr_name}" "${key}"; then
      ab::compat::assoc_get "${arr_name}" "${key}"
      return 0
    fi
  done

  return 1
}

# ---------------------------------------------------------------------------
# ab::context::set KEY VALUE
# Set a value in the current (top) frame.
# ---------------------------------------------------------------------------
ab::context::set() {
  local key="$1" val="$2"
  if [[ "${_AB_CTX_DEPTH}" -le 0 ]]; then
    printf '[context] WARN: set() called on empty stack — auto-pushing root frame\n' >&2
    ab::context::push "root"
  fi

  local arr_name
  arr_name="$(_ab_ctx_arr_name "${_AB_CTX_DEPTH}")"
  ab::compat::assoc_set "${arr_name}" "${key}" "${val}"
}

# ---------------------------------------------------------------------------
# ab::context::unset KEY
# Remove a key from the current frame.
# ---------------------------------------------------------------------------
ab::context::unset() {
  local key="$1"
  if [[ "${_AB_CTX_DEPTH}" -le 0 ]]; then
    return 1
  fi
  local arr_name
  arr_name="$(_ab_ctx_arr_name "${_AB_CTX_DEPTH}")"
  ab::compat::assoc_unset "${arr_name}" "${key}"
}

# ---------------------------------------------------------------------------
# ab::context::has KEY
# Returns 0 if KEY exists anywhere in the context stack.
# ---------------------------------------------------------------------------
ab::context::has() {
  local key="$1"
  local d
  for (( d = _AB_CTX_DEPTH; d >= 1; d-- )); do
    local arr_name
    arr_name="$(_ab_ctx_arr_name "${d}")"
    if ab::compat::assoc_has "${arr_name}" "${key}"; then
      return 0
    fi
  done
  return 1
}

# ---------------------------------------------------------------------------
# ab::context::frame_name
# Returns the name of the current (top) frame.
# ---------------------------------------------------------------------------
ab::context::frame_name() {
  if [[ "${_AB_CTX_DEPTH}" -le 0 ]]; then
    printf '(empty)'
    return
  fi
  printf '%s' "${_AB_CTX_STACK_NAMES[${_AB_CTX_DEPTH}]}"
}

# ---------------------------------------------------------------------------
# ab::context::depth
# Returns the current stack depth.
# ---------------------------------------------------------------------------
ab::context::depth() {
  printf '%d' "${_AB_CTX_DEPTH}"
}

# ---------------------------------------------------------------------------
# ab::context::with FRAME_NAME FUNC [ARGS...]
# Execute FUNC inside a new context frame, then auto-pop regardless of result.
# The frame name is available to FUNC via ab::context::frame_name.
# ---------------------------------------------------------------------------
ab::context::with() {
  local frame_name="$1" func="$2"
  shift 2

  ab::context::push "${frame_name}"
  local rc=0
  "${func}" "$@" || rc=$?
  ab::context::pop

  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::context::with_vars FRAME_NAME KEY VALUE [KEY VALUE ...] FUNC [ARGS...]
# Push a frame pre-populated with key-value pairs, run FUNC, then pop.
# ---------------------------------------------------------------------------
ab::context::with_vars() {
  local frame_name="$1"
  shift

  # Collect key-value pairs until we hit a non-kv token (function name)
  local -a kvs=()
  while [[ $# -ge 2 ]]; do
    local maybe_fn="$1"
    if ab::compat::function_exists "${maybe_fn}"; then
      break
    fi
    kvs+=("$1" "$2")
    shift 2
  done

  local func="$1"
  shift

  ab::context::push "${frame_name}" "${kvs[@]+"${kvs[@]}"}"
  local rc=0
  "${func}" "$@" || rc=$?
  ab::context::pop

  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::context::clear
# Clear all context frames (reset the entire stack).
# ---------------------------------------------------------------------------
ab::context::clear() {
  local d
  for (( d = _AB_CTX_DEPTH; d >= 1; d-- )); do
    local arr_name
    arr_name="$(_ab_ctx_arr_name "${d}")"
    if [[ "${AB_SHELL}" == "zsh" ]]; then
      eval "typeset -gA ${arr_name}=()"
    else
      eval "${arr_name}=()"
    fi
  done
  _AB_CTX_STACK_NAMES=()
  _AB_CTX_DEPTH=0
}

# ---------------------------------------------------------------------------
# ab::context::dump
# Print the full context stack to stderr (debugging).
# ---------------------------------------------------------------------------
ab::context::dump() {
  printf '\n\033[1;36m── Context Stack (depth=%d) ──\033[0m\n' "${_AB_CTX_DEPTH}"
  if [[ "${_AB_CTX_DEPTH}" -le 0 ]]; then
    printf '  (empty)\n\n'
    return
  fi

  local d
  for (( d = _AB_CTX_DEPTH; d >= 1; d-- )); do
    local frame="${_AB_CTX_STACK_NAMES[${d}]:-unnamed}"
    local arr_name
    arr_name="$(_ab_ctx_arr_name "${d}")"
    local depth_label=$(( _AB_CTX_DEPTH - d + 1 ))
    printf '  \033[1;33m[%d] %s\033[0m\n' "${d}" "${frame}"

    local keys
    keys="$(ab::compat::assoc_keys "${arr_name}" 2>/dev/null)"
    if [[ -z "${keys}" ]]; then
      printf '      (empty frame)\n'
    else
      local k
      for k in ${keys}; do
        local v
        v="$(ab::compat::assoc_get "${arr_name}" "${k}")"
        printf '      \033[0;37m%s\033[0m = \033[0;32m%s\033[0m\n' "${k}" "${v}"
      done
    fi
  done
  printf '\n'
}
