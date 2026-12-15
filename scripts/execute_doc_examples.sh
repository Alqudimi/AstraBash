#!/usr/bin/env bash
# execute_doc_examples.sh — extract the complete-script examples from the
# new ansi.md / assert.md pages and RUN them (proof they are copy-paste
# runnable). Each block must contain its signature line before it is run,
# so an extraction bug can never report a false EXEC-OK.
set -u
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
FAILS=0

run_block() {  # run_block <page> <label> <script-file>
  if bash "$3" >"${WORK}/out.txt" 2>&1; then
    printf 'EXEC-OK   %s :: %s\n' "$1" "$2"
  else
    printf 'EXEC-FAIL %s :: %s (rc=%s)\n' "$1" "$2" "$?"
    sed -n '1,30p' "${WORK}/out.txt"
    FAILS=$((FAILS+1))
  fi
}

# extract_block <page> <out> <0-based-index> <required-signature-substring>
extract_block() {
  python3 - "$1" "$3" "$4" "$2" <<'PY'
import sys
page, idx, sig, out = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
text = open(page, encoding='utf-8').read()
segs = text.split('```')
codes = []
for i in range(1, len(segs) - 1, 2):
    seg = segs[i]
    if seg.startswith('bash'):
        body = seg.split('\n', 1)[1] if '\n' in seg else ''
        codes.append(body)
if idx >= len(codes):
    sys.exit(f"EXTRACT-ERROR: block {idx} requested, page has {len(codes)} bash blocks")
body = codes[idx]
if sig not in body:
    sys.exit(f"EXTRACT-ERROR: block {idx} of {page} lacks signature [{sig}] — page layout changed?")
open(out, 'w', encoding='utf-8').write(body)
print(f"extracted block {idx} of {page} ({len(body.splitlines())} lines)")
PY
}

ansi_page="${AB_ROOT_DIR}/docs/api/modules/ansi.md"
assert_page="${AB_ROOT_DIR}/docs/api/modules/assert.md"

# Block indices confirmed by counting bash fences on each page.
extract_block "$ansi_page"   "${WORK}/ansi_quick.sh"    1 "ab::ansi::cursor_save"     && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_quick.sh"     && run_block "ansi.md"   "quick start"          "${WORK}/ansi_quick.sh"     || FAILS=$((FAILS+1))
extract_block "$ansi_page"   "${WORK}/ansi_prog.sh"    16 "[[ -t 1 ]]"               && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_prog.sh"     && run_block "ansi.md"   "animated progress"    "${WORK}/ansi_prog.sh"      || FAILS=$((FAILS+1))
extract_block "$ansi_page"   "${WORK}/ansi_safe.sh"    17 "report ok"                && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_safe.sh"     && run_block "ansi.md"   "safe color"           "${WORK}/ansi_safe.sh"      || FAILS=$((FAILS+1))

extract_block "$assert_page" "${WORK}/assert_quick.sh"  1 "deliberate fail"          && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_quick.sh"  && run_block "assert.md" "quick start"          "${WORK}/assert_quick.sh"   || FAILS=$((FAILS+1))
extract_block "$assert_page" "${WORK}/assert_real.sh"  14 "myapp CLI"                && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_real.sh"   && run_block "assert.md" "real-script example"  "${WORK}/assert_real.sh"    || FAILS=$((FAILS+1))
extract_block "$assert_page" "${WORK}/assert_ci.sh"    15 "ci_tests.sh"              && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_ci.sh"     && run_block "assert.md" "strict CI mode"       "${WORK}/assert_ci.sh"      || FAILS=$((FAILS+1))

echo
if [[ "${FAILS}" -eq 0 ]]; then
  printf 'ALL EXAMPLES EXECUTED SUCCESSFULLY\n'
  exit 0
fi
printf '%d EXAMPLES FAILED\n' "${FAILS}"
exit 1
