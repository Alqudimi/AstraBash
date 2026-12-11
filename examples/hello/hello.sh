#!/usr/bin/env bash
# ============================================================================
# examples/hello/hello.sh — the smallest useful AstraBash program
# Run:  bash examples/hello/hello.sh
# ============================================================================
set -euo pipefail

# Locate the AstraBash root relative to THIS script (works on any clone)
AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ ! -f "${AB_ROOT}/astrabash.sh" ]]; then
  printf 'astrabash.sh not found at %s — run this script from inside a clone.\n' "${AB_ROOT}" >&2
  exit 1
fi

# Boot the framework. The welcome banner goes to stderr, so `2>/dev/null`
# keeps the script's own stdout clean (useful when capturing output).
source "${AB_ROOT}/astrabash.sh" 2>/dev/null

# Import only what you need — modules are lazy-loaded on demand.
ab::import str fmt log

# ---- str: text manipulation ------------------------------------------------
NAME="$(ab::str::trim "   AstraBash   ")"     # → "AstraBash"
UPPER="$(ab::str::upper "${NAME}")"           # → "ASTRABASH"

# ---- fmt: human-readable formatting ----------------------------------------
SIZE="$(ab::fmt::bytes 1536)"                 # → "1.0 KB"

# ---- log: leveled logging — INFO/DEBUG to stdout, WARN/ERROR/FATAL to stderr
ab::log::info "Hello from ${NAME}!"
ab::log::info "Uppercase:     ${UPPER}"
ab::log::info "1536 bytes is: ${SIZE}"

echo "Done."
