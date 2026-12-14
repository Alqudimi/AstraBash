#!/usr/bin/env bash
# =============================================================================
# AstraBash — Production Shell Runtime Framework
# =============================================================================
# Version:  2.3.11
# Website:  https://github.com/astrabash/astrabash
#
# USAGE:
#   source /path/to/astrabash.sh
#
# BOOT MODES (set before sourcing):
#   export AB_BOOT_MODE=fast      # default — load from generated map
#   export AB_BOOT_MODE=scan      # rescan all manifests
#   export AB_BOOT_MODE=minimal   # kernel only, no modules
#   export AB_BOOT_MODE=preload   # fast + eager-load non-lazy modules
#   export AB_BOOT_MODE=ultra     # fastest — zero-find, manifests.cache only
#
# ENVIRONMENT KNOBS:
#   AB_PROFILER_ENABLED=1         # enable profiling
#   AB_RUNTIME_DEBUG=1            # verbose debug output
#   AB_RUNTIME_STRICT=1           # install ERR trap
#   AB_PLUGINS_ENABLED=0          # disable plugin system
#   AB_CAPS_ENABLED=0             # skip capability detection
#   AB_CACHE_DIR=/path/to/cache   # override cache location
#
# QUICK START:
#   source astrabash.sh
#   ab::import str
#   ab::str::trim "  hello  "     # → "hello"
#
# =============================================================================

# Guard against double-sourcing
[[ -n "${_ASTRABASH_LOADED:-}" ]] && return 0
readonly _ASTRABASH_LOADED=1

# ---------------------------------------------------------------------------
# Resolve kernel path (Bash + Zsh portable)
# ---------------------------------------------------------------------------
if [[ -n "${ZSH_VERSION:-}" ]]; then
  # shellcheck disable=SC2296
  _AB_ENTRY="${(%):-%x}"
else
  _AB_ENTRY="${BASH_SOURCE[0]}"
fi
_AB_ENTRY_DIR="$(cd "$(dirname "${_AB_ENTRY}")" && pwd)"

# ---------------------------------------------------------------------------
# Verify runtime directory exists
# ---------------------------------------------------------------------------
if [[ ! -d "${_AB_ENTRY_DIR}/runtime" ]]; then
  printf '[AstraBash] FATAL: runtime/ directory not found in %s\n' \
    "${_AB_ENTRY_DIR}" >&2
  printf '[AstraBash] Is the installation complete? Run: ab build\n' >&2
  return 1 2>/dev/null || exit 1
fi

# ---------------------------------------------------------------------------
# Export the root dir so the kernel can find it
# ---------------------------------------------------------------------------
export AB_ROOT_DIR="${_AB_ENTRY_DIR}"

# ---------------------------------------------------------------------------
# Source the kernel — this is the ONLY source call in this file.
# The kernel loads all subsystems and wires the runtime.
# ---------------------------------------------------------------------------
# shellcheck source=runtime/kernel.sh
source "${_AB_ENTRY_DIR}/runtime/kernel.sh" || {
  printf '[AstraBash] FATAL: kernel failed to load\n' >&2
  return 1 2>/dev/null || exit 1
}

unset _AB_ENTRY _AB_ENTRY_DIR
