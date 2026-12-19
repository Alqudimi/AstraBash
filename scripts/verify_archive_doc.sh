#!/usr/bin/env bash
# =============================================================================
# verify_archive_doc.sh — prove docs/api/modules/archive.md (and its Arabic
# twin) against the real module, 2026-12-20 (v2.3.29).
#
# Checks:
#   1. All 4 manifest-declared exports exist after lazy load.
#   2. Executed contracts: pack sidecar / list / verify / unpack round trip,
#      refusal paths (tamper, traversal member, symlink slip, overwrite).
#   3. Twin parity: every code fence in archive.ar.md is byte-identical to
#      archive.md.
#   4. Language toggles present on both pages.
# =============================================================================
set -uo pipefail
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAGE="${AB_ROOT_DIR}/docs/api/modules/archive.md"
PAGE_AR="${AB_ROOT_DIR}/docs/api/modules/archive.ar.md"

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf '  ✔ %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  ✖ %s\n' "$1"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }

WORK="$(mktemp -d /tmp/ab_verify_archive.XXXXXX)"
trap 'rm -rf "${WORK}"' EXIT

# ── sandbox ─────────────────────────────────────────────────────────────────
source "${AB_ROOT_DIR}/astrabash.sh" 2>/dev/null
ab::import archive 2>/dev/null

printf '\n── 1. Function existence (4 manifest exports) ──\n'
for fn in pack unpack list verify; do
  if type "ab::archive::${fn}" >/dev/null 2>&1; then
    ok "ab::archive::${fn} exists"
  else
    bad "ab::archive::${fn} MISSING from module"
  fi
done

printf '\n── 2. Executed contracts ──\n'
mkdir -p "${WORK}/site/assets"
echo "hello astra" >"${WORK}/site/index.html"
echo "body{}"        >"${WORK}/site/assets/app.css"
echo "title = demo"  >"${WORK}/ab.toml"
cd "${WORK}"

check "pack .tgz → rc=0"                       'ab::archive::pack "backups/site.tgz" site ab.toml'
check "sidecar written next to archive"        '[[ -f backups/site.tgz.sha256 ]]'
check "sidecar is sha256sum format (hash basename)" \
      '[[ "$(awk "{print \$2}" backups/site.tgz.sha256)" == "site.tgz" ]] && [[ -n "$(awk "{print \$1}" backups/site.tgz.sha256)" ]]'
check "sha256sum -c accepts the sidecar"       'cd backups && sha256sum -c site.tgz.sha256 >/dev/null && cd "${WORK}"'
check "verify quiet success rc=0"              'ab::archive::verify backups/site.tgz'
check "list includes nested member" \
      'ab::archive::list backups/site.tgz | grep -q "site/assets/app.css"'
check "list of loose file member"              'ab::archive::list backups/site.tgz | grep -qx "ab.toml"'
check "unpack round trip rc=0"                 'ab::archive::unpack backups/site.tgz restored'
check "restored tree byte-identical"           'diff -r site restored/site'
check "restored loose file identical"          '[[ "$(cat restored/ab.toml)" == "title = demo" ]]'

# tamper → verify and unpack both refuse
cp backups/site.tgz backups/corrupt.tgz
cp backups/site.tgz.sha256 backups/corrupt.tgz.sha256
printf 'X' >>backups/corrupt.tgz
ab::archive::verify backups/corrupt.tgz 2>/dev/null; RC=$?
check "tampered archive → verify rc=1"          '[[ "${RC:-9}" == "1" ]]'
ab::archive::unpack backups/corrupt.tgz restored2 2>/dev/null; RC=$?
check "tampered archive → unpack rc=1"          '[[ "${RC:-9}" == "1" ]]'
check "refused unpack creates no destination"   '[[ ! -d restored2 ]]'

# plain tar + zip formats
check "pack plain .tar → rc=0"                  'ab::archive::pack staging.tar site'
check "verify plain .tar rc=0"                  'ab::archive::verify staging.tar'
check "unpack plain .tar rc=0"                  'ab::archive::unpack staging.tar restored3'
check "plain tar round trip identical"          'diff -r site restored3/site'
if command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
  check "pack .zip → rc=0"                      'ab::archive::pack site.zip site'
  check "zip list has member"                   'ab::archive::list site.zip | grep -qx "site/index.html"'
  check "zip unpack round trip"                 'ab::archive::unpack site.zip restored4 && diff -r site restored4/site'
else
  ok "zip/unzip not installed — zip checks skipped"
fi

# refusal paths
ab::archive::pack site.rar site 2>/dev/null; RC=$?
check "unsupported extension rc=1"              '[[ "${RC:-9}" == "1" ]]'
ab::archive::pack backups/site.tgz site 2>/dev/null; RC=$?
check "overwrite refusal rc=1"                  '[[ "${RC:-9}" == "1" ]]'
ab::archive::pack missing.tgz does-not-exist 2>/dev/null; RC=$?
check "missing source rc=1 + no archive"        '[[ "${RC:-9}" == "1" ]] && [[ ! -e missing.tgz ]]'
ab::archive::verify staging.tar.no-side 2>/dev/null; RC=$?
check "verify missing archive rc=1"             '[[ "${RC:-9}" == "1" ]]'
printf 'junk' >bare.tgz
ab::archive::verify bare.tgz 2>/dev/null; RC=$?
check "verify without sidecar rc=1"             '[[ "${RC:-9}" == "1" ]]'

# crafted dangerous archives (python3 tarfile — GNU tar refuses to create
# traversal members itself); skip honestly without python3
if command -v python3 >/dev/null 2>&1; then
  python3 - "${WORK}" <<'PYEOF'
import tarfile, io, sys
work = sys.argv[1]
with tarfile.open(work + "/evil-traversal.tgz", "w:gz") as t:
    for name in ("ok.txt", "../../pwned.txt"):
        data = b"EVIL"
        ti = tarfile.TarInfo(name); ti.size = len(data)
        t.addfile(ti, io.BytesIO(data))
with tarfile.open(work + "/evil-symlink.tgz", "w:gz") as t:
    ti = tarfile.TarInfo("link"); ti.type = tarfile.SYMTYPE; ti.linkname = ".."
    t.addfile(ti)
    d = b"P"; ti2 = tarfile.TarInfo("link/pwned.txt"); ti2.size = len(d)
    t.addfile(ti2, io.BytesIO(d))
PYEOF
  ab::archive::unpack evil-traversal.tgz evildest 2>/dev/null; RC=$?
  check "traversal member → unpack rc=1"        '[[ "${RC:-9}" == "1" ]]'
  check "traversal refusal touches nothing"     '[[ ! -d evildest ]]'
  ab::archive::unpack evil-symlink.tgz slipdest 2>/dev/null; RC=$?
  check "escaping symlink → unpack rc=1"        '[[ "${RC:-9}" == "1" ]]'
  check "symlink refusal touches nothing"       '[[ ! -d slipdest ]]'
else
  ok "python3 not installed — crafted-archive checks skipped"
fi

printf '\n── 3. Twin parity: AR code fences == EN code fences ──\n'
dump_fences() { # file → all fenced blocks, in order, delimited
  awk '/^```/{inb=!inb; printf "---FENCE---\n"; next} inb{print}' "$1"
}
dump_fences "${PAGE}"   > "${WORK}/en.fences"
dump_fences "${PAGE_AR}" > "${WORK}/ar.fences"
if diff -u "${WORK}/en.fences" "${WORK}/ar.fences" > "${WORK}/parity.diff"; then
  ok "AR twin: all fenced code blocks byte-identical to EN ($(grep -c '^---FENCE---$' "${WORK}/en.fences") blocks)"
else
  bad "AR twin: code fence mismatch — see ${WORK}/parity.diff"
  head -20 "${WORK}/parity.diff"
fi
check "AR page: language toggle present" \
      'grep -q "\*\*\[English\](archive.md) | العربية\*\*" "${PAGE_AR}"'
check "EN page: Arabic twin link present" \
      'grep -q "(archive.ar.md)" "${PAGE}"'

printf '\n══ Results ══\n  Passed: %d\n  Failed: %d\n\n' "${PASS}" "${FAIL}"
[[ "${FAIL}" -eq 0 ]]
