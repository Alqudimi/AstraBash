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
lines = open(page, encoding='utf-8').read().split('\n')

# Fence counting is LINE-BASED (root fix, 2.3.22): a fence only opens or
# closes a code block when the ``` appears at the start of a line (up to
# three leading spaces, per CommonMark). The old approach split the raw
# text on '```' anywhere — a FENCE RENDERED INSIDE A BLOCKQUOTE
# ("> ```bash") shifted the parity of the whole page and silently
# misaligned every block index (observed live when a quoted snippet was
# added to ansi.md). Blockquote lines are prose renderings: skipped
# entirely, so they can never touch the block list.
codes = []
in_code = False
collect = False
cur = []
for line in lines:
    stripped = line.lstrip(' ')
    if stripped.startswith('>'):
        continue
    if not in_code and stripped.startswith('```'):
        in_code = True
        collect = (stripped[3:].strip() == 'bash')
        cur = []
    elif in_code and stripped.startswith('```'):
        in_code = False
        if collect:
            codes.append('\n'.join(cur))
        collect = False
    elif in_code and collect:
        cur.append(line)

if idx >= len(codes):
    sys.exit(f"EXTRACT-ERROR: block {idx} requested, page has {len(codes)} bash blocks")
body = codes[idx]
if sig not in body:
    sys.exit(f"EXTRACT-ERROR: block {idx} of {page} lacks signature [{sig}] — page layout changed?")
open(out, 'w', encoding='utf-8').write(body)
print(f"extracted block {idx} of {page} ({len(body.splitlines())} lines)")
PY
}

# Self-test the extractor against a synthetic page whose FIRST fence is
# rendered inside a blockquote — the exact shape that used to shift parity.
extractor_selftest() {
  local probe="${WORK}/probe_quote_fence.md"
  {
    printf '# probe\n\n'
    printf '> Example (rendered prose — must be ignored):\n'
    printf '> ```bash\n'
    printf '> echo this-is-a-quote\n'
    printf '> ```\n\n'
    printf 'Real block:\n\n'
    printf '```bash\n'
    printf 'echo signature-marker-one\n'
    printf '```\n'
  } >"${probe}"
  if extract_block "${probe}" "${WORK}/probe_out.sh" 0 "signature-marker-one" >/dev/null 2>&1 \
    && grep -q 'signature-marker-one' "${WORK}/probe_out.sh" \
    && ! grep -q 'this-is-a-quote' "${WORK}/probe_out.sh"; then
    printf 'EXTRACTOR-SELFTEST-OK  (blockquote fence ignored, indices stable)\n'
  else
    printf 'EXTRACTOR-SELFTEST-FAIL: blockquote fence shifted block indices\n'
    FAILS=$((FAILS+1))
  fi
}
extractor_selftest

ansi_page="${AB_ROOT_DIR}/docs/api/modules/ansi.md"
assert_page="${AB_ROOT_DIR}/docs/api/modules/assert.md"

# Block indices confirmed by counting bash fences on each page.
extract_block "$ansi_page"   "${WORK}/ansi_quick.sh"    1 "ab::ansi::cursor_save"     && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_quick.sh"     && run_block "ansi.md"   "quick start"          "${WORK}/ansi_quick.sh"     || FAILS=$((FAILS+1))
extract_block "$ansi_page"   "${WORK}/ansi_prog.sh"    16 "[[ -t 1 ]]"               && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_prog.sh"     && run_block "ansi.md"   "animated progress"    "${WORK}/ansi_prog.sh"      || FAILS=$((FAILS+1))
extract_block "$ansi_page"   "${WORK}/ansi_safe.sh"    17 "report ok"                && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/ansi_safe.sh"     && run_block "ansi.md"   "safe color"           "${WORK}/ansi_safe.sh"      || FAILS=$((FAILS+1))

extract_block "$assert_page" "${WORK}/assert_quick.sh"  1 "deliberate fail"          && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_quick.sh"  && run_block "assert.md" "quick start"          "${WORK}/assert_quick.sh"   || FAILS=$((FAILS+1))
extract_block "$assert_page" "${WORK}/assert_real.sh"  14 "myapp CLI"                && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_real.sh"   && run_block "assert.md" "real-script example"  "${WORK}/assert_real.sh"    || FAILS=$((FAILS+1))
extract_block "$assert_page" "${WORK}/assert_ci.sh"    15 "ci_tests.sh"              && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/assert_ci.sh"     && run_block "assert.md" "strict CI mode"       "${WORK}/assert_ci.sh"      || FAILS=$((FAILS+1))

bench_page="${AB_ROOT_DIR}/docs/api/modules/bench.md"
cli_page="${AB_ROOT_DIR}/docs/api/modules/cli.md"

extract_block "$bench_page"  "${WORK}/bench_quick.sh"   1 "old-impl"                 && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/bench_quick.sh"    && run_block "bench.md"  "quick start"          "${WORK}/bench_quick.sh"    || FAILS=$((FAILS+1))
extract_block "$bench_page"  "${WORK}/bench_gate.sh"   10 "bench_gate.sh"            && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/bench_gate.sh"     && run_block "bench.md"  "regression gate"      "${WORK}/bench_gate.sh"     || FAILS=$((FAILS+1))
extract_block "$bench_page"  "${WORK}/bench_cmp.sh"    11 "count_case"               && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/bench_cmp.sh"      && run_block "bench.md"  "compare two impls"    "${WORK}/bench_cmp.sh"      || FAILS=$((FAILS+1))

extract_block "$cli_page"    "${WORK}/cli_quick.sh"     1 "Greets people"            && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/cli_quick.sh"      && run_block "cli.md"    "quick start"          "${WORK}/cli_quick.sh"      || FAILS=$((FAILS+1))
extract_block "$cli_page"    "${WORK}/cli_deploy.sh"   11 "deploy.sh"                && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/cli_deploy.sh"     && run_block "cli.md"    "multi-command tool"   "${WORK}/cli_deploy.sh"     || FAILS=$((FAILS+1))
extract_block "$cli_page"    "${WORK}/cli_test.sh"     12 "test_deploy_cli.sh"       && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/cli_test.sh"       && run_block "cli.md"    "CLI contract test"    "${WORK}/cli_test.sh"       || FAILS=$((FAILS+1))

crypto_page="${AB_ROOT_DIR}/docs/api/modules/crypto.md"
clip_page="${AB_ROOT_DIR}/docs/api/modules/clipboard.md"

# Full-script examples from the 2026-12-18 crypto/clipboard rebuild.
extract_block "$crypto_page" "${WORK}/crypto_integrity.sh" 30 "integrity"            && sed -i "s#source astrabash.sh#source ${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/crypto_integrity.sh" && run_block "crypto.md"  "file integrity monitor" "${WORK}/crypto_integrity.sh" || FAILS=$((FAILS+1))
extract_block "$crypto_page" "${WORK}/crypto_signed.sh"    31 "signature block OK"   && run_block "crypto.md"  "signed request (offline sanity)" "${WORK}/crypto_signed.sh" || FAILS=$((FAILS+1))
extract_block "$crypto_page" "${WORK}/crypto_secret.sh"    32 "round-trip OK"        && sed -i "s#source astrabash.sh#source ${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/crypto_secret.sh"    && run_block "crypto.md"  "encrypted secret at rest" "${WORK}/crypto_secret.sh" || FAILS=$((FAILS+1))
extract_block "$clip_page"   "${WORK}/clip_fallback.sh"    11 "Clipboard round-trip" && sed -i "s#source astrabash.sh#source ${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/clip_fallback.sh"    && run_block "clipboard.md" "copy with fallback path" "${WORK}/clip_fallback.sh"  || FAILS=$((FAILS+1))

color_page="${AB_ROOT_DIR}/docs/api/modules/color.md"

# Full-script examples from the 2026-12-19 color rebuild (block indices
# counted on the rebuilt page; the degraded-path output is deterministic
# on a pipe, which is exactly what CI executes).
extract_block "$color_page" "${WORK}/color_quick.sh"     1 "ab::color::paint"     && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/color_quick.sh"     && run_block "color.md"  "quick start"          "${WORK}/color_quick.sh"     || FAILS=$((FAILS+1))
extract_block "$color_page" "${WORK}/color_dash.sh"     10 "ab::color::theme_get" && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/color_dash.sh"     && run_block "color.md"  "status dashboard"     "${WORK}/color_dash.sh"      || FAILS=$((FAILS+1))
extract_block "$color_page" "${WORK}/color_banner.sh"   11 "ab::color::gradient"  && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/color_banner.sh"   && run_block "color.md"  "truecolor banner"     "${WORK}/color_banner.sh"    || FAILS=$((FAILS+1))

config_page="${AB_ROOT_DIR}/docs/api/modules/config.md"

# Full-script example from the 2026-12-20 config rebuild (block index
# counted on the rebuilt page; the script is self-contained and offline —
# it creates its own fixtures in a mktemp dir).
extract_block "$config_page" "${WORK}/config_bootstrap.sh" 21 "File layer" && sed -i "s#/path/to/astrabash.sh#${AB_ROOT_DIR}/astrabash.sh#" "${WORK}/config_bootstrap.sh" && run_block "config.md"  "layered bootstrap"   "${WORK}/config_bootstrap.sh" || FAILS=$((FAILS+1))

echo
if [[ "${FAILS}" -eq 0 ]]; then
  printf 'ALL EXAMPLES EXECUTED SUCCESSFULLY\n'
  exit 0
fi
printf '%d EXAMPLES FAILED\n' "${FAILS}"
exit 1
