#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
AB_BOOT_MODE=minimal
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ✔ %s\n' "$1"; }
not_ok() { fail=$((fail + 1)); printf '  ✖ %s\n' "$1"; }

ab::registry::register_module resolver_edge_base /tmp/resolver-edge-base
ab::registry::register_module resolver_edge_left /tmp/resolver-edge-left
ab::registry::register_module resolver_edge_right /tmp/resolver-edge-right
ab::registry::set_deps resolver_edge_base
ab::registry::set_deps resolver_edge_left resolver_edge_base
ab::registry::set_deps resolver_edge_right resolver_edge_base

order="$(ab::resolver::resolve_list 'resolver_edge_left resolver_edge_right')"
if [[ "${order}" == *resolver_edge_base*resolver_edge_left*resolver_edge_right* ]]; then
  ok "shared dependencies are emitted before dependants"
else
  not_ok "shared dependencies are emitted before dependants"
fi

ab::registry::register_module resolver_edge_cycle_a /tmp/resolver-edge-a
ab::registry::register_module resolver_edge_cycle_b /tmp/resolver-edge-b
ab::registry::set_deps resolver_edge_cycle_a resolver_edge_cycle_b
ab::registry::set_deps resolver_edge_cycle_b resolver_edge_cycle_a
if ab::resolver::resolve resolver_edge_cycle_a >/dev/null 2>&1; then
  not_ok "dependency cycles are rejected"
else
  ok "dependency cycles are rejected"
fi

printf '  Passed:  %d\n' "${pass}"
printf '  Failed:  %d\n' "${fail}"
[[ "${fail}" -eq 0 ]]
