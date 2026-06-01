# Security Guide

Best practices for writing secure shell scripts with AstraBash.

---

## Secrets Management

### Never Store Secrets in Scripts

```bash
# ❌ NEVER — commits expose secrets in git history
DB_PASSWORD="supersecret123"
API_KEY="sk-abc123def456"

# ✅ Load from environment
DB_PASSWORD="${DB_PASSWORD:?ERROR: DB_PASSWORD not set}"
API_KEY="${API_KEY:?ERROR: API_KEY not set}"

# ✅ Load from .env file (never commit .env)
ab::dotenv::load .env
```

### Require Secrets Explicitly

```bash
source astrabash.sh
ab::import env log

# Fail fast if any required secret is missing
REQUIRED=(DB_PASSWORD API_KEY DEPLOY_TOKEN)
for secret in "${REQUIRED[@]}"; do
  ab::env::require "${secret}" || \
    ab::log::fatal "Required secret not set: ${secret}"
done
```

### Avoid Logging Secrets

```bash
# ❌ NEVER log secrets
ab::log::info "Connecting: postgres://${DB_USER}:${DB_PASSWORD}@${DB_HOST}"
ab::log::debug "API Key: ${API_KEY}"

# ✅ Log sanitized connection info
ab::log::info "Connecting to DB: ${DB_USER}@${DB_HOST}/${DB_NAME}"

# ✅ Mask in outputs
MASKED_KEY="${API_KEY:0:8}...${API_KEY: -4}"
ab::log::info "Using API key: ${MASKED_KEY}"
```

---

## Input Validation

### Validate All External Input

```bash
ab::import validate log

# Always validate user input and external data
process_user_input() {
  local input="$1"

  # Reject empty
  ab::validate::not_empty "${input}" || ab::log::fatal "Input cannot be empty"

  # Reject dangerous characters
  if echo "${input}" | grep -qP '[;&|`$<>]'; then
    ab::log::fatal "Input contains dangerous characters"
  fi

  # Length limits
  ab::validate::max_length "${input}" 256 || \
    ab::log::fatal "Input too long (max 256 chars)"

  # Type-specific validation
  ab::validate::alphanumeric "${input}" || \
    ab::log::fatal "Input must be alphanumeric"
}
```

### Parameterize Commands

```bash
# ❌ Shell injection vulnerability
run_query() {
  mysql -e "SELECT * FROM users WHERE name = '${USER_INPUT}'"
}

# ✅ Use parameterized queries or escape properly
run_query() {
  local user_input="$1"
  # Use --execute with proper quoting or use prepared statements via application
  local escaped
  escaped="$(ab::str::replace_all "${user_input}" "'" "''")"
  mysql -e "SELECT * FROM users WHERE name = '${escaped}'"
}

# ✅ Even better: use the application layer for database queries
```

### Safe File Paths

```bash
# ❌ Path traversal vulnerability
serve_file() {
  cat "/var/www/files/${USER_FILENAME}"
}

# ✅ Validate and canonicalize paths
serve_file() {
  local filename="$1"
  local safe_dir="/var/www/files"

  # Reject any path component that looks like traversal
  if echo "${filename}" | grep -qE '\.\.|\x00|[/\\]'; then
    ab::log::fatal "Invalid filename: ${filename}"
  fi

  local full_path="${safe_dir}/${filename}"

  # Verify final path is inside safe dir
  local canonical
  canonical="$(realpath -m "${full_path}")"
  if [[ "${canonical}" != "${safe_dir}/"* ]]; then
    ab::log::fatal "Path traversal detected: ${filename}"
  fi

  [[ -f "${canonical}" ]] || ab::log::fatal "File not found: ${filename}"
  cat "${canonical}"
}
```

---

## Cryptographic Operations

### Use the crypto Module

```bash
ab::import crypto

# ✅ Generate tokens securely (not with $RANDOM)
TOKEN="$(ab::crypto::random_hex 32)"
SESSION_ID="$(ab::crypto::random_alphanumeric 24)"

# ✅ Hash passwords (use bcrypt/argon2 via openssl)
SALT="$(ab::crypto::random_hex 16)"
HASH="$(ab::crypto::pbkdf2 "${PASSWORD}" "${SALT}" 100000)"
STORED="${SALT}:${HASH}"

# ✅ Verify HMACs (timing-safe)
ab::crypto::verify_hmac "${SECRET}" "${PAYLOAD}" "${SIGNATURE}" || \
  ab::log::fatal "Invalid signature"
```

### Checksum Verification

```bash
# Always verify downloaded files
download_and_verify() {
  local url="$1" expected_sha256="$2" output_file="$3"

  ab::http::download "${url}" "${output_file}"

  ab::crypto::verify_file "${output_file}" "${expected_sha256}" sha256 || {
    rm -f "${output_file}"
    ab::log::fatal "Checksum mismatch — file may be corrupted or tampered"
  }

  ab::log::success "Checksum verified: $(basename "${output_file}")"
}
```

---

## File Permissions

### Set Restrictive Permissions

```bash
# Config files with secrets: owner read-only
install -m 600 config.ini "/etc/myapp/config.ini"

# Executable scripts: owner rwx, group/other rx
install -m 755 my_script.sh /usr/local/bin/

# Log files: owner rw, group r, no world access
install -m 640 /dev/null "/var/log/myapp.log"

# Private key files: owner read-only
install -m 400 private_key /etc/myapp/private_key

# Check permissions programmatically
ab::file::check_permissions "/etc/myapp/config.ini" 600 || \
  ab::log::fatal "Config file has wrong permissions"
```

### Avoid World-Readable Secrets

```bash
# ❌ Dangerous — any user can read
echo "API_KEY=${API_KEY}" > /tmp/config

# ✅ Restricted temp files
TMPFILE="$(mktemp)"
chmod 600 "${TMPFILE}"
echo "API_KEY=${API_KEY}" > "${TMPFILE}"
trap 'shred -u "${TMPFILE}" 2>/dev/null || rm -f "${TMPFILE}"' EXIT
```

---

## Process Security

### Principle of Least Privilege

```bash
# Run as non-root when possible
if [[ "$(id -u)" == "0" ]]; then
  ab::log::warn "Running as root — dropping privileges"
  exec su -s /bin/bash -c "$0 $*" "_service_user"
fi

# Use sudo only for specific commands
do_privileged_operation() {
  sudo -n -- systemctl restart myapp 2>/dev/null || {
    ab::log::fatal "Cannot restart myapp — sudo permission required"
  }
}
```

### Safe Temporary Files

```bash
# ✅ Safe temp file creation
TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "${TMPDIR_WORK}"' EXIT

TMPFILE="${TMPDIR_WORK}/work.tmp"
```

---

## Network Security

### Always Verify TLS

```bash
# ✅ Default: verify certificates
ab::http::get "https://api.example.com/data"

# ⚠️ Only disable in controlled test environments, never in production
# AB_HTTP_VERIFY_SSL=0 only for self-signed certs in internal test networks
```

### Validate Redirect Targets

```bash
# When following redirects, validate the final URL
ab::http::get "https://api.example.com/redirect" \
  --max-redirects 3 \
  --verify-redirect-domain "*.example.com"
```

---

## Script Hardening Checklist

Before deploying a shell script to production:

- [ ] `set -euo pipefail` at the top
- [ ] All secrets loaded from environment, not hardcoded
- [ ] All external input validated and sanitized
- [ ] Temp files created with `mktemp` and cleaned up with `trap`
- [ ] File permissions set restrictively
- [ ] No logging of secret values
- [ ] All downloads verified with checksums
- [ ] Script runs with minimal required privileges
- [ ] `shellcheck` passes with no warnings
- [ ] Reviewed for path traversal vulnerabilities

---

## Reporting Security Issues

To report a security vulnerability in AstraBash:

1. **Do NOT open a public GitHub issue**
2. **Email:** See [SECURITY.md](../../SECURITY.md) for the security contact
3. **Include:** Description, reproduction steps, affected versions, impact assessment
4. **Expected response:** Acknowledgment within 48 hours

We follow responsible disclosure — we will coordinate a fix and release before public disclosure.

---

## See Also

- [SECURITY.md](../../SECURITY.md) — official security policy
- [crypto module](../docs/api/modules/crypto.md) — cryptographic functions
- [validate module](../docs/api/modules/validate.md) — input validation
- [env module](../docs/api/modules/env.md) — environment variable management
