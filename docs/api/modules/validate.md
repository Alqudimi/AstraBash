# validate — Input Validation

The `validate` module provides declarative, composable validators for common data types, formats, ranges, and custom rules.

```bash
ab::import validate
```

---

## Type Validators

### `ab::validate::is_integer STRING`

Exit 0 if string is an integer (positive, negative, or zero).

```bash
ab::validate::is_integer "42"      # → exit 0
ab::validate::is_integer "-7"      # → exit 0
ab::validate::is_integer "3.14"    # → exit 1
ab::validate::is_integer "abc"     # → exit 1
```

### `ab::validate::is_float STRING`

Exit 0 if string is a floating-point number.

```bash
ab::validate::is_float "3.14"    # → exit 0
ab::validate::is_float "42"      # → exit 0 (integers are floats too)
```

### `ab::validate::is_bool STRING`

Exit 0 if string is a boolean: `true`, `false`, `1`, `0`, `yes`, `no`.

```bash
ab::validate::is_bool "true"    # → exit 0
ab::validate::is_bool "false"   # → exit 0
ab::validate::is_bool "yes"     # → exit 0
ab::validate::is_bool "maybe"   # → exit 1
```

### `ab::validate::is_alpha STRING`

Exit 0 if string contains only letters (a-z, A-Z).

```bash
ab::validate::is_alpha "hello"   # → exit 0
ab::validate::is_alpha "hello1"  # → exit 1
```

### `ab::validate::is_alphanumeric STRING`

Exit 0 if string contains only letters and digits.

```bash
ab::validate::is_alphanumeric "hello123"   # → exit 0
ab::validate::is_alphanumeric "hello-123"  # → exit 1
```

### `ab::validate::is_empty STRING`

Exit 0 if string is empty or whitespace only.

### `ab::validate::is_not_empty STRING`

Exit 0 if string is non-empty (after trimming).

---

## Range & Length

### `ab::validate::min_length STRING N`

Exit 0 if string length >= N.

```bash
ab::validate::min_length "${PASSWORD}" 8 || \
  ab::log::error "Password must be at least 8 characters"
```

### `ab::validate::max_length STRING N`

Exit 0 if string length <= N.

```bash
ab::validate::max_length "${USERNAME}" 32
```

### `ab::validate::length_between STRING MIN MAX`

Exit 0 if string length is in range [MIN, MAX].

```bash
ab::validate::length_between "${NAME}" 2 64
```

### `ab::validate::min_value NUMBER MIN`

Exit 0 if NUMBER >= MIN.

```bash
ab::validate::min_value "${PORT}" 1024
```

### `ab::validate::max_value NUMBER MAX`

Exit 0 if NUMBER <= MAX.

```bash
ab::validate::max_value "${PORT}" 65535
```

### `ab::validate::between_values NUMBER MIN MAX`

Exit 0 if MIN <= NUMBER <= MAX.

```bash
ab::validate::between_values "${PORT}" 1 65535 || \
  ab::log::fatal "Invalid port: ${PORT}"
```

---

## Format Validators

### `ab::validate::email STRING`

Exit 0 if valid email address.

```bash
ab::validate::email "user@example.com"   # → exit 0
ab::validate::email "not-an-email"       # → exit 1
```

### `ab::validate::url STRING`

Exit 0 if valid HTTP/HTTPS URL.

```bash
ab::validate::url "https://example.com"           # → exit 0
ab::validate::url "https://api.example.com/v1"    # → exit 0
ab::validate::url "not-a-url"                     # → exit 1
```

### `ab::validate::ip STRING`

Exit 0 if valid IPv4 or IPv6 address.

```bash
ab::validate::ip "192.168.1.1"    # → exit 0
ab::validate::ip "::1"            # → exit 0
```

### `ab::validate::ipv4 STRING`

Exit 0 if valid IPv4 address.

### `ab::validate::ipv6 STRING`

Exit 0 if valid IPv6 address.

### `ab::validate::cidr STRING`

Exit 0 if valid CIDR block.

```bash
ab::validate::cidr "10.0.0.0/8"     # → exit 0
ab::validate::cidr "not-a-cidr"     # → exit 1
```

### `ab::validate::hostname STRING`

Exit 0 if valid hostname (RFC 1123).

```bash
ab::validate::hostname "my-server.example.com"   # → exit 0
```

### `ab::validate::port STRING`

Exit 0 if valid TCP/UDP port number (1–65535).

```bash
ab::validate::port "8080"    # → exit 0
ab::validate::port "99999"   # → exit 1
```

### `ab::validate::semver STRING`

Exit 0 if valid semantic version.

```bash
ab::validate::semver "2.3.0"      # → exit 0
ab::validate::semver "v2.3.0-rc"  # → exit 0
```

### `ab::validate::date STRING [FORMAT]`

Exit 0 if valid date string.

```bash
ab::validate::date "2026-05-31"           # → exit 0
ab::validate::date "31/05/2026" "%d/%m/%Y" # → exit 0
```

### `ab::validate::json STRING`

Exit 0 if valid JSON.

```bash
ab::validate::json '{"key":"value"}'   # → exit 0
ab::validate::json 'not json'          # → exit 1
```

### `ab::validate::uuid STRING`

Exit 0 if valid UUID (v1–v5).

```bash
ab::validate::uuid "550e8400-e29b-41d4-a716-446655440000"   # → exit 0
```

### `ab::validate::sha256 STRING`

Exit 0 if valid SHA-256 hex string (64 chars).

```bash
ab::validate::sha256 "${CHECKSUM}"
```

### `ab::validate::base64 STRING`

Exit 0 if valid Base64-encoded string.

---

## File System Validators

### `ab::validate::file_exists PATH`

Exit 0 if file exists.

```bash
ab::validate::file_exists "${CONFIG_FILE}" || \
  ab::log::fatal "Config not found: ${CONFIG_FILE}"
```

### `ab::validate::dir_exists PATH`

Exit 0 if directory exists.

### `ab::validate::is_readable PATH`

Exit 0 if file is readable.

### `ab::validate::is_writable PATH`

Exit 0 if file/directory is writable.

### `ab::validate::is_executable PATH`

Exit 0 if file is executable.

### `ab::validate::file_extension PATH EXTENSION`

Exit 0 if file has the given extension.

```bash
ab::validate::file_extension "${INPUT}" ".csv" || \
  ab::log::fatal "Expected CSV file"
```

---

## Regex Validators

### `ab::validate::matches STRING REGEX`

Exit 0 if string fully matches the ERE regex.

```bash
ab::validate::matches "${USERNAME}" '^[a-z][a-z0-9_-]{2,31}$'
ab::validate::matches "${ZIPCODE}"  '^[0-9]{5}(-[0-9]{4})?$'
```

### `ab::validate::not_matches STRING REGEX`

Exit 0 if string does NOT match.

```bash
ab::validate::not_matches "${INPUT}" '[<>"'"'"';&]'   # no dangerous chars
```

### `ab::validate::contains_regex STRING REGEX`

Exit 0 if string contains a match (partial match).

---

## Compound Validation

### `ab::validate::all VALIDATORS...`

Exit 0 if ALL validators pass. Each validator is `"function arg"`.

```bash
ab::validate::all \
  "ab::validate::is_not_empty ${USERNAME}" \
  "ab::validate::min_length ${USERNAME} 3" \
  "ab::validate::max_length ${USERNAME} 32" \
  "ab::validate::matches ${USERNAME} ^[a-z0-9_]+$"
```

### `ab::validate::any VALIDATORS...`

Exit 0 if ANY validator passes.

### `ab::validate::none VALIDATORS...`

Exit 0 if NO validator passes.

---

## Validation Context (Structured Errors)

```bash
# Start a validation context
ab::validate::begin

# Add validations with field names
ab::validate::field "username" "is_not_empty"         "${USERNAME}"
ab::validate::field "username" "min_length 3"         "${USERNAME}"
ab::validate::field "username" "matches ^[a-z0-9_]+$" "${USERNAME}"
ab::validate::field "email"    "email"                 "${EMAIL}"
ab::validate::field "port"     "port"                  "${PORT}"

# Check results
if ! ab::validate::ok; then
  ab::validate::errors | while IFS=':' read -r field msg; do
    ab::log::error "  ${field}: ${msg}"
  done
  exit 1
fi
```

**Output on failure:**
```
  username: must be at least 3 characters
  email: invalid email address
```

---

## Production Example: User Input Validation

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import validate log cli

ab::cli::name "create-user"
ab::cli::option "--username" "Username" "NAME"
ab::cli::option "--email"    "Email"    "EMAIL"
ab::cli::option "--port"     "App port" "PORT"
ab::cli::parse "$@"

USERNAME="$(ab::cli::get "--username")"
EMAIL="$(ab::cli::get "--email")"
PORT="$(ab::cli::get_or_default "--port" "8080")"

ab::validate::begin

ab::validate::field "username" "is_not_empty"         "${USERNAME}"
ab::validate::field "username" "min_length 3"         "${USERNAME}"
ab::validate::field "username" "max_length 32"        "${USERNAME}"
ab::validate::field "username" "matches ^[a-z][a-z0-9_-]*$" "${USERNAME}"
ab::validate::field "email"    "email"                 "${EMAIL}"
ab::validate::field "port"     "port"                  "${PORT}"

if ! ab::validate::ok; then
  ab::log::error "Validation failed:"
  ab::validate::errors | while IFS=':' read -r field msg; do
    ab::log::error "  ${field}: ${msg}"
  done
  exit 1
fi

ab::log::success "Validation passed — creating user ${USERNAME}"
```

---

## See Also

- [assert module](assert.md) — test assertions
- [schema module](schema.md) — JSON schema validation
- [cli module](cli.md) — argument parsing (validates types automatically)
