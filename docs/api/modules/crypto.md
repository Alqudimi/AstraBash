# crypto — Hashing, HMAC, AES, JWT, Password Hashing & Random Data

The `crypto` module provides portable hashing, file checksums, HMAC signing,
AES-256 encryption, JWT payload inspection, PBKDF2/bcrypt password hashing and
random data generation — all without leaving bash.

> **Accuracy note (2026-12-18, rebuilt on the real API of v2.3.24):** every
> function, signature, digest, exit code and example below was executed on the
> real framework before publishing (verifier:
> `scripts/verify_crypto_clipboard_docs.sh`). The 8 functions documented on
> this page before 2.3.24 (`sha256_file`, `base64url_encode`, `checksum_file`,
> `verify_file`, `checksum_dir`, `random_alphanumeric`, `random_int`,
> `constant_time_eq`) **do not exist** — this page now documents the real
> 19-function API and gives executed recipes for the missing conveniences.

```bash
ab::import crypto
```

**Backend auto-detection** — the module selects the best available tool per
function, in this order:

| Function family | Backends tried, in order | Requires |
| --- | --- | --- |
| `sha256` | capability registry (`sha256sum`, `shasum -a 256`, `openssl`, python3, pure-shell) | any one |
| `sha1` / `md5` | capability registry (`sha1sum`/`md5sum`, `openssl`, python3, `shasum`, `md5`) | any one |
| `sha512` | `sha512sum` → `openssl dgst -sha512` → python3 | any one |
| `hmac_sha256` | `openssl dgst -sha256 -hmac` → python3 `hmac` | any one |
| `hash_file` / `verify_hash` | `sha256sum`/`sha1sum`/`md5sum` → `openssl dgst` | any one |
| `base64_encode` / `base64_decode` | capability registry (`base64`, `openssl base64`, python3, pure-shell) | any one |
| `random_bytes` / `random_hex` | `openssl rand` → `/dev/urandom` (`dd`+`od`) | any one |
| `uuid` | `/proc/sys/kernel/random/uuid` → `uuidgen` → python3 → random_hex fallback | any one |
| `encrypt_aes` / `decrypt_aes` | `openssl enc -aes-256-cbc -pbkdf2` (mandatory) | openssl |
| `jwt_decode` | `base64 -d` → `openssl base64 -d` | any one |
| `pbkdf2` | python3 `hashlib.pbkdf2_hmac` (mandatory) | python3 |
| `bcrypt_hash` / `bcrypt_verify` | python3 `bcrypt` lib → sha256 fallback (hash only) | python3 |

---

## Function Inventory (19 public functions)

| Function | Signature | Returns | Exit |
| --- | --- | --- | --- |
| `ab::crypto::sha256` | `STRING` | 64 lowercase hex chars | 0, or `ERR_UNSUPPORTED` if no backend |
| `ab::crypto::sha1` | `STRING` | 40 lowercase hex chars | 0, or `ERR_UNSUPPORTED` |
| `ab::crypto::md5` | `STRING` | 32 lowercase hex chars | 0, or `ERR_UNSUPPORTED` |
| `ab::crypto::sha512` | `STRING` | 128 lowercase hex chars | 0, or `ERR_UNSUPPORTED` |
| `ab::crypto::hmac_sha256` | `MESSAGE KEY` | 64 lowercase hex chars | 0, or `ERR_UNSUPPORTED` |
| `ab::crypto::hash_file` | `PATH [ALGORITHM=sha256]` | hex digest of file contents | 0, or `ERR_FILE_NOT_FOUND` |
| `ab::crypto::verify_hash` | `PATH EXPECTED [ALGORITHM=sha256]` | nothing | 0 match / 1 mismatch or missing file |
| `ab::crypto::base64_encode` | `STRING` | base64 text | 0 |
| `ab::crypto::base64_decode` | `STRING` | decoded bytes | 0 |
| `ab::crypto::random_bytes` | `[N=16]` | **N raw bytes** (binary, not hex) | 0 |
| `ab::crypto::random_hex` | `[N=32]` | N lowercase hex chars (N/2 bytes entropy) | 0 |
| `ab::crypto::random_string` | `[LENGTH=32] [CHARS]` | LENGTH chars from CHARS | 0 |
| `ab::crypto::uuid` | — | UUID v4 string | 0 |
| `ab::crypto::encrypt_aes` | `PLAINTEXT PASSPHRASE` | single-line base64 ciphertext | 0, or `ERR_CMD_NOT_FOUND` without openssl |
| `ab::crypto::decrypt_aes` | `CIPHERTEXT PASSPHRASE` | plaintext | 0, or 1 on wrong passphrase / bad input |
| `ab::crypto::jwt_decode` | `TOKEN [PART=payload]` | decoded JSON section | 0 |
| `ab::crypto::pbkdf2` | `PASSWORD [SALT] [ITERATIONS=100000]` | 64 lowercase hex chars | 0, `ERR_CMD_NOT_FOUND` without python3, `ERR_INVALID_ARGS` if ITERATIONS is not a positive integer |
| `ab::crypto::bcrypt_hash` | `PASSWORD` | bcrypt `$2b$…` string, or `sha256:$<salt>$<64hex>` fallback | 0, `ERR_CMD_NOT_FOUND` without python3 |
| `ab::crypto::bcrypt_verify` | `PASSWORD HASH` | nothing | 0 valid / 1 invalid, or without the bcrypt lib always 1 |

There is **no** `sha256_file`, `checksum_file`, `checksum_dir`, `verify_file`,
`base64url_encode`, `random_alphanumeric`, `random_int` or `constant_time_eq`
in this module. The real functions plus executed recipes below cover those use
cases (`hash_file`, `verify_hash`, `random_string` and the recipes in
[Recipes](#recipes-copy-paste-run)).

---

## Hashing strings

### `ab::crypto::sha256 STRING`

SHA-256 digest of a string, 64 lowercase hex characters. The string is hashed
**without any trailing newline** (`printf '%s'`):

```bash
ab::crypto::sha256 "hello world"
# → b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9

ab::crypto::sha256 "hello"
# → 2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824
```

### `ab::crypto::sha1 STRING`

SHA-1 digest, 40 hex characters (non-security uses only):

```bash
ab::crypto::sha1 "hello"
# → aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d
```

When the capability registry has no `hash_sha1` backend at all, the function
throws `ERR_UNSUPPORTED: No sha1 backend` and exits 1 (safe under `set -e`):

```bash
ab::registry::set_capability hash_sha1 none
ab::crypto::sha1 "x" 2>/dev/null   # → exit 1, [ERROR] ERR_UNSUPPORTED: No sha1 backend
```

### `ab::crypto::md5 STRING`

MD5 digest, 32 hex characters. **Not for security** — fine for cache keys:

```bash
ab::crypto::md5 "hello"
# → 5d41402abc4b2a76b9719d911017c592

CACHE_KEY="$(ab::crypto::md5 "user:${USER_ID}:profile")"
```

Same `ERR_UNSUPPORTED: No md5 backend` contract as `sha1`.

### `ab::crypto::sha512 STRING`

SHA-512 digest, 128 hex characters:

```bash
ab::crypto::sha512 "hello"
# → 9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca7
#   2323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043
```

---

## Hashing files

### `ab::crypto::hash_file PATH [ALGORITHM=sha256]`

Digest of a **file's contents**. Supported algorithms: `sha256` (default),
`sha1`, `md5` — exactly these three.

```bash
printf 'hello\n' > /tmp/ab_doc_file.txt
ab::crypto::hash_file /tmp/ab_doc_file.txt          # sha256 by default
# → 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03
ab::crypto::hash_file /tmp/ab_doc_file.txt sha1     # → f572d396fae9206628714fb2ce00f72e94f2258f
ab::crypto::hash_file /tmp/ab_doc_file.txt md5      # → b1946ac92492d2347c6235b4d2611184
```

Contracts you can rely on:

- A **missing file** throws `ERR_FILE_NOT_FOUND` and exits 1 — and this path
  is `set -e`-safe (the caller's script does not abort silently):

  ```bash
  ab::crypto::hash_file /no/such/file 2>/dev/null   # → exit 1
  ```

- `sha512` is **not** a supported file algorithm (it is silently ignored and
  produces empty output) — use `sha256`, `sha1` or `md5` for files.
- The digest covers the file's raw bytes, trailing newline included
  (`hello\n` hashes differently from `hello`).

### `ab::crypto::verify_hash PATH EXPECTED [ALGORITHM=sha256]`

Compare a file's digest against an expected hex string. **Exit-code contract:
0 = match, 1 = mismatch or missing file** (never aborts under `set -e`):

```bash
H="$(ab::crypto::hash_file /tmp/ab_doc_file.txt)"
ab::crypto::verify_hash /tmp/ab_doc_file.txt "${H}" && echo "intact"
# → intact
ab::crypto::verify_hash /tmp/ab_doc_file.txt "0000wrong" || echo "corrupted"
# → corrupted
ab::crypto::verify_hash /missing/file "${H}" || echo "not found (exit 1)"
# → not found (exit 1)
```

---

## HMAC

### `ab::crypto::hmac_sha256 MESSAGE KEY`

HMAC-SHA256 of MESSAGE under KEY. Argument order is **MESSAGE first, KEY
second**. The digest is identical across backends (`openssl` and python3 are
both HMAC-SHA256 over raw bytes), so values containing quotes, semicolons,
backslashes or unicode are safe inputs. Since 2.3.23 the python fallback
passes both values through the `AB_CRYPTO_HMAC_KEY` / `AB_CRYPTO_HMAC_MSG`
environment variables and never interpolates them into the python source.

```bash
ab::crypto::hmac_sha256 "hello" "k1"
# → 958a91d085768abe7198288c5e5b2e19398498ed33e20d8353ec2cf5cbd33729

SIG="$(ab::crypto::hmac_sha256 "${REQUEST_BODY}" "${SECRET_KEY}")"
# 64 lowercase hex characters
```

### HMAC verification — recompute and compare

There is **no `verify_hmac` function** (it never existed). Verification is a
recompute plus string comparison, which is deterministic and side-effect free:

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

```bash
ab::crypto::base64_encode "hello world"
# → aGVsbG8gd29ybGQ=
```

### `ab::crypto::base64_decode STRING`

```bash
ab::crypto::base64_decode "aGVsbG8gd29ybGQ="
# → hello world
```

There is **no `base64url_encode` function**. Use the executed recipe in
[Recipes](#url-safe-base64-jwt-style) instead.

---

## Random data

### `ab::crypto::random_bytes [N=16]`

N **raw binary bytes** on stdout (not hex — pipe through `od`/`xxd` to view):

```bash
ab::crypto::random_bytes 32 | od -An -tx1
# →  9b e1 47 1d e3 e9 b2 fc 86 fb e4 d8 3e b4 df f2
#    1a 30 09 51 01 1d 65 fe d2 d2 b5 2d 0d ff eb b1
ab::crypto::random_bytes 16 | wc -c        # → 16 (raw byte count)
```

Backends: `openssl rand N` when available, otherwise `dd if=/dev/urandom`.

### `ab::crypto::random_hex [N=32]`

N lowercase hex characters (drawn from N/2 random bytes — N should be even
for full bytes):

```bash
ab::crypto::random_hex 10
# → 8f10997334

TOKEN="$(ab::crypto::random_hex 32)"   # 32-char hex token
```

### `ab::crypto::random_string [LENGTH=32] [CHARS]`

LENGTH characters drawn from CHARS (default:
`ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789`):

```bash
ab::crypto::random_string 10 'AB12'
# → AAABAA2BBA

PASSWORD="$(ab::crypto::random_string 24)"
```

> **Security note:** `random_string` uses bash `$RANDOM`, which is **not
> cryptographically secure**. Use `random_hex`/`random_bytes` (urandom-based)
> for tokens, keys and anything an attacker must not predict; `random_string`
> is fine for identifiers, test data and non-adversarial IDs.

### `ab::crypto::uuid`

UUID v4 from the best source (`/proc/sys/kernel/random/uuid` → `uuidgen` →
python3 → pseudo-UUID from `random_hex`):

```bash
ab::import crypto validate        # validate for the is_uuid checker
ab::crypto::uuid
# → 757da441-3b74-44b0-89dc-fa2d12112e28
ab::validate::is_uuid "$(ab::crypto::uuid)" && echo "valid"
# → valid
```

---

## AES-256 encryption

### `ab::crypto::encrypt_aes PLAINTEXT PASSPHRASE`

Encrypt with `openssl enc -aes-256-cbc -pbkdf2` and emit a **single-line
base64** ciphertext (no trailing newline). Requires openssl
(`ERR_CMD_NOT_FOUND` otherwise):

```bash
CT="$(ab::crypto::encrypt_aes "top secret data" 'p@ss"word')"
echo "${CT}"
# → U2FsdGVkX1/eyQtmiTx9ClyWkE7DMDZNyeyRV0u8... (Salted__ format, single line)
```

### `ab::crypto::decrypt_aes CIPHERTEXT PASSPHRASE`

Inverse of `encrypt_aes`. **Since 2.3.24 the decoder uses
`openssl base64 -d -A`** — before that, OpenSSL 3.x returned empty output
because the single-line base64 has no trailing newline. Passphrases may
contain quotes and spaces (the shell argument stays one string):

```bash
PT="$(ab::crypto::decrypt_aes "${CT}" 'p@ss"word')"
echo "${PT}"
# → top secret data
```

- Wrong passphrase or corrupted ciphertext: **empty output, exit 1** (checked
  against `openssl`'s padding failures):

  ```bash
  ab::crypto::decrypt_aes "${CT}" "wrong-pass" 2>/dev/null   # → "" and exit 1
  ```

- The pair is symmetrical by construction — round-trip:

  ```bash
  ab::crypto::decrypt_aes "$(ab::crypto::encrypt_aes "round trip" "key")" "key"
  # → round trip
  ```

---

## JWT decoding (payload inspection only)

### `ab::crypto::jwt_decode TOKEN [PART=payload]`

Decode the base64url sections of a JWT. `PART` is `header` or `payload`
(default). **This performs NO signature verification** — for inspection,
never for authentication decisions:

```bash
TOKEN="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1c2VyNDIiLCJyb2xlIjoiYWRtaW4ifQ.sig-not-verified"
ab::crypto::jwt_decode "${TOKEN}" header
# → {"alg":"HS256","typ":"JWT"}
ab::crypto::jwt_decode "${TOKEN}"
# → {"sub":"user42","role":"admin"}
```

To *verify* a JWT signature, recompute with `hmac_sha256` over
`header.payload` using your server secret and compare (recompute-and-compare
pattern above).

---

## Key derivation

### `ab::crypto::pbkdf2 PASSWORD [SALT] [ITERATIONS=100000]`

PBKDF2-SHA256 through python3 `hashlib` (mandatory python3,
`ERR_CMD_NOT_FOUND` otherwise). Omitted SALT gets a random 16-hex value;
ITERATIONS defaults to 100000. **Since 2.3.24** the three values travel
through the `AB_CRYPTO_PBKDF2_PASSWORD` / `AB_CRYPTO_PBKDF2_SALT` /
`AB_CRYPTO_PBKDF2_ITERS` environment variables — quote-bearing passwords are
hashed correctly, and a non-integer ITERATIONS is rejected with
`ERR_INVALID_ARGS` before any interpreter runs:

```bash
ab::crypto::pbkdf2 "password" "salt" 1000
# → 632c2812e46d4604102ba7618e9d6d7d2f8128f6266b4a03264d2a0460b7dcb3
# (identical to: python3 -c "import hashlib,binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b'password', b'salt', 1000)).decode())")

HASH="$(ab::crypto::pbkdf2 "${USER_PASSWORD}" "${SALT}")"   # default 100000 iters
```

```bash
ab::crypto::pbkdf2 "pw" "salt" "not-a-number" 2>/dev/null
# → exit 1, [ERROR] ERR_INVALID_ARGS: pbkdf2: iterations must be a positive integer
```

Store `SALT` alongside the derived hash; derive with the same salt at login
time and compare the 64-hex digests.

---

## Password hashing (bcrypt)

### `ab::crypto::bcrypt_hash PASSWORD`

Two output formats, depending on the environment:

| Environment | Output format |
| --- | --- |
| python3 **with** the `bcrypt` lib installed | standard bcrypt: `$2b$12$…` (60 chars) |
| python3 **without** the lib | fallback: `sha256:$<base64-salt>$<64-hex-digest>` |

```bash
ab::crypto::bcrypt_hash "test123"
# → sha256:$0fhHVpARZiE/slZ5ZL6jvA==$581ede4324946f3fdb245c074cd94252f9fd5408f382976bc09d36a9340d387b
```

The fallback is a **salted SHA-256** (single iteration), documented honestly
as a compatibility shim — it is not bcrypt's cost factor. Requires python3
(`ERR_CMD_NOT_FOUND` otherwise). Since 2.3.24 the password travels through
the `AB_CRYPTO_BCRYPT_PASSWORD` environment variable (the value previously
sat interpolated in the python source).

### `ab::crypto::bcrypt_verify PASSWORD HASH`

Exit-code contract: **0 = password matches HASH, 1 = mismatch, hash
malformed, OR the python `bcrypt` lib is not installed**. In the fallback
environment, verification of even the module's own `sha256:$…$…` hashes
returns 1 — the shim cannot verify itself. Verify a fallback hash manually
with the executed recipe:

```bash
H="$(ab::crypto::bcrypt_hash 'test123')"
# H = sha256:$<salt>$<digest>
SALT="${H#sha256:\$}"; SALT="${SALT%%\$*}"
DIG="${H##*\$}"
RECALC="$(python3 -c "
import hashlib, base64
salt = base64.b64decode('${SALT}')
print(hashlib.sha256(b'test123' + salt).hexdigest())
")"
[[ "${RECALC}" == "${DIG}" ]] && echo "password correct"
# → password correct
```

Since 2.3.24 the password and hash travel through
`AB_CRYPTO_BCRYPT_PASSWORD` / `AB_CRYPTO_BCRYPT_HASH` environment variables.

---

## Recipes (copy-paste & run)

Four conveniences that other frameworks expose as functions do not exist in
`crypto` — these are the executed, deterministic bash equivalents.

### URL-safe base64 (JWT style)

RFC 4648 §5: `+`→`-`, `/`→`_`, padding stripped (encode), restored on decode
(the `--` stops `tr` from parsing `-_` as an option):

```bash
X='subject?>&param=1/2+3'
# encode → URL-safe, padding-free
E="$(ab::crypto::base64_encode "${X}" | tr '+/' '-_' | tr -d '=')"
echo "${E}"
# → c3ViamVjdD8-JnBhcmFtPTEvMisz

# decode → restore the standard alphabet, re-pad, decode
P="${E}"
case $(( ${#P} % 4 )) in 2) P="${P}==";; 3) P="${P}=";; esac
D="$(ab::crypto::base64_decode "$(printf '%s' "${P}" | tr -- '-_' '+/')")"
echo "${D}"
# → subject?>&param=1/2+3
```

### Directory checksum (deterministic)

`crypto` has no `checksum_dir`. This recipe is order-independent (files are
sorted with `-z` NUL delimiters, safe for any filename) and reproducible:

```bash
DIR_HASH="$(find modules/crypto -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
echo "${DIR_HASH}"
# → b4e290064bc1b1ac1ea4... (stable across runs while contents are unchanged)
```

Use it for cache invalidation: recompute and compare against the stored hash.

### Constant-time comparison (timing-attack resistant)

`crypto` has no `constant_time_eq`. For secret comparisons (tokens,
signatures) prefer HMAC-recompute-and-compare; when you need constant-time
equality, use python's `hmac.compare_digest` (exit 0 equal / 1 different):

```bash
ct_eq() {  # ct_eq A B → 0 when equal
  python3 -c 'import hmac, sys; sys.exit(0 if hmac.compare_digest(sys.argv[1].encode(), sys.argv[2].encode()) else 1)' \
    "$1" "$2"
}
ct_eq "tok123" "tok123" && echo "equal"      # → equal
ct_eq "tok123" "tok999" && echo "equal" || echo "different"
# → different
```

### Random integer in a range

`crypto` has no `random_int`. For non-adversarial picks (shuffle, sampling):

```bash
MIN=1; MAX=100
R=$(( MIN + RANDOM % (MAX - MIN + 1) ))
echo "${R}"
# → 25   (uniform-enough for scripts; modulo bias exists and $RANDOM is
#         not cryptographic — never use it for secrets/tokens)
```

For secrets-free but better uniformity, draw a byte from `random_bytes`:
`R=$(( MIN + $(ab::crypto::random_hex 2 | printf '%d' 0x$(cat)) % (MAX - MIN + 1) ))`.

---

## Production Example: File Integrity Monitor

Complete, runnable — hashes a directory tree, stores the baseline, and
reports changes on every run:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto store log

TARGET="${1:-modules}"
BASELINE_KEY="integrity:${TARGET//\//_}"

baseline="$(ab::store::get "${BASELINE_KEY}" 2>/dev/null || true)"
current="$(find "${TARGET}" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"

if [[ -z "${baseline}" ]]; then
  ab::store::set "${BASELINE_KEY}" "${current}"
  ab::log::info "Baseline recorded for ${TARGET}: ${current}"
elif [[ "${current}" != "${baseline}" ]]; then
  ab::log::fatal "Integrity violation in ${TARGET} — baseline mismatch"
else
  ab::log::info "${TARGET} intact (${current:0:16}…)"
fi
```

## Production Example: Signed API Request

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto http log

BODY='{"user_id":42,"action":"upgrade"}'
TS="$(date +%s)"
NONCE="$(ab::crypto::random_hex 16)"
SIG="$(ab::crypto::hmac_sha256 "POST:/v1/users:${TS}:${NONCE}:${BODY}" "${API_SECRET:-demo-secret}")"

# headers are set on the module's array before the request
# (ab::http::post takes exactly two arguments: URL and BODY)
ab::http::set_header "X-Timestamp" "${TS}"
ab::http::set_header "X-Nonce" "${NONCE}"
ab::http::set_header "X-Signature" "${SIG}"
ab::http::set_header "Content-Type" "application/json"

# Production call (requires network):
# RESPONSE="$(ab::http::post "https://api.example.com/v1/users" "${BODY}")"
# ab::log::info "Response: ${RESPONSE}"
# ab::http::reset   # clear the per-module headers for the next request

# Sanity proof that runs anywhere — the exact string the server recomputes:
printf 'signature: %s (64 hex)\n' "${SIG}"
[[ "${#SIG}" == 64 ]] && echo "signature block OK"
```

## Production Example: Encrypted Secret at Rest

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto

SECRET="my-api-key-12345"   # in production: "$(cat ~/.ssh/id_rsa)"
MASTER_PASS="${MASTER_PASS:-demo-passphrase}"

# write
CT="$(ab::crypto::encrypt_aes "${SECRET}" "${MASTER_PASS}")"
printf '%s' "${CT}" > /tmp/ab_secret.enc

# read (fails clean with exit 1 + empty output on a wrong passphrase)
PT="$(ab::crypto::decrypt_aes "$(cat /tmp/ab_secret.enc)" "${MASTER_PASS}")" || {
  echo "decryption failed"; exit 1;
}
[[ "${PT}" == "${SECRET}" ]] && echo "round-trip OK: secret decrypted correctly"
```

---

## Error model

| Error | Raised by | Meaning |
| --- | --- | --- |
| `ERR_UNSUPPORTED` | `sha1`, `md5`, `sha512`, `hmac_sha256` | no backend binary exists for the digest |
| `ERR_FILE_NOT_FOUND` | `hash_file` | PATH does not exist (or is not a regular file) |
| `ERR_CMD_NOT_FOUND` | `encrypt_aes`, `decrypt_aes` (openssl), `pbkdf2`, `bcrypt_*` (python3) | mandatory interpreter/binary missing |
| `ERR_INVALID_ARGS` | `pbkdf2` | ITERATIONS is not a positive integer |

All error paths are `set -e`-safe: they `ab::error::throw` a named code and
`return 1`, so `func || handle` works in hardened callers.

---

## Security notes (read before shipping)

1. **`random_string` is not cryptographic** (bash `$RANDOM`) — tokens, keys
   and passwords come from `random_hex` / `random_bytes`.
2. **`md5` and `sha1` are for non-adversarial uses only** (cache keys,
   dedup). Signatures and integrity use `sha256` / `hmac_sha256`.
3. **`jwt_decode` never verifies anything** — inspection only.
4. **`bcrypt_verify` without the python bcrypt lib always exits 1** — verify
   fallback hashes with the manual recipe above, or install `bcrypt`.
5. **AES passphrases stay in process arguments** (`-pass pass:…`) — visible
   in `/proc` to same-user processes. For high-value secrets use a real
   secret manager; this module is for at-rest convenience encryption.
6. **Recompute-and-compare is the only HMAC verification** — there is no
   `verify_hmac`, by design.

---

## See Also

- [uuid page](uuid.md) — how `ab::crypto::uuid` is validated with `ab::validate::is_uuid`
- [validate module](validate.md) — `ab::validate::is_uuid`, `is_hex` and friends
- [store_advanced module](store_advanced.md) — persist baselines/keys (`ab::store::get/set`)
- [log module](log.md) — the real logging API used in the examples
- [Arabic twin](crypto.ar.md) — الترجمة العربية الكاملة لهذه الصفحة
