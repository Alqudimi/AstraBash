#!/usr/bin/env bash
# =============================================================================
# Test Suite: crypto module
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  if "$@"; then _t_ok "${name}"; else _t_fail "${name}" "true" "false"; fi
}
_t_false() {
  local name="$1"
  shift
  if ! "$@"; then _t_ok "${name}"; else _t_fail "${name}" "false" "true"; fi
}
_t_skip() { printf '  \033[0;33m○ SKIP\033[0m  %s\n' "$1"; }
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_is_nonempty() { test -n "$1"; }
_len_eq() { test "${#1}" -eq "$2"; }
_is_hex() { [[ "$1" =~ ^[0-9a-f]+$ ]]; }
_int_eq() { test "${1}" -eq "${2}"; }
_has_dashes() {
  local n
  n="$(printf '%s' "$1" | tr -cd '-' | wc -c | tr -d ' ')"
  test "${n}" -eq "${2}"
}

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import crypto

# ---------------------------------------------------------------------------
_t_hdr "Hashing"

if command -v sha256sum &>/dev/null || command -v openssl &>/dev/null; then
  H256="$(ab::crypto::sha256 "hello" 2>/dev/null)"
  _t_eq "sha256: known hash of 'hello'" \
    "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" "${H256}"
  _t_true "sha256: length is 64 chars" _len_eq "${H256}" 64
else
  _t_skip "sha256: no backend available"
fi

if command -v sha1sum &>/dev/null || command -v openssl &>/dev/null; then
  H1="$(ab::crypto::sha1 "hello" 2>/dev/null)"
  _t_eq "sha1: known hash of 'hello'" \
    "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d" "${H1}"
else
  _t_skip "sha1: no backend available"
fi

if command -v md5sum &>/dev/null || command -v md5 &>/dev/null || command -v openssl &>/dev/null; then
  HMD5="$(ab::crypto::md5 "hello" 2>/dev/null)"
  _t_eq "md5: known hash of 'hello'" "5d41402abc4b2a76b9719d911017c592" "${HMD5}"
else
  _t_skip "md5: no backend available"
fi

# ---------------------------------------------------------------------------
_t_hdr "Base64"

ENC="$(ab::crypto::base64_encode "hello world" 2>/dev/null)"
_t_eq "base64_encode" "aGVsbG8gd29ybGQ=" "${ENC}"

DEC="$(ab::crypto::base64_decode "aGVsbG8gd29ybGQ=" 2>/dev/null)"
_t_eq "base64_decode" "hello world" "${DEC}"

ENC2="$(ab::crypto::base64_encode "AstraBash" 2>/dev/null)"
DEC2="$(ab::crypto::base64_decode "${ENC2}" 2>/dev/null)"
_t_eq "base64 roundtrip" "AstraBash" "${DEC2}"

# ---------------------------------------------------------------------------
_t_hdr "UUID"

UUID="$(ab::crypto::uuid 2>/dev/null)"
_t_true "uuid: non-empty" _is_nonempty "${UUID}"
_t_true "uuid: correct length (36)" _len_eq "${UUID}" 36
_t_true "uuid: has 4 dashes" _has_dashes "${UUID}" 4

UUID2="$(ab::crypto::uuid 2>/dev/null)"
_t_false "uuid: two calls differ" test "${UUID}" = "${UUID2}"

# ---------------------------------------------------------------------------
_t_hdr "Random"

# random_hex N produces N hex characters (N/2 bytes internally)
RH="$(ab::crypto::random_hex 16 2>/dev/null)"
_t_true "random_hex 16: non-empty" _is_nonempty "${RH}"
_t_true "random_hex 16: only hex chars" _is_hex "${RH}"
_t_true "random_hex 16: correct length" _len_eq "${RH}" 16

RH2="$(ab::crypto::random_hex 16 2>/dev/null)"
_t_false "random_hex: two calls differ" test "${RH}" = "${RH2}"

RS="$(ab::crypto::random_string 12 2>/dev/null)"
_t_true "random_string 12: non-empty" _is_nonempty "${RS}"
_t_true "random_string 12: correct length" _len_eq "${RS}" 12

RS2="$(ab::crypto::random_string 12 2>/dev/null)"
_t_false "random_string: two calls differ" test "${RS}" = "${RS2}"

# ---------------------------------------------------------------------------
_t_hdr "HMAC-SHA256"

if command -v openssl &>/dev/null; then
  # Function signature: ab::crypto::hmac_sha256 MSG KEY
  HMAC="$(ab::crypto::hmac_sha256 "message" "secret" 2>/dev/null)"
  _t_true "hmac_sha256: non-empty result" _is_nonempty "${HMAC}"
  _t_true "hmac_sha256: 64-char hex" _len_eq "${HMAC}" 64
  _t_true "hmac_sha256: is hex" _is_hex "${HMAC}"

  HMAC2="$(ab::crypto::hmac_sha256 "message" "secret" 2>/dev/null)"
  _t_eq "hmac_sha256: deterministic" "${HMAC}" "${HMAC2}"

  HMAC3="$(ab::crypto::hmac_sha256 "message" "other-key" 2>/dev/null)"
  _t_false "hmac_sha256: key changes result" test "${HMAC}" = "${HMAC3}"
else
  _t_skip "hmac_sha256: openssl not available"
fi

# ---------------------------------------------------------------------------
_t_hdr "hash_file / verify_hash"

if command -v sha256sum &>/dev/null || command -v openssl &>/dev/null; then
  _TMP_CS="$(mktemp /tmp/ab_crypto_test.XXXXXX)"
  printf 'test data' >"${_TMP_CS}"
  FHASH="$(ab::crypto::hash_file "${_TMP_CS}" 2>/dev/null)"
  _t_true "hash_file: returns hash" _is_nonempty "${FHASH}"
  _t_true "verify_hash: correct hash" ab::crypto::verify_hash "${_TMP_CS}" "${FHASH}"
  _t_false "verify_hash: wrong hash fails" ab::crypto::verify_hash "${_TMP_CS}" "000000wronghash"
  rm -f "${_TMP_CS}"
else
  _t_skip "hash_file / verify_hash: no backend"
fi

# ---------------------------------------------------------------------------
# Batch-6 hardening (2.3.23): designed error paths reachable under `set -e`,
# hmac_sha256 injection regression.
# ---------------------------------------------------------------------------
printf '\n\033[1;36m── hardening: set -e error paths / hmac injection ──\033[0m\n'

# Run CALL inside a bare `set -euo pipefail` child shell (fresh framework
# boot) and assert the DESIGNED error message is reachable. Before 2.3.23
# these calls died silently at a raw `x="$(failing)"` assignment.
_t_set_e_message() {
  local name="$1" want="$2" prelude="$3" call="$4"
  local childf out
  childf="$(mktemp /tmp/ab_sete_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf '%s\n' "${prelude}"
    printf '%s 2>&1 || true\n' "${call}"
    printf 'echo SETE-CHILD-DONE\n'
  } >"${childf}"
  out="$(bash "${childf}" 2>/dev/null || true)"
  rm -f "${childf}"
  if [[ "${out}" == *"${want}"* ]]; then
    _t_ok "${name}"
  else
    _t_fail "${name}" "${want}" "designed message missing (silent set -e abort?)"
  fi
}

_t_set_e_message "sha1: no-backend reaches designed error" \
  "No sha1 backend" \
  "ab::import crypto >/dev/null 2>&1; ab::registry::set_capability hash_sha1 none" \
  "ab::crypto::sha1 abc"
_t_set_e_message "md5: no-backend reaches designed error" \
  "No md5 backend" \
  "ab::import crypto >/dev/null 2>&1; ab::registry::set_capability hash_md5 none" \
  "ab::crypto::md5 abc"

_TVF_RC=0
ab::crypto::verify_hash sha256 /nonexistent/ab_test_file deadbeef || _TVF_RC=$?
_t_eq "verify_hash: missing file -> clean rc=1" "1" "${_TVF_RC}"

# hmac_sha256 MSG KEY — branch-independent known digest
# (HMAC-SHA256 with key="k1" over message "hello").
_HMAC_REF="958a91d085768abe7198288c5e5b2e19398498ed33e20d8353ec2cf5cbd33729"
_HMAC_GOT="$(ab::crypto::hmac_sha256 "hello" "k1")"
_t_eq "hmac_sha256: known digest preserved" "${_HMAC_REF}" "${_HMAC_GOT}"

_HQ="$(ab::crypto::hmac_sha256 "key'with;quote" 'msg; rm -rf /tmp/never_exists_abc; echo pwned' 2>/dev/null)"
_t_true "hmac_sha256: hostile key/msg still 64-hex" _is_hex "${_HQ}"
_t_true "hmac_sha256: hostile key/msg correct length" _len_eq "${_HQ}" 64

# Injection regression: a message crafted to break out of the (formerly
# embedded) python bytes literal must NOT execute attacker code.
_HCANARY_DIR="$(mktemp -d /tmp/ab_hmac_canary.XXXXXX)"
_HCHILD="$(mktemp /tmp/ab_hmac_child.XXXXXX)"
{
  printf '#!/usr/bin/env bash\n'
  printf 'set -euo pipefail\n'
  printf 'cd %q\n' "${AB_ROOT_DIR}"
  printf 'source ./astrabash.sh >/dev/null 2>&1\n'
  printf 'ab::import crypto >/dev/null 2>&1\n'
  printf 'MSG="x'"'"'; import os; os.system('"'"'touch %q'"'"'); a='"'"'"\n' "${_HCANARY_DIR}/canary"
  printf 'ab::crypto::hmac_sha256 "legitkey" "${MSG}" >/dev/null 2>&1 || true\n'
} >"${_HCHILD}"
bash "${_HCHILD}" >/dev/null 2>&1 || true
rm -f "${_HCHILD}"
if [[ -e "${_HCANARY_DIR}/canary" ]]; then
  _t_fail "hmac_sha256: injection regression" "no canary file" "python executed attacker code"
else
  _t_ok "hmac_sha256: injection regression (no code execution)"
fi
rm -rf "${_HCANARY_DIR}"

# Source-level regression: the vulnerable embedding is gone from the module.
_t_false "crypto.sh: no embedded python literals for key/msg" \
  grep -q "key = b'" "${AB_ROOT_DIR}/modules/crypto/crypto.sh"

# ---------------------------------------------------------------------------
_t_hdr "AES encrypt/decrypt (2.3.24: base64 -d -A restores OpenSSL 3.x round-trip)"

if command -v openssl &>/dev/null; then
  _AES_CT="$(ab::crypto::encrypt_aes "top secret data" 'p@ss"word' 2>/dev/null)"
  _t_true "encrypt_aes: non-empty ciphertext" _is_nonempty "${_AES_CT}"
  _AES_PT="$(ab::crypto::decrypt_aes "${_AES_CT}" 'p@ss"word' 2>/dev/null)"
  _t_eq "decrypt_aes: round-trip with quote in passphrase" "top secret data" "${_AES_PT}"
  _AES_PT2=""
  _AES_PT2="$(ab::crypto::decrypt_aes "${_AES_CT}" "wrong-pass" 2>/dev/null || true)"
  _t_false "decrypt_aes: wrong passphrase does not yield plaintext" \
    test "${_AES_PT2}" = "top secret data"
else
  _t_skip "encrypt_aes/decrypt_aes: no openssl"
fi

# ---------------------------------------------------------------------------
_t_hdr "pbkdf2 (2.3.24: env-passed args + iters gate)"

_starts_sha256fmt() { [[ "${1}" == "sha256:"* ]]; }
_starts_bcryptfmt() { [[ "${1}" == '$2'* ]]; }

if command -v python3 &>/dev/null; then
  _PBK="$(ab::crypto::pbkdf2 'password' 'salt' 1000 2>/dev/null)"
  _PBK_REF="$(python3 -c "import hashlib, binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b'password', b'salt', 1000)).decode())")"
  _t_eq "pbkdf2: known-answer matches pure python3 reference" "${_PBK_REF}" "${_PBK}"

  _PBKQ="$(ab::crypto::pbkdf2 "pa's's" "sa'lt" 100 2>/dev/null)"
  _PBKQ_REF="$(python3 -c "import hashlib, binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b\"pa's's\", b\"sa'lt\", 100)).decode())")"
  _t_eq "pbkdf2: quote-bearing password/salt give the correct digest" "${_PBKQ_REF}" "${_PBKQ}"

  _PBK_ITERS_BAD_RC=0
  ab::crypto::pbkdf2 'pw' 'salt' "not-a-number" >/dev/null 2>&1 && _PBK_ITERS_BAD_RC=0 || _PBK_ITERS_BAD_RC=$?
  _t_eq "pbkdf2: non-integer iterations rejected rc=1" "1" "${_PBK_ITERS_BAD_RC}"

  # Injection regression: hostile password must NOT execute attacker code.
  _PCANARY_DIR="$(mktemp -d /tmp/ab_pbkdf2_canary.XXXXXX)"
  _PCHILD="$(mktemp /tmp/ab_pbkdf2_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf 'ab::import crypto >/dev/null 2>&1\n'
    printf 'PW=%q\n' "x'; import os; os.system('touch ${_PCANARY_DIR}/canary'); a='"
    printf 'ab::crypto::pbkdf2 "${PW}" "salt" 10 >/dev/null 2>&1 || true\n'
  } >"${_PCHILD}"
  bash "${_PCHILD}" >/dev/null 2>&1 || true
  rm -f "${_PCHILD}"
  if [[ -e "${_PCANARY_DIR}/canary" ]]; then
    _t_fail "pbkdf2: injection regression" "no canary file" "python executed attacker code"
  else
    _t_ok "pbkdf2: injection regression (no code execution)"
  fi
  rm -rf "${_PCANARY_DIR}"

  # iters must be a positive integer — a python-source payload via iters is
  # rejected by the gate before any interpreter runs.
  _ICANARY_DIR="$(mktemp -d /tmp/ab_pbkdf2_iters.XXXXXX)"
  _ICHILD="$(mktemp /tmp/ab_pbkdf2_iters_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf 'ab::import crypto >/dev/null 2>&1\n'
    printf 'ITERS=%q\n' "1) or __import__('os').system('touch ${_ICANARY_DIR}/canary')"
    printf 'ab::crypto::pbkdf2 "pw" "salt" "${ITERS}" >/dev/null 2>&1 || true\n'
  } >"${_ICHILD}"
  bash "${_ICHILD}" >/dev/null 2>&1 || true
  rm -f "${_ICHILD}"
  if [[ -e "${_ICANARY_DIR}/canary" ]]; then
    _t_fail "pbkdf2: iters gate regression" "no canary file" "iters payload executed"
  else
    _t_ok "pbkdf2: iters gate (non-integer rejected, no execution)"
  fi
  rm -rf "${_ICANARY_DIR}"
else
  _t_skip "pbkdf2: no python3"
fi

# ---------------------------------------------------------------------------
_t_hdr "bcrypt hash/verify (2.3.24: env-passed args; fallback contract)"

if command -v python3 &>/dev/null; then
  _BH="$(ab::crypto::bcrypt_hash "test123" 2>/dev/null)"
  _t_true "bcrypt_hash: non-empty hash" _is_nonempty "${_BH}"
  if python3 -c "import bcrypt" 2>/dev/null; then
    _t_true "bcrypt_hash: bcrypt-format hash (\$2…)" _starts_bcryptfmt "${_BH}"
    ab::crypto::bcrypt_verify "test123" "${_BH}" >/dev/null 2>&1 && _BV_RC=0 || _BV_RC=$?
    _t_eq "bcrypt_verify: correct password rc=0 (bcrypt lib)" "0" "${_BV_RC}"
  else
    _t_true "bcrypt_hash: fallback format sha256:<salt><hash>" _starts_sha256fmt "${_BH}"
    ab::crypto::bcrypt_verify "test123" "${_BH}" >/dev/null 2>&1 && _BV_RC=0 || _BV_RC=$?
    _t_eq "bcrypt_verify: fallback verify rc=1 without bcrypt lib (documented contract)" "1" "${_BV_RC}"
  fi

  # Injection regression: hostile password must NOT execute attacker code in
  # either bcrypt_hash or bcrypt_verify.
  _BCANARY_DIR="$(mktemp -d /tmp/ab_bcrypt_canary.XXXXXX)"
  _BCHILD="$(mktemp /tmp/ab_bcrypt_child.XXXXXX)"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'set -euo pipefail\n'
    printf 'cd %q\n' "${AB_ROOT_DIR}"
    printf 'source ./astrabash.sh >/dev/null 2>&1\n'
    printf 'ab::import crypto >/dev/null 2>&1\n'
    printf 'PW=%q\n' "x'; import os; os.system('touch ${_BCANARY_DIR}/canary'); a='"
    printf 'ab::crypto::bcrypt_hash "${PW}" >/dev/null 2>&1 || true\n'
    printf 'ab::crypto::bcrypt_verify "${PW}" "h" >/dev/null 2>&1 || true\n'
  } >"${_BCHILD}"
  bash "${_BCHILD}" >/dev/null 2>&1 || true
  rm -f "${_BCHILD}"
  if [[ -e "${_BCANARY_DIR}/canary" ]]; then
    _t_fail "bcrypt: injection regression" "no canary file" "python executed attacker code"
  else
    _t_ok "bcrypt: injection regression hash+verify (no code execution)"
  fi
  rm -rf "${_BCANARY_DIR}"
else
  _t_skip "bcrypt: no python3"
fi

# Source-level regression: no interpolated bytes literals remain anywhere in
# the module (pbkdf2/bcrypt sources are env-based now).
_t_false "crypto.sh: no interpolated b' literals in python sources" \
  grep -q "b'\${" "${AB_ROOT_DIR}/modules/crypto/crypto.sh"

# ---------------------------------------------------------------------------
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
