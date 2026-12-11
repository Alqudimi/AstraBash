#!/usr/bin/env bash
# ============================================================================
# examples/cli-tool/tool.sh — a tiny multi-command CLI
# Run:
#   bash examples/cli-tool/tool.sh greet  World
#   bash examples/cli-tool/tool.sh greet  World --upper --count 3
#   bash examples/cli-tool/tool.sh now    --format iso
#   bash examples/cli-tool/tool.sh --help
# ============================================================================
set -euo pipefail

AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT}/astrabash.sh" 2>/dev/null
ab::import cli str time fmt

# ---- 1. Declare the application --------------------------------------------
ab::cli::init "tool" "1.0.0" "Demo CLI built with the AstraBash cli module"

# ---- 2. Register flags and options ------------------------------------------
#    add_flag   NAME SHORT LONG [DESCRIPTION]          (boolean)
#    add_option NAME SHORT LONG DEFAULT [DESCRIPTION] (takes a value)
ab::cli::add_flag   "upper" "-u" "--upper"  "Uppercase the output"
ab::cli::add_option "count" "-n" "--count"  "1" "How many times to repeat"

# ---- 3. Commands map to handler functions -----------------------------------
ab::cli::add_command "greet" "cmd_greet" "Greet someone N times"
ab::cli::add_command "now"   "cmd_now"   "Show the current time"

cmd_greet() {
  local who="${1:-world}"
  local n
  n="$(ab::cli::get_option "count")"
  [[ "${n}" =~ ^[0-9]+$ ]] || n=1

  local i msg
  for (( i = 1; i <= n; i++ )); do
    msg="Hello, ${who}! (attempt ${i})"
    if ab::cli::has_flag "upper"; then
      msg="$(ab::str::upper "${msg}")"
    fi
    echo "${msg}"
  done
}

cmd_now() {
  # time module: verified functions — ab::time::now (human readable)
  # and ab::time::format "FMT" (date-style format string)
  ab::time::now
}

# ---- 4. Parse and dispatch ---------------------------------------------------
#    parse fills flags/options/positionals; run() prints --help/--version
#    automatically when those flags are present, else calls the handler.
ab::cli::parse "$@"
ab::cli::run
