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
_is_hex() { printf '%s' "$1" | grep -qE '^[0-9a-f]+$'; }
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
printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
