#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Profiling & Execution Tracing System
# =============================================================================
# Tracks module load times, function call counts, wall-clock durations,
# and cache hit/miss ratios. Designed for zero-overhead when disabled.
# =============================================================================

[[ -n "${_AB_PROFILER_LOADED:-}" ]] && return 0
readonly _AB_PROFILER_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
AB_PROFILER_ENABLED="${AB_PROFILER_ENABLED:-0}"

ab::compat::declare_assoc _AB_PROF_TIMERS      # name → start_ns
ab::compat::declare_assoc _AB_PROF_DURATIONS   # name → cumulative_ms (float-ish via integer μs)
ab::compat::declare_assoc _AB_PROF_COUNTS      # name → invocation count
ab::compat::declare_assoc _AB_PROF_MODULE_LOAD # module_id → load_duration_ms

_AB_PROF_BOOT_NS=0
_AB_PROF_BOOT_MS=0
declare -g _AB_PROF_EVENTS=""

# ---------------------------------------------------------------------------
# Control
# ---------------------------------------------------------------------------
ab::profiler::enable() { AB_PROFILER_ENABLED=1; }
ab::profiler::disable() { AB_PROFILER_ENABLED=0; }
ab::profiler::is_enabled() { [[ "${AB_PROFILER_ENABLED}" == "1" ]]; }

ab::profiler::record_boot() {
  _AB_PROF_BOOT_NS="$(ab::compat::hrtime_ns)"
  _AB_PROF_BOOT_MS="$(ab::compat::hrtime_ms)"
}

# ---------------------------------------------------------------------------
# Timer API — start/stop named timers
# ---------------------------------------------------------------------------

ab::profiler::start() {
  [[ "${AB_PROFILER_ENABLED}" != "1" ]] && return 0
  local name="$1"
  ab::compat::assoc_set _AB_PROF_TIMERS "${name}" "$(ab::compat::hrtime_ns)"
}

# Stop timer, accumulate duration in microseconds, increment count
# Prints elapsed_ms if second arg is "print"
ab::profiler::stop() {
  [[ "${AB_PROFILER_ENABLED}" != "1" ]] && return 0
  local name="$1" print_flag="${2:-}"
  local now
  now="$(ab::compat::hrtime_ns)"

  if ! ab::compat::assoc_has _AB_PROF_TIMERS "${name}"; then
    return 1
  fi
  local start
  start="$(ab::compat::assoc_get _AB_PROF_TIMERS "${name}")"
  local elapsed_us=$(((now - start) / 1000))

  local prev_dur=0
  ab::compat::assoc_has _AB_PROF_DURATIONS "${name}" &&
    prev_dur="$(ab::compat::assoc_get _AB_PROF_DURATIONS "${name}")"

  ab::compat::assoc_set _AB_PROF_DURATIONS "${name}" $((prev_dur + elapsed_us))

  local prev_count=0
  ab::compat::assoc_has _AB_PROF_COUNTS "${name}" &&
    prev_count="$(ab::compat::assoc_get _AB_PROF_COUNTS "${name}")"
  ab::compat::assoc_set _AB_PROF_COUNTS "${name}" $((prev_count + 1))

  ab::compat::assoc_unset _AB_PROF_TIMERS "${name}"

  if [[ "${print_flag}" == "print" ]]; then
    printf '%d.%03dms' $((elapsed_us / 1000)) $((elapsed_us % 1000))
  fi
}

# Measure a command's execution time
# Usage: ab::profiler::measure NAME CMD [ARGS...]
ab::profiler::measure() {
  local name="$1"
  shift
  ab::profiler::start "${name}"
  "$@"
  local rc=$?
  ab::profiler::stop "${name}"
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Module load tracking
# ---------------------------------------------------------------------------
ab::profiler::record_module_load() {
  [[ "${AB_PROFILER_ENABLED}" != "1" ]] && return 0
  local module_id="$1" duration_ms="$2"
  ab::compat::assoc_set _AB_PROF_MODULE_LOAD "${module_id}" "${duration_ms}"
  _AB_PROF_EVENTS+="MODULE_LOAD ${module_id} ${duration_ms}ms"$'\n'
}

# ---------------------------------------------------------------------------
# Function call tracing (wrap a function with a profiler shim)
# Usage: ab::profiler::trace_function FUNCNAME
# Renames FUNCNAME → __ab_prof_orig_FUNCNAME and installs timing wrapper
# ---------------------------------------------------------------------------
ab::profiler::trace_function() {
  [[ "${AB_PROFILER_ENABLED}" != "1" ]] && return 0
  local fname="$1"
  if ! ab::compat::function_exists "${fname}"; then
    return 1
  fi
  # Only instrument once
  if ab::compat::function_exists "__ab_prof_orig_${fname}"; then
    return 0
  fi
  local body
  body="$(declare -f "${fname}" 2>/dev/null | tail -n +3 | head -n -1)"
  eval "__ab_prof_orig_${fname}() { ${body}; }"
  eval "${fname}() {
    ab::profiler::start '${fname}'
    __ab_prof_orig_${fname} \"\$@\"
    local __ab_prof_rc=\$?
    ab::profiler::stop '${fname}'
    return \${__ab_prof_rc}
  }"
}

# ---------------------------------------------------------------------------
# Report output
# ---------------------------------------------------------------------------
ab::profiler::report() {
  local format="${1:-text}"
  local boot_elapsed_ms=0
  if [[ "${_AB_PROF_BOOT_MS}" != "0" ]]; then
    boot_elapsed_ms=$(($(ab::compat::hrtime_ms) - _AB_PROF_BOOT_MS))
  fi

  if [[ "${format}" == "json" ]]; then
    _ab_profiler_report_json "${boot_elapsed_ms}"
  else
    _ab_profiler_report_text "${boot_elapsed_ms}"
  fi
}

_ab_profiler_report_text() {
  local boot_ms="$1"
  printf '\n\033[1;36m╔══════════════════════════════════════════════════════╗\033[0m\n'
  printf '\033[1;36m║           AstraBash Profiler Report                  ║\033[0m\n'
  printf '\033[1;36m╚══════════════════════════════════════════════════════╝\033[0m\n'
  printf '\n  \033[1;33mRuntime since boot:\033[0m %dms\n' "${boot_ms}"

  printf '\n  \033[1;33m── Module Load Times ──\033[0m\n'
  local id
  for id in $(ab::compat::assoc_keys _AB_PROF_MODULE_LOAD | tr ' ' '\n' | sort); do
    local dur
    dur="$(ab::compat::assoc_get _AB_PROF_MODULE_LOAD "${id}")"
    printf '  %-30s  %6s\n' "${id}" "${dur}"
  done

  printf '\n  \033[1;33m── Function Timing ──\033[0m\n'
  printf '  %-40s  %10s  %8s  %12s\n' "Function" "Total(ms)" "Calls" "Avg(ms)"
  printf '  %s\n' "$(printf '%0.s─' {1..78})"

  local name
  for name in $(ab::compat::assoc_keys _AB_PROF_DURATIONS | tr ' ' '\n' | sort); do
    local total_us count avg_us
    total_us="$(ab::compat::assoc_get _AB_PROF_DURATIONS "${name}")"
    count="$(ab::compat::assoc_get _AB_PROF_COUNTS "${name}")"
    avg_us=$((count > 0 ? total_us / count : 0))
    printf '  %-40s  %7d.%03d  %8d  %8d.%03d\n' \
      "${name}" \
      $((total_us / 1000)) $((total_us % 1000)) \
      "${count}" \
      $((avg_us / 1000)) $((avg_us % 1000))
  done
  printf '\n'
}

_ab_profiler_report_json() {
  local boot_ms="$1"
  printf '{\n  "boot_ms": %d,\n  "modules": {\n' "${boot_ms}"
  local id first=1
  for id in $(ab::compat::assoc_keys _AB_PROF_MODULE_LOAD | tr ' ' '\n' | sort); do
    local dur
    dur="$(ab::compat::assoc_get _AB_PROF_MODULE_LOAD "${id}")"
    [[ "${first}" == "0" ]] && printf ','
    printf '\n    "%s": "%s"' "${id}" "${dur}"
    first=0
  done
  printf '\n  },\n  "functions": {\n'
  local name first2=1
  for name in $(ab::compat::assoc_keys _AB_PROF_DURATIONS | tr ' ' '\n' | sort); do
    local total_us count
    total_us="$(ab::compat::assoc_get _AB_PROF_DURATIONS "${name}")"
    count="$(ab::compat::assoc_get _AB_PROF_COUNTS "${name}")"
    [[ "${first2}" == "0" ]] && printf ','
    printf '\n    "%s": {"total_us": %d, "calls": %d}' "${name}" "${total_us}" "${count}"
    first2=0
  done
  printf '\n  }\n}\n'
}

ab::profiler::reset() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA _AB_PROF_TIMERS=()
    typeset -gA _AB_PROF_DURATIONS=()
    typeset -gA _AB_PROF_COUNTS=()
    typeset -gA _AB_PROF_MODULE_LOAD=()
  else
    _AB_PROF_TIMERS=()
    _AB_PROF_DURATIONS=()
    _AB_PROF_COUNTS=()
    _AB_PROF_MODULE_LOAD=()
  fi
  _AB_PROF_EVENTS=""
}

# ---------------------------------------------------------------------------
# Checkpoint — record a named milestone with elapsed time since boot
# Usage: ab::profiler::checkpoint NAME
# ---------------------------------------------------------------------------
ab::profiler::checkpoint() {
  [[ "${AB_PROFILER_ENABLED}" != "1" ]] && return 0
  local name="$1"
  local now elapsed=0
  now="$(ab::compat::hrtime_ms)"
  if [[ "${_AB_PROF_BOOT_MS}" != "0" ]]; then
    elapsed=$((now - _AB_PROF_BOOT_MS))
  fi
  _AB_PROF_EVENTS+="CHECKPOINT ${name} +${elapsed}ms"$'\n'
  if [[ "${AB_RUNTIME_DEBUG:-0}" == "1" ]]; then
    printf '\033[0;90m[profiler] checkpoint: %-30s  +%dms\033[0m\n' \
      "${name}" "${elapsed}" >&2
  fi
}

ab::profiler::list_checkpoints() {
  printf '%s' "${_AB_PROF_EVENTS}" | grep '^CHECKPOINT' || true
}

# ---------------------------------------------------------------------------
# top_n — report the N slowest tracked functions
# Usage: ab::profiler::top_n [N=10]
# ---------------------------------------------------------------------------
ab::profiler::top_n() {
  local n="${1:-10}"
  printf '\n  \033[1;33m── Top %d Slowest Functions ──\033[0m\n' "${n}"
  printf '  %-40s  %10s  %8s\n' "Function" "Total(ms)" "Calls"
  printf '  %s\n' "$(printf '%0.s─' {1..62})"

  local name
  local -a pairs=()
  for name in $(ab::compat::assoc_keys _AB_PROF_DURATIONS | tr ' ' '\n'); do
    local total_us
    total_us="$(ab::compat::assoc_get _AB_PROF_DURATIONS "${name}")"
    pairs+=("${total_us}:${name}")
  done

  # Sort numerically descending — pure shell bubble sort for small N
  local -a sorted=()
  local -i i j len="${#pairs[@]}"
  for ((i = 0; i < len; i++)); do sorted+=("${pairs[$i]}"); done
  for ((i = 0; i < len - 1; i++)); do
    for ((j = 0; j < len - i - 1; j++)); do
      local va="${sorted[$j]%%:*}" vb="${sorted[$((j + 1))]%%:*}"
      if ((va < vb)); then
        local tmp="${sorted[$j]}"
        sorted[$j]="${sorted[$((j + 1))]}"
        sorted[$((j + 1))]="${tmp}"
      fi
    done
  done

  local printed=0
  for entry in "${sorted[@]}"; do
    ((printed >= n)) && break
    local total_us="${entry%%:*}" fname="${entry#*:}"
    local count
    count="$(ab::compat::assoc_get _AB_PROF_COUNTS "${fname}")"
    printf '  %-40s  %7d.%03d  %8d\n' \
      "${fname}" $((total_us / 1000)) $((total_us % 1000)) "${count}"
    printed=$((printed + 1))
  done
  printf '\n'
}

# ---------------------------------------------------------------------------
# summary — one-line boot summary (always available, even when disabled)
# ---------------------------------------------------------------------------
ab::profiler::summary() {
  local boot_ms=0
  if [[ "${_AB_PROF_BOOT_MS}" != "0" ]]; then
    boot_ms=$(($(ab::compat::hrtime_ms) - _AB_PROF_BOOT_MS))
  fi
  local n_modules n_funcs
  ab::compat::assoc_count _AB_PROF_MODULE_LOAD n_modules
  ab::compat::assoc_count _AB_PROF_DURATIONS n_funcs
  printf 'boot=%dms modules_loaded=%d timers_active=%d\n' \
    "${boot_ms}" "${n_modules}" "${n_funcs}"
}
