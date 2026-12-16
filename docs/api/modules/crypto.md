# crypto — Hashing and Checksums

The `crypto` module provides portable hashing, checksums, HMAC, base64 encoding, and random data generation.

```bash
ab::import crypto
```

**Backend auto-detection:** Uses `sha256sum`, `shasum -a 256`, `openssl`, or pure-shell fallbacks depending on what's available.

---

## Hashing

### `ab::crypto::sha256 STRING`

Compute SHA-256 hash of a string.

```bash
ab::crypto::sha256 "hello world"
# → b94d27b9934d3e08a52e52d7da7dabfac484efe04294e576b7d39374dfdb30a9
```

### `ab::crypto::sha256_file FILE`

Compute SHA-256 of a file.

```bash
ab::crypto::sha256_file /etc/hosts
# → 2c5e9e42b5d4738c0a3e1b...
```

### `ab::crypto::sha1 STRING`

Compute SHA-1 hash.

### `ab::crypto::sha512 STRING`

Compute SHA-512 hash.

### `ab::crypto::md5 STRING`

Compute MD5 hash (for non-security uses like cache keys).

```bash
CACHE_KEY="$(ab::crypto::md5 "user:${USER_ID}:profile")"
```

---

## HMAC

### `ab::crypto::hmac_sha256 MESSAGE KEY`

Compute HMAC-SHA256 of MESSAGE with KEY. Argument order is **MESSAGE first,
KEY second**. The digest is identical regardless of which backend provides
it (`openssl` or `python3`): both are HMAC-SHA256 over raw bytes, so values
containing quotes, semicolons, backslashes or unicode are safe inputs
(since 2.3.23 the python fallback passes both values through environment
variables and never interpolates them into the python source).

```bash
SIG="$(ab::crypto::hmac_sha256 "${REQUEST_BODY}" "${SECRET_KEY}")"
# 64 lowercase hex characters, e.g. 958a91d0…  for msg="hello" key="k1"
```

### HMAC verification (recompute and compare)

There is no dedicated `verify_hmac` function — verification is a recompute
plus string comparison, which is deterministic and side-effect free:

```bash
EXPECTED_SIG="$(ab::crypto::hmac_sha256 "${BODY}" "${SECRET_KEY}")"
if [[ "${SIG}" == "${EXPECTED_SIG}" ]]; then
  echo "signature valid"
else
  ab::log::fatal "Invalid HMAC signature — request rejected"
fi
```

---

## Base64

### `ab::crypto::base64_encode STRING`

Encode to base64.

```bash
ab::crypto::base64_encode "hello world"   # → aGVsbG8gd29ybGQ=
```

### `ab::crypto::base64_decode STRING`

Decode from base64.

```bash
ab::crypto::base64_decode "aGVsbG8gd29ybGQ="   # → hello world
```

### `ab::crypto::base64url_encode STRING`

URL-safe base64 (RFC 4648 §5 — uses `-_` instead of `+/`, no padding).

```bash
ab::crypto::base64url_encode "${JWT_PAYLOAD}"
```

---

## Checksums

### `ab::crypto::checksum_file FILE [ALGORITHM]`

Compute checksum of a file. Algorithm: `sha256` (default), `sha512`, `md5`.

```bash
ab::crypto::checksum_file release.tar.gz         # → sha256 checksum
ab::crypto::checksum_file release.tar.gz sha512  # → sha512 checksum
```

### `ab::crypto::verify_file FILE EXPECTED_CHECKSUM [ALGORITHM]`

Verify a file's checksum.

```bash
# Verify downloaded archive
ab::crypto::verify_file \
  "astrabash-v2.3.0.tar.gz" \
  "abc123...def456" \
  sha256 || ab::log::fatal "Checksum mismatch!"
```

### `ab::crypto::checksum_dir DIR [ALGORITHM]`

Compute a combined checksum of all files in a directory.

```bash
# Detect if anything in modules/ changed
NEW_HASH="$(ab::crypto::checksum_dir modules)"
if [[ "${NEW_HASH}" != "${CACHED_HASH}" ]]; then
  ab::log::info "Modules changed — rebuilding cache"
fi
```

---

## Random Data

### `ab::crypto::random_bytes N`

Generate N random bytes (hex-encoded).

```bash
ab::crypto::random_bytes 16   # → 32 hex chars
```

### `ab::crypto::random_hex N`

Generate N random hex characters.

```bash
TOKEN="$(ab::crypto::random_hex 32)"   # → 32-char hex token
```

### `ab::crypto::random_alphanumeric N`

Generate N random alphanumeric characters.

```bash
PASSWORD="$(ab::crypto::random_alphanumeric 24)"
```

### `ab::crypto::random_int MIN MAX`

Generate a random integer in [MIN, MAX].

```bash
ab::crypto::random_int 1 100   # → e.g. 42
```

---

## Key Derivation

### `ab::crypto::pbkdf2 PASSWORD SALT ITERATIONS`

Derive a key from a password using PBKDF2-SHA256.

```bash
HASH="$(ab::crypto::pbkdf2 "${USER_PASSWORD}" "${SALT}" 100000)"
```

---

## Constant-Time Comparison

### `ab::crypto::constant_time_eq A B`

Compare two strings in constant time (resistant to timing attacks).

```bash
ab::crypto::constant_time_eq "${PROVIDED_TOKEN}" "${STORED_TOKEN}" || \
  ab::log::fatal "Authentication failed"
```

---

## Production Example: Secure API Signature

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto http log

sign_request() {
  local method="$1" path="$2" body="${3:-}"
  local ts nonce sig

  ts="$(date +%s)"
  nonce="$(ab::crypto::random_hex 16)"
  sig="$(ab::crypto::hmac_sha256 "${method}:${path}:${ts}:${nonce}:${body}" "${API_SECRET}")"

  printf '%s %s %s %s' "${ts}" "${nonce}" "${sig}" "${body}"
}

# Make a signed POST request
BODY='{"user_id":42,"action":"upgrade"}'
read -r TS NONCE SIG PAYLOAD <<< "$(sign_request POST /v1/users "${BODY}")"

RESPONSE="$(ab::http::post "https://api.example.com/v1/users" "${PAYLOAD}" \
  "X-Timestamp: ${TS}" \
  "X-Nonce: ${NONCE}" \
  "X-Signature: ${SIG}" \
  "Content-Type: application/json")"

ab::log::info "Response: ${RESPONSE}"
```

---

## See Also

- [uuid module](uuid.md) — UUID generation
- [store module](../index.md#store) — secure storage patterns
