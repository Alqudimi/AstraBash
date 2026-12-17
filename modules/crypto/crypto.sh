#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: crypto — Cryptography & Hashing
# =============================================================================
# Uses capability abstraction — auto-selects best available backend.
# =============================================================================

[[ -n "${_AB_MOD_CRYPTO_LOADED:-}" ]] && return 0
readonly _AB_MOD_CRYPTO_LOADED=1

# ---------------------------------------------------------------------------
# Hashing
# ---------------------------------------------------------------------------

ab::crypto::sha256() {
  ab::cap::sha256 "$1"
}

ab::crypto::sha1() {
  local backend
  # `|| backend=""`: capability::get returns 1 when no backend exists — a bare
  # assignment would abort the caller under `set -e` before the designed
  # "No sha1 backend" error path below is ever reached (batch-6 canary).
  backend="$(ab::capability::get "hash_sha1" 2>/dev/null)" || backend=""
  case "${backend}" in
    sha1sum) printf '%s' "$1" | sha1sum | cut -c1-40 ;;
    openssl) printf '%s' "$1" | openssl dgst -sha1 | awk '{print $NF}' ;;
    python3) printf '%s' "$1" | python3 -c "import sys,hashlib; print(hashlib.sha1(sys.stdin.read().encode()).hexdigest())" ;;
    shasum) printf '%s' "$1" | shasum -a 1 | cut -c1-40 ;;
    *)
      ab::error::throw "${AB_ERR_UNSUPPORTED}" "No sha1 backend"
      return 1
      ;;
  esac
}

ab::crypto::md5() {
  local backend
  # `|| backend=""`: same set -e contract as sha1 above.
  backend="$(ab::capability::get "hash_md5" 2>/dev/null)" || backend=""
  case "${backend}" in
    md5sum) printf '%s' "$1" | md5sum | cut -c1-32 ;;
    openssl) printf '%s' "$1" | openssl dgst -md5 | awk '{print $NF}' ;;
    python3) printf '%s' "$1" | python3 -c "import sys,hashlib; print(hashlib.md5(sys.stdin.read().encode()).hexdigest())" ;;
    md5) printf '%s' "$1" | md5 ;;
    *)
      ab::error::throw "${AB_ERR_UNSUPPORTED}" "No md5 backend"
      return 1
      ;;
  esac
}

ab::crypto::sha512() {
  local input="$1"
  if command -v sha512sum &>/dev/null; then
    printf '%s' "${input}" | sha512sum | cut -c1-128
  elif command -v openssl &>/dev/null; then
    printf '%s' "${input}" | openssl dgst -sha512 | awk '{print $NF}'
  elif command -v python3 &>/dev/null; then
    printf '%s' "${input}" | python3 -c "import sys,hashlib; print(hashlib.sha512(sys.stdin.read().encode()).hexdigest())"
  else
    ab::error::throw "${AB_ERR_UNSUPPORTED}" "No sha512 backend"
    return 1
  fi
}

ab::crypto::hmac_sha256() {
  local msg="$1" key="$2"
  if command -v openssl &>/dev/null; then
    printf '%s' "${msg}" | openssl dgst -sha256 -hmac "${key}" | awk '{print $NF}'
  elif command -v python3 &>/dev/null; then
    # INJECTION-SAFE: key/msg travel through the environment, never inside
    # the python source text. Before 2.3.23 both were embedded directly in
    # the python bytes literals (interpolated between quotes) — a value
    # containing a quote broke out of the literal and executed arbitrary
    # python (canary-proven 2026-12-17, same class as the net::port_open
    # fix in 2.3.22).
    AB_CRYPTO_HMAC_KEY="${key}" AB_CRYPTO_HMAC_MSG="${msg}" python3 -c "
import hmac, hashlib, os
key = os.environ.get('AB_CRYPTO_HMAC_KEY', '').encode('utf-8')
msg = os.environ.get('AB_CRYPTO_HMAC_MSG', '').encode('utf-8')
print(hmac.new(key, msg, hashlib.sha256).hexdigest())
"
  else
    ab::error::throw "${AB_ERR_UNSUPPORTED}" "No HMAC backend"
    return 1
  fi
}

ab::crypto::hash_file() {
  local path="$1" algo="${2:-sha256}"
  [[ ! -f "${path}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "${path}"
    return 1
  }
  case "${algo}" in
    sha256) sha256sum "${path}" 2>/dev/null | cut -c1-64 ||
      openssl dgst -sha256 "${path}" 2>/dev/null | awk '{print $NF}' ;;
    sha1) sha1sum "${path}" 2>/dev/null | cut -c1-40 ;;
    md5) md5sum "${path}" 2>/dev/null | cut -c1-32 ;;
  esac
}

ab::crypto::verify_hash() {
  local path="$1" expected="$2" algo="${3:-sha256}"
  local actual
  # `|| actual=""`: hash_file returns 1 for a missing file — capture that as
  # an empty hash so verify falls through to its rc=1 mismatch contract
  # instead of aborting the caller under `set -e` (batch-6 canary).
  actual="$(ab::crypto::hash_file "${path}" "${algo}")" || actual=""
  [[ "${actual}" == "${expected}" ]]
}

# ---------------------------------------------------------------------------
# Base64
# ---------------------------------------------------------------------------

ab::crypto::base64_encode() { ab::cap::b64_encode "$1"; }
ab::crypto::base64_decode() { ab::cap::b64_decode "$1"; }

# ---------------------------------------------------------------------------
# Random generation
# ---------------------------------------------------------------------------

ab::crypto::random_bytes() {
  local n="${1:-16}"
  if command -v openssl &>/dev/null; then
    openssl rand "${n}" 2>/dev/null
  else
    dd if=/dev/urandom bs="${n}" count=1 2>/dev/null
  fi
}

ab::crypto::random_hex() {
  local n="${1:-32}" # hex chars (n/2 bytes)
  if command -v openssl &>/dev/null; then
    openssl rand -hex $((n / 2)) 2>/dev/null
  else
    dd if=/dev/urandom bs=$((n / 2)) count=1 2>/dev/null |
      od -A n -t x1 | tr -d ' \n' | head -c "${n}"
  fi
}

ab::crypto::random_string() {
  local length="${1:-32}" chars="${2:-ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789}"
  local result="" i
  for ((i = 0; i < length; i++)); do
    result+="${chars:$((RANDOM % ${#chars})):1}"
  done
  printf '%s' "${result}"
}

ab::crypto::uuid() {
  if [[ -f /proc/sys/kernel/random/uuid ]]; then
    cat /proc/sys/kernel/random/uuid
  elif command -v uuidgen &>/dev/null; then
    uuidgen | tr '[:upper:]' '[:lower:]'
  elif command -v python3 &>/dev/null; then
    python3 -c "import uuid; print(uuid.uuid4())"
  else
    # Fallback: construct a pseudo-UUID from random data
    local r
    r="$(ab::crypto::random_hex 32)"
    printf '%s-%s-%s-%s-%s\n' \
      "${r:0:8}" "${r:8:4}" "4${r:13:3}" \
      "$((0x8 | (0x3 & 0x${r:17:1})))${r:18:3}" \
      "${r:20:12}"
  fi
}

# ---------------------------------------------------------------------------
# AES encryption (requires openssl)
# ---------------------------------------------------------------------------

ab::crypto::encrypt_aes() {
  local plaintext="$1" passphrase="$2"
  command -v openssl &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "openssl"
    return 1
  }
  printf '%s' "${plaintext}" |
    openssl enc -aes-256-cbc -pbkdf2 -pass "pass:${passphrase}" 2>/dev/null |
    openssl base64 -A
}

ab::crypto::decrypt_aes() {
  local ciphertext="$1" passphrase="$2"
  command -v openssl &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "openssl"
    return 1
  }
  # `-A` on base64 -d (2.3.24): encrypt_aes emits a single newline-less base64
  # line, and on OpenSSL 3.x `openssl base64 -d` WITHOUT `-A` returns empty
  # output when stdin lacks a trailing newline — so decryption silently
  # produced nothing (verified 2026-12-18, OpenSSL 3.5.9). `-A` decodes the
  # single line regardless and restores the round-trip.
  printf '%s' "${ciphertext}" |
    openssl base64 -d -A |
    openssl enc -d -aes-256-cbc -pbkdf2 -pass "pass:${passphrase}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# JWT (decode only — no verification, for payload inspection)
# ---------------------------------------------------------------------------

ab::crypto::jwt_decode() {
  local token="$1" part="${2:-payload}"
  local idx=0
  [[ "${part}" == "header" ]] && idx=0
  [[ "${part}" == "payload" ]] && idx=1

  local segment
  segment="$(printf '%s' "${token}" | cut -d'.' -f$((idx + 1)))"
  # Add base64 padding
  local padded="${segment}"
  case $((${#padded} % 4)) in
    2) padded="${padded}==" ;;
    3) padded="${padded}=" ;;
  esac

  if command -v base64 &>/dev/null; then
    printf '%s' "${padded}" | base64 -d 2>/dev/null
  else
    printf '%s' "${padded}" | openssl base64 -d 2>/dev/null
  fi
}

# ---------------------------------------------------------------------------
# Password hashing (bcrypt-compatible via python3)
# ---------------------------------------------------------------------------

ab::crypto::pbkdf2() {
  local password="$1" salt="${2:-$(ab::crypto::random_hex 16)}" iters="${3:-100000}"
  command -v python3 &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "python3"
    return 1
  }
  # INJECTION-SAFE (2.3.24): password/salt/iters travel through the
  # environment, never inside the python source text. Before 2.3.24 all three
  # were interpolated between python quotes — a value containing a quote broke
  # out of the literal and executed arbitrary python (canary-proven
  # 2026-12-18, same class as the hmac_sha256 fix in 2.3.23). iters is
  # additionally gated to a positive integer so it can never become python
  # source even through the env path.
  [[ "${iters}" =~ ^[1-9][0-9]*$ ]] || {
    ab::error::throw "${AB_ERR_INVALID_ARGS}" "pbkdf2: iterations must be a positive integer"
    return 1
  }
  AB_CRYPTO_PBKDF2_PASSWORD="${password}" \
  AB_CRYPTO_PBKDF2_SALT="${salt}" \
  AB_CRYPTO_PBKDF2_ITERS="${iters}" \
  python3 -c "
import hashlib, binascii, os
password = os.environ.get('AB_CRYPTO_PBKDF2_PASSWORD', '').encode('utf-8')
salt = os.environ.get('AB_CRYPTO_PBKDF2_SALT', '').encode('utf-8')
iters = int(os.environ.get('AB_CRYPTO_PBKDF2_ITERS', '100000'))
dk = hashlib.pbkdf2_hmac('sha256', password, salt, iters)
print(binascii.hexlify(dk).decode())
"
}

ab::crypto::bcrypt_hash() {
  local password="$1"
  command -v python3 &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "python3"
    return 1
  }
  # INJECTION-SAFE (2.3.24): password travels through the environment, never
  # inside the python source text (canary-proven quote escape before the fix,
  # same class as hmac_sha256 2.3.23 / pbkdf2 2.3.24).
  AB_CRYPTO_BCRYPT_PASSWORD="${password}" python3 -c "
import os
password = os.environ.get('AB_CRYPTO_BCRYPT_PASSWORD', '').encode('utf-8')
try:
    import bcrypt
    print(bcrypt.hashpw(password, bcrypt.gensalt()).decode())
except ImportError:
    import hashlib, base64
    salt = base64.b64encode(os.urandom(16)).decode()
    print('sha256:\$' + salt + '\$' + hashlib.sha256(password + base64.b64decode(salt)).hexdigest())
" 2>/dev/null
}

ab::crypto::bcrypt_verify() {
  local password="$1" hash="$2"
  command -v python3 &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "python3"
    return 1
  }
  # INJECTION-SAFE (2.3.24): password/hash travel through the environment.
  # (The old interpolation sat after `import bcrypt` inside try, so without
  # the lib the injected expression was dead code — with the lib installed
  # it evaluated. Both paths are env-based now.)
  AB_CRYPTO_BCRYPT_PASSWORD="${password}" AB_CRYPTO_BCRYPT_HASH="${hash}" python3 -c "
import sys, os
password = os.environ.get('AB_CRYPTO_BCRYPT_PASSWORD', '').encode('utf-8')
try:
    import bcrypt
    hash = os.environ.get('AB_CRYPTO_BCRYPT_HASH', '').encode('utf-8')
    sys.exit(0 if bcrypt.checkpw(password, hash) else 1)
except ImportError:
    sys.exit(1)
" 2>/dev/null
}
