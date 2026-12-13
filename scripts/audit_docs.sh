#!/usr/bin/env bash
# audit_docs.sh — Accuracy audit for docs/api/modules/*.md
# Every ab::… function token referenced by a doc page is checked against the
# REAL framework functions (after importing all modules with ab::import).
#
# Usage:  bash scripts/audit_docs.sh
#         bash scripts/audit_docs.sh --quiet   (only per-page counts + summary)
set -uo pipefail
cd "$(dirname "$0")/.."

QUIET=0
[[ "${1:-}" == "--quiet" ]] && QUIET=1

bash -c '
source astrabash.sh >/dev/null 2>&1
while IFS= read -r mod; do
  ab::import "$mod" >/dev/null 2>&1 || true
done < <(grep -oE "modules/[a-z0-9_]+$" generated/index.sh | sed "s|modules/||" | sort -u)
declare -F | awk "{print \$3}" | grep "^ab::" | sort
' > /tmp/ab_real_functions.txt

total_ghosts=0
pages_with_ghosts=0
for page in docs/api/modules/*.md; do
  mod="$(basename "$page" .md)"
  ghosts=()
  foreign=""
  while IFS= read -r tok; do
    [[ "$tok" == "ab::import" || "$tok" == "ab::version" ]] && continue
    if grep -qxF "$tok" /tmp/ab_real_functions.txt; then
      continue
    fi
    if [[ "$tok" == ab::"${mod}"::* || "$tok" == ab::"${mod}" ]]; then
      ghosts+=("$tok")
    else
      foreign="$foreign $tok"
    fi
  done < <(grep -oE 'ab::[a-z0-9_]+(::[a-z0-9_]+)?' "$page" | sort -u)

  if ((${#ghosts[@]})); then
    pages_with_ghosts=$((pages_with_ghosts+1))
    total_ghosts=$((total_ghosts+${#ghosts[@]}))
    if ((QUIET == 0)); then
      echo "GHOSTS in $page (${#ghosts[@]}):"
      printf '    %s\n' "${ghosts[@]}"
    else
      echo "GHOSTS in $page (${#ghosts[@]})"
    fi
  fi
  for f in $foreign; do
    grep -qxF "$f" /tmp/ab_real_functions.txt || echo "BROKEN-REF in $page: $f"
  done
done
echo "=== pages_with_ghosts=${pages_with_ghosts} total_ghost_refs=${total_ghosts} ==="
