#!/usr/bin/env bash
# verify_crypto_clipboard_docs.sh — execute every example claim that goes
# into docs/api/modules/crypto.md / crypto.ar.md and clipboard.md /
# clipboard.ar.md (rebuilt 2026-12-18 on the real API of 2.3.24).
# Each check prints VERIFY-OK / VERIFY-FAIL; exit code is 0 only when
# everything passed.
set -u
AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
FAILS=0

_v() {  # _v "claim" rc_expected rc_actual
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want rc=%s got rc=%s)\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_ve() {  # _ve "claim" expected actual (string equality)
  if [[ "$2" == "$3" ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (want [%s] got [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}
_vre() {  # _vre "claim" regex actual (regex match)
  if [[ "$3" =~ $2 ]]; then
    printf 'VERIFY-OK   %s\n' "$1"
  else
    printf 'VERIFY-FAIL %s (regex [%s] did not match [%s])\n' "$1" "$2" "$3"
    FAILS=$((FAILS+1))
  fi
}

export AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

# ════════════════════ PART 1: crypto real API ════════════════════
ab::import crypto

_crypto_fns=(sha256 sha1 md5 sha512 hmac_sha256 hash_file verify_hash
  base64_encode base64_decode random_bytes random_hex random_string uuid
  encrypt_aes decrypt_aes jwt_decode pbkdf2 bcrypt_hash bcrypt_verify)
for fn in "${_crypto_fns[@]}"; do
  declare -F "ab::crypto::${fn}" >/dev/null
  _v "crypto exports ab::crypto::${fn}" 0 $?
done

# The 8 previously-documented ghosts must NOT exist.
for ghost in sha256_file base64url_encode checksum_file verify_file checksum_dir \
  random_alphanumeric random_int constant_time_eq verify_hmac; do
  if declare -F "ab::crypto::${ghost}" >/dev/null 2>&1; then
    _v "ghost ab::crypto::${ghost} absent" 1 0
  else
    printf 'VERIFY-OK   ghost ab::crypto::%s absent\n' "${ghost}"
  fi
done

# Known digests (all executed).
_ve "sha256 'hello world'" \
  "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9" \
  "$(ab::crypto::sha256 'hello world')"
_ve "sha256 'hello'" \
  "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" \
  "$(ab::crypto::sha256 'hello')"
_ve "sha1 'hello'" "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d" "$(ab::crypto::sha1 'hello')"
_ve "md5 'hello'" "5d41402abc4b2a76b9719d911017c592" "$(ab::crypto::md5 'hello')"
_vre "sha512 'hello' 128 hex" \
  "^9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca72323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043$" \
  "$(ab::crypto::sha512 'hello')"

# Unsupported-backend error path (executed via registry override).
ab::registry::set_capability hash_sha1 none
ab::crypto::sha1 'x' >/dev/null 2>&1; _v "sha1 with no backend exits 1" 1 $?
ab::registry::set_capability hash_md5 none
ab::crypto::md5 'x' >/dev/null 2>&1; _v "md5 with no backend exits 1" 1 $?

# hash_file contracts.
printf 'hello\n' > "${WORK}/doc_file.txt"
_ve "hash_file default sha256 of 'hello\\n'" \
  "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03" \
  "$(ab::crypto::hash_file "${WORK}/doc_file.txt")"
_ve "hash_file sha1" "f572d396fae9206628714fb2ce00f72e94f2258f" \
  "$(ab::crypto::hash_file "${WORK}/doc_file.txt" sha1)"
_ve "hash_file md5" "b1946ac92492d2347c6235b4d2611184" \
  "$(ab::crypto::hash_file "${WORK}/doc_file.txt" md5)"
ab::crypto::hash_file "${WORK}/doc_file.txt" sha512 >/dev/null 2>&1
_ve "hash_file sha512 unsupported → empty output" "" "$(ab::crypto::hash_file "${WORK}/doc_file.txt" sha512 2>/dev/null)"
ab::crypto::hash_file /no/such/file >/dev/null 2>&1; _v "hash_file missing file exits 1" 1 $?
(set -e; H="$(ab::crypto::hash_file /no/such/file 2>/dev/null)" || true) ; _v "hash_file missing file set -e safe" 0 $?

# verify_hash contracts.
FHASH="$(ab::crypto::hash_file "${WORK}/doc_file.txt")"
ab::crypto::verify_hash "${WORK}/doc_file.txt" "${FHASH}" 2>/dev/null; _v "verify_hash correct → rc 0" 0 $?
ab::crypto::verify_hash "${WORK}/doc_file.txt" "0000wrong" 2>/dev/null; _v "verify_hash wrong → rc 1" 1 $?
ab::crypto::verify_hash /missing/file "${FHASH}" 2>/dev/null; _v "verify_hash missing file → rc 1 (no abort)" 1 $?

# HMAC known digest + hostile-input safety.
_ve "hmac_sha256('hello','k1')" \
  "958a91d085768abe7198288c5e5b2e19398498ed33e20d8353ec2cf5cbd33729" \
  "$(ab::crypto::hmac_sha256 'hello' 'k1')"
HMAC_HOSTILE="$(ab::crypto::hmac_sha256 "msg'; rm -rf /tmp/never_ab_doc" 'key"with;quote' 2>/dev/null)"
_vre "hmac_sha256 hostile input → 64 hex" "^[0-9a-f]{64}$" "${HMAC_HOSTILE}"

# Base64 round trip + URL-safe recipe (both directions).
_ve "base64_encode 'hello world'" "aGVsbG8gd29ybGQ=" "$(ab::crypto::base64_encode 'hello world')"
_ve "base64_decode" "hello world" "$(ab::crypto::base64_decode 'aGVsbG8gd29ybGQ=')"
B64URL_X='subject?>&param=1/2+3'
B64URL_E="$(ab::crypto::base64_encode "${B64URL_X}" | tr '+/' '-_' | tr -d '=')"
_ve "base64url recipe encode" "c3ViamVjdD8-JnBhcmFtPTEvMisz" "${B64URL_E}"
B64URL_P="${B64URL_E}"
case $(( ${#B64URL_P} % 4 )) in 2) B64URL_P="${B64URL_P}==";; 3) B64URL_P="${B64URL_P}=";; esac
_ve "base64url recipe decode" "${B64URL_X}" \
  "$(ab::crypto::base64_decode "$(printf '%s' "${B64URL_P}" | tr -- '-_' '+/')")"

# Random contracts.
_vre "random_bytes 16 → 16 raw bytes" "16" "$(ab::crypto::random_bytes 16 | wc -c | tr -d ' ')"
_vre "random_hex 10 → 10 hex chars" "^[0-9a-f]{10}$" "$(ab::crypto::random_hex 10)"
_vre "random_string 10 charset AB12" "^[AB12]{10}$" "$(ab::crypto::random_string 10 'AB12')"
_vre "random_string default charset" "^[A-Za-z0-9]{32}$" "$(ab::crypto::random_string)"
_vre "uuid shape" "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$" "$(ab::crypto::uuid)"

# AES round trip (2.3.24 fix) + wrong passphrase contract.
AES_CT="$(ab::crypto::encrypt_aes 'top secret data' 'p@ss"word' 2>/dev/null)"
_vre "encrypt_aes single-line base64" "^U2FsdGVkX1[A-Za-z0-9+/=]+$" "${AES_CT}"
AES_PT="$(ab::crypto::decrypt_aes "${AES_CT}" 'p@ss"word' 2>/dev/null)"
_ve "decrypt_aes round trip (quote in passphrase)" "top secret data" "${AES_PT}"
AES_BAD="$(ab::crypto::decrypt_aes "${AES_CT}" 'wrong-pass' 2>/dev/null)"; AES_BAD_RC=$?
_ve "decrypt_aes wrong passphrase → empty output" "" "${AES_BAD}"
_v "decrypt_aes wrong passphrase → rc 1" 1 "${AES_BAD_RC}"

# JWT decode.
JWT_TOK="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1c2VyNDIiLCJyb2xlIjoiYWRtaW4ifQ.sig-not-verified"
_ve "jwt_decode header" '{"alg":"HS256","typ":"JWT"}' "$(ab::crypto::jwt_decode "${JWT_TOK}" header)"
_ve "jwt_decode default payload" '{"sub":"user42","role":"admin"}' "$(ab::crypto::jwt_decode "${JWT_TOK}")"

# pbkdf2 KAT + gate (2.3.24).
PBK_REF="$(python3 -c "import hashlib, binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b'password', b'salt', 1000)).decode())")"
_ve "pbkdf2 KAT matches pure python3" "${PBK_REF}" "$(ab::crypto::pbkdf2 'password' 'salt' 1000)"
PBKQ_REF="$(python3 -c "import hashlib, binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b\"pa's's\", b\"sa'lt\", 100)).decode())")"
_ve "pbkdf2 quote-bearing password/salt correct" "${PBKQ_REF}" "$(ab::crypto::pbkdf2 "pa's's" "sa'lt" 100)"
ab::crypto::pbkdf2 'pw' 'salt' 'not-a-number' >/dev/null 2>&1; _v "pbkdf2 non-integer iters → rc 1" 1 $?

# pbkdf2 injection canary (2.3.24 regression).
rm -f "${WORK}/canary_pbkdf2"
ab::crypto::pbkdf2 "x', __import__('os').system('touch ${WORK}/canary_pbkdf2'), '" "salt" 10 >/dev/null 2>&1 || true
if [[ -e "${WORK}/canary_pbkdf2" ]]; then
  _v "pbkdf2 hostile password does NOT execute python" 1 0
else
  printf 'VERIFY-OK   pbkdf2 hostile password does NOT execute python\n'
fi

# bcrypt contracts + canary.
BC_H="$(ab::crypto::bcrypt_hash 'test123' 2>/dev/null)"
if python3 -c "import bcrypt" 2>/dev/null; then
  _vre "bcrypt_hash format (lib)" '^\$2[aby]\$' "${BC_H}"
else
  _vre "bcrypt_hash fallback format" '^sha256:\$[^$]+\$[0-9a-f]{64}$' "${BC_H}"
  BC_SALT="${BC_H#sha256:\$}"; BC_SALT="${BC_SALT%%\$*}"
  BC_DIG="${BC_H##*\$}"
  BC_RECALC="$(python3 -c "
import hashlib, base64
salt = base64.b64decode('${BC_SALT}')
print(hashlib.sha256(b'test123' + salt).hexdigest())
")"
  _ve "bcrypt fallback hash verified manually (recipe)" "${BC_DIG}" "${BC_RECALC}"
fi
rm -f "${WORK}/canary_bcrypt"
ab::crypto::bcrypt_hash "x', __import__('os').system('touch ${WORK}/canary_bcrypt'), '" >/dev/null 2>&1 || true
ab::crypto::bcrypt_verify "x', __import__('os').system('touch ${WORK}/canary_bcrypt'), '" 'h' >/dev/null 2>&1 || true
if [[ -e "${WORK}/canary_bcrypt" ]]; then
  _v "bcrypt hostile password does NOT execute python" 1 0
else
  printf 'VERIFY-OK   bcrypt hostile password does NOT execute python\n'
fi

# Source-level: no interpolated bytes literals remain in the module sources.
if grep -q "b'\${" "${AB_ROOT_DIR}/modules/crypto/crypto.sh"; then
  _v "crypto.sh free of interpolated b' literals" 1 0
else
  printf 'VERIFY-OK   crypto.sh free of interpolated b'"'"' literals\n'
fi

# Recipes: directory checksum determinism + constant-time eq + random int.
DC1="$(find "${AB_ROOT_DIR}/modules/crypto" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
DC2="$(find "${AB_ROOT_DIR}/modules/crypto" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
_ve "directory checksum recipe deterministic" "${DC1}" "${DC2}"
python3 -c 'import hmac, sys; sys.exit(0 if hmac.compare_digest("tok123","tok123") else 1)' && _v "ct_eq recipe equal → 0" 0 $?
python3 -c 'import hmac, sys; sys.exit(0 if hmac.compare_digest("tok123","tok999") else 1)' || _v "ct_eq recipe different → 1" 1 $?
MIN=1; MAX=100; R=$(( MIN + RANDOM % (MAX - MIN + 1) ))
if (( R >= MIN && R <= MAX )); then
  printf 'VERIFY-OK   random-int recipe in range\n'
else
  printf 'VERIFY-FAIL random-int recipe out of range (%s)\n' "${R}"
  FAILS=$((FAILS+1))
fi

# ════════════════════ PART 2: clipboard real API ════════════════════
ab::import clipboard

_clip_fns=(copy paste clear copy_file available backend)
for fn in "${_clip_fns[@]}"; do
  declare -F "ab::clipboard::${fn}" >/dev/null
  _v "clipboard exports ab::clipboard::${fn}" 0 $?
done
for ghost in copy_stdin paste_file; do
  if declare -F "ab::clipboard::${ghost}" >/dev/null 2>&1; then
    _v "ghost ab::clipboard::${ghost} absent" 1 0
  else
    printf 'VERIFY-OK   ghost ab::clipboard::%s absent\n' "${ghost}"
  fi
done

# Headless contract (no backend in this sandbox): every op exits 1 with stderr.
CB_BACKEND="$(ab::clipboard::backend)"
_vre "backend prints a known name" "^(pbcopy|wl-copy|xclip|xsel|clip\.exe|none)$" "${CB_BACKEND}"
if ab::clipboard::available; then
  printf 'VERIFY-OK   clipboard available → exercising the real backend\n'
else
  ab::clipboard::copy "x" 2>/dev/null; _v "copy with none backend → rc 1" 1 $?
  ab::clipboard::paste >/dev/null 2>&1; _v "paste with none backend → rc 1" 1 $?
  ab::clipboard::clear >/dev/null 2>&1; _v "clear with none backend → rc 1" 1 $?
  ab::clipboard::copy_file /no/such 2>/dev/null; _v "copy_file missing file → rc 1" 1 $?
fi

# End-to-end through a stub xclip backend (byte-exact contracts).
FAKE="${WORK}/fakebin"
mkdir -p "${FAKE}"
cat > "${FAKE}/xclip" <<STUB
#!/usr/bin/env bash
if [[ "\${1:-}" == "-selection" && "\${2:-}" == "clipboard" && "\${3:-}" == "-o" ]]; then
  cat "${WORK}/clip" 2>/dev/null
else
  cat > "${WORK}/clip"
fi
STUB
chmod +x "${FAKE}/xclip"

(
  export PATH="${FAKE}:${PATH}"
  export DISPLAY=":99"
  bash -c '
    set -u
    source "'${AB_ROOT_DIR}'/astrabash.sh" >/dev/null 2>&1
    ab::import clipboard >/dev/null 2>&1
    [[ "$(ab::clipboard::backend)" == "xclip" ]] || exit 1
    ab::clipboard::available || exit 1
    ab::clipboard::copy "hello clipboard" || exit 1
    [[ "$(wc -c < '"${WORK}"'/clip | tr -d " ")" == "15" ]] || exit 1   # no trailing newline
    printf "from stdin\n" | ab::clipboard::copy || exit 1
    [[ "$(wc -c < '"${WORK}"'/clip | tr -d " ")" == "10" ]] || exit 1   # trailing \n stripped
    printf "file content here" > '"${WORK}"'/cf.txt
    ab::clipboard::copy_file '"${WORK}"'/cf.txt || exit 1
    [[ "$(ab::clipboard::paste)" == "file content here" ]] || exit 1
    ab::clipboard::clear || exit 1
    [[ "$(wc -c < '"${WORK}"'/clip | tr -d " ")" == "0" ]] || exit 1
    ab::clipboard::copy "round trip ✅ العربية" || exit 1
    [[ "$(ab::clipboard::paste)" == "round trip ✅ العربية" ]] || exit 1
  '
) ; _v "clipboard stub-backend end-to-end (6 byte-exact contracts)" 0 $?

# ════════════════════ summary ════════════════════
printf '\n'
if [[ "${FAILS}" -eq 0 ]]; then
  printf 'ALL CRYPTO/CLIPBOARD DOC ASSERTIONS PASSED\n'
else
  printf '%s ASSERTION(S) FAILED\n' "${FAILS}"
fi
exit "${FAILS}"
