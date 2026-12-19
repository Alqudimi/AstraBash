#!/usr/bin/env bash
# =============================================================================
# AstraBash — tests/modules/test_archive.sh
# =============================================================================
set -euo pipefail
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import archive

_t_pass=0
_t_fail=0
_t_ok() {
  _t_pass=$((_t_pass + 1))
  printf "  ✔ %s\n" "$*"
}
_t_fail() {
  _t_fail=$((_t_fail + 1))
  printf "  ✖ %s\n" "$*"
}
_t_rc() { # $1 = expected rc, $2.. = command; the label is the full command line
  local want="$1" got=0
  shift
  "$@" >/dev/null 2>&1 || got=$?
  if [[ "${got}" == "${want}" ]]; then
    _t_ok "${*} (rc=${got})"
  else
    _t_fail "${1}: expected rc=${want} got=${got}"
  fi
}
_t_eq() { if [[ "${1}" == "${2}" ]]; then _t_ok "${3:-eq}"; else _t_fail "${3:-eq}: expected='${2}' got='${1}'"; fi; }
_t_true() {
  local d got=0
  d="$("$@" 2>&1)" || got=$?
  if [[ ${got} -eq 0 ]]; then _t_ok "$1"; else _t_fail "$1 (got: ${d})"; fi
}
_t_contains() { if [[ "${1}" == *"${2}"* ]]; then _t_ok "${3:-contains}"; else _t_fail "${3:-contains}: '${2}' not in '${1}'"; fi; }
_t_section() { printf "\n── %s ──\n" "$*"; }

# ────────────────────────────────────────────────────────────────────────────
# Fixtures: a small "site" directory plus one loose file
# ────────────────────────────────────────────────────────────────────────────
_A_TMP="$(mktemp -d)"
trap 'rm -rf "${_A_TMP}"' EXIT
mkdir -p "${_A_TMP}/work/site/assets" "${_A_TMP}/work/out"
echo "hello astra" >"${_A_TMP}/work/site/index.html"
echo "body{}" >"${_A_TMP}/work/site/assets/app.css"
echo "config" >"${_A_TMP}/work/ab.toml"

# Every pack/unpack runs from ${_A_TMP}/work so members stay relative —
# absolute sources would embed the mktemp path (tar strips the leading /,
# documented contract) and the expected member names would churn per run.
cd "${_A_TMP}/work"

# ────────────────────────────────────────────────────────────────────────────
_t_section "pack — tgz + sha256 sidecar"
_t_rc 0 ab::archive::pack "out/site.tgz" site ab.toml
[[ -f "out/site.tgz" ]] && _t_ok "archive file exists" || _t_fail "archive file exists" "missing" "out/site.tgz"
[[ -f "out/site.tgz.sha256" ]] && _t_ok "sha256 sidecar exists" || _t_fail "sha256 sidecar exists" "missing" "out/site.tgz.sha256"
_sidecar="$(cat "out/site.tgz.sha256")"
_t_eq "$(printf '%s' "${_sidecar}" | awk '{print $2}')" "site.tgz" "sidecar references archive basename"
_hash="$(_ab_archive_sha256 "out/site.tgz")"
_t_eq "${_sidecar%%[[:space:]]*}" "${_hash}" "sidecar hash matches archive bytes"

_t_section "pack — validations"
_t_rc 1 ab::archive::pack "" site
_t_rc 1 ab::archive::pack "out/only-archive.tgz"
_t_rc 1 ab::archive::pack "out/missing.tgz" does-not-exist
[[ ! -e "out/missing.tgz" ]] && _t_ok "failed pack leaves no archive" || _t_fail "failed pack leaves no archive" "found" "out/missing.tgz"
_t_rc 1 ab::archive::pack "out/site.rar" site
_t_rc 1 ab::archive::pack "out/site.tgz" site # target already exists
_t_rc 1 ab::archive::pack "out/deep/new.tgz" does-not-exist

# ────────────────────────────────────────────────────────────────────────────
_t_section "list"
_t_rc 0 ab::archive::list "out/site.tgz"
_members="$(ab::archive::list "out/site.tgz")"
_t_contains "${_members}" "site/index.html" "list has site/index.html"
_t_contains "${_members}" "site/assets/app.css" "list has site/assets/app.css"
_t_contains "${_members}" "ab.toml" "list has ab.toml"
_t_rc 1 ab::archive::list ""
_t_rc 1 ab::archive::list "out/no-such.tgz"
_t_rc 1 ab::archive::list "out/site.rar"

# ────────────────────────────────────────────────────────────────────────────
_t_section "verify"
_t_rc 0 ab::archive::verify "out/site.tgz"
printf 'corrupted' >"out/bare.tgz"
_t_rc 1 ab::archive::verify "out/bare.tgz" # no sidecar
_t_rc 1 ab::archive::verify ""
_t_rc 1 ab::archive::verify "out/no-such.tgz"

# ────────────────────────────────────────────────────────────────────────────
_t_section "unpack — tgz round trip"
_t_rc 0 ab::archive::unpack "out/site.tgz" "out/restored"
diff -r "${_A_TMP}/work/site" "out/restored/site" >/dev/null &&
  _t_ok "directory contents identical" ||
  _t_fail "directory contents identical" "differs" "site/"
_t_eq "$(cat "out/restored/ab.toml")" "config" "loose file restored"

_t_section "unpack — guards"
printf 'tampered' >"out/bad.bin"
cp "out/site.tgz" "out/bad.tgz"
cp "out/site.tgz.sha256" "out/bad.tgz.sha256"
printf 'X' >>"out/bad.tgz" # same sidecar, changed bytes
_t_rc 1 ab::archive::unpack "out/bad.tgz" "out/baddest"
[[ ! -d "out/baddest" ]] && _t_ok "refused unpack creates no destination" || _t_fail "refused unpack creates no destination" "created" "out/baddest"
_t_rc 1 ab::archive::unpack ""
_t_rc 1 ab::archive::unpack "out/no-such.tgz" "out/anywhere"

# ────────────────────────────────────────────────────────────────────────────
_t_section "plain .tar format"
_t_rc 0 ab::archive::pack "out/plain.tar" site
_t_rc 0 ab::archive::verify "out/plain.tar"
_t_rc 0 ab::archive::unpack "out/plain.tar" "out/restored2"
diff -r "${_A_TMP}/work/site" "out/restored2/site" >/dev/null &&
  _t_ok "tar round trip identical" ||
  _t_fail "tar round trip identical" "differs" "site/"

# ────────────────────────────────────────────────────────────────────────────
_t_section "zip format"
if command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
  _t_rc 0 ab::archive::pack "out/site.zip" site
  _t_rc 0 ab::archive::verify "out/site.zip"
  _zipmembers="$(ab::archive::list "out/site.zip")"
  _t_contains "${_zipmembers}" "site/index.html" "zip list has index.html"
  _t_rc 0 ab::archive::unpack "out/site.zip" "out/restored3"
  diff -r "${_A_TMP}/work/site" "out/restored3/site" >/dev/null &&
    _t_ok "zip round trip identical" ||
    _t_fail "zip round trip identical" "differs" "site/"
else
  _t_ok "zip/unzip not installed — zip section skipped"
fi

# ────────────────────────────────────────────────────────────────────────────
_t_section "unpack default destination is the current directory"
mkdir -p "out/defaultdest" && cd "out/defaultdest"
_t_rc 0 ab::archive::unpack "../site.tgz"
diff -r "${_A_TMP}/work/site" "site" >/dev/null &&
  _t_ok "default dest contents identical" ||
  _t_fail "default dest contents identical" "differs" "./site/"
cd "${_A_TMP}/work"

# ────────────────────────────────────────────────────────────────────────────
# Malicious archives are crafted with python3's tarfile (GNU tar refuses to
# CREATE traversal members, so an attacker-grade fixture needs a real tar
# writer). Without python3 the sections skip honestly.
# ────────────────────────────────────────────────────────────────────────────
_t_section "security guards — crafted archives"
if command -v python3 >/dev/null 2>&1; then
  python3 - "${_A_TMP}/work/out" <<'PYEOF'
import tarfile, io, sys
out = sys.argv[1]
with tarfile.open(out + "/evil-traversal.tgz", "w:gz") as t:
    for name in ("ok.txt", "../../pwned.txt"):
        data = b"EVIL"
        ti = tarfile.TarInfo(name)
        ti.size = len(data)
        t.addfile(ti, io.BytesIO(data))
with tarfile.open(out + "/evil-symlink.tgz", "w:gz") as t:
    ti = tarfile.TarInfo("link")
    ti.type = tarfile.SYMTYPE
    ti.linkname = ".."
    t.addfile(ti)
    d = b"P"
    ti2 = tarfile.TarInfo("link/pwned.txt")
    ti2.size = len(d)
    t.addfile(ti2, io.BytesIO(d))
PYEOF
  _t_rc 1 ab::archive::unpack "out/evil-traversal.tgz" "out/traversaldest"
  [[ ! -d "out/traversaldest" ]] &&
    _t_ok "traversal refusal touches nothing" ||
    _t_fail "traversal refusal touches nothing" "created" "out/traversaldest"
  _t_rc 1 ab::archive::unpack "out/evil-symlink.tgz" "out/slipdest"
  _t_rc 1 ab::archive::verify "out/evil-traversal.tgz" # never had a sidecar
  # benign relative symlink passes both guards
  mkdir -p "${_A_TMP}/benign/real"
  echo data >"${_A_TMP}/benign/real/file.txt"
  ln -s real "${_A_TMP}/benign/alias"
  _t_rc 0 ab::archive::pack "out/benign.tgz" "${_A_TMP}/benign"
  _t_rc 0 ab::archive::unpack "out/benign.tgz" "out/benigndest"
else
  _t_ok "python3 not installed — crafted-archive sections skipped"
fi

# ────────────────────────────────────────────────────────────────────────────
_t_section "Module Registration"
_t_true ab::registry::is_loaded "archive"
for fn in pack unpack list verify; do
  ab::compat::function_exists "ab::archive::${fn}" &&
    _t_ok "ab::archive::${fn} registered" ||
    _t_fail "ab::archive::${fn} NOT registered"
done

printf "\n── Results ──\n"
printf "  Passed:  %d\n" "${_t_pass}"
printf "  Failed:  %d\n" "${_t_fail}"
[[ "${_t_fail}" -eq 0 ]]
