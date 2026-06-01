# dotenv — `.env` File Loader

The `dotenv` module loads `.env` files into the shell environment, with variable substitution, comment handling, and export control.

```bash
ab::import dotenv
```

---

## Loading

### `ab::dotenv::load [FILE]`

Load a `.env` file and export all variables. Default file: `.env` in current directory.

```bash
ab::dotenv::load          # → loads .env
ab::dotenv::load .env.production
ab::dotenv::load /etc/myapp/environment
```

### `ab::dotenv::load_into FILE VAR_PREFIX`

Load file but prefix all variables.

```bash
ab::dotenv::load_into .env.production "PROD_"
echo "${PROD_DATABASE_URL}"
echo "${PROD_API_KEY}"
```

### `ab::dotenv::load_strict FILE`

Load file; exit with error if file is missing.

```bash
ab::dotenv::load_strict /etc/myapp/required.env || \
  ab::log::fatal "Required env file missing"
```

### `ab::dotenv::load_if_exists [FILE]`

Load only if file exists (no error if missing).

```bash
ab::dotenv::load_if_exists .env.local   # override with local settings
```

---

## Syntax Support

The parser supports standard `.env` syntax:

```bash
# Comment lines are ignored
; This is also a comment

# Simple assignments
NAME=Alice
PORT=8080

# Quoted values (quotes are stripped)
DATABASE_URL="postgres://user:pass@host/db"
SECRET='my secret value'

# Values with spaces need quotes
DESCRIPTION="This is a multi-word value"

# Variable substitution
REDIS_URL="redis://${REDIS_HOST}:6379"
LOG_FILE="/var/log/${APP_NAME}.log"

# Export without value (passthrough from environment)
INHERITED_VAR

# Blank lines are ignored

# Multiline values (use quotes)
PRIVATE_KEY="-----BEGIN RSA PRIVATE KEY-----
MIIEowIBAAKCAQEA...
-----END RSA PRIVATE KEY-----"
```

---

## Reading Without Loading

### `ab::dotenv::get FILE KEY [DEFAULT]`

Read a value from `.env` without exporting.

```bash
DB_URL="$(ab::dotenv::get .env DATABASE_URL "postgres://localhost/dev")"
```

### `ab::dotenv::list FILE`

Print all `KEY=VALUE` pairs from a `.env` file.

```bash
ab::dotenv::list .env.production
# → DATABASE_URL=postgres://...
# → API_KEY=abc123
# → PORT=8080
```

### `ab::dotenv::keys FILE`

List only the keys.

```bash
ab::dotenv::keys .env
# → DATABASE_URL
# → API_KEY
# → PORT
```

---

## Merging

### `ab::dotenv::merge FILE_A FILE_B OUTPUT`

Merge two `.env` files. FILE_B values override FILE_A.

```bash
ab::dotenv::merge .env.defaults .env.local .env.merged
```

---

## Validation

### `ab::dotenv::validate FILE REQUIRED_KEYS...`

Exit non-zero if any required key is missing from FILE.

```bash
ab::dotenv::validate .env DATABASE_URL API_KEY PORT || \
  ab::log::fatal "Missing required environment variables"
```

---

## Multi-Environment Pattern

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import dotenv log validate

APP_ENV="${APP_ENV:-development}"

# Load base config
ab::dotenv::load_if_exists ".env"

# Load environment-specific overrides
ab::dotenv::load_if_exists ".env.${APP_ENV}"

# Load local overrides (never committed to git)
ab::dotenv::load_if_exists ".env.local"

# Validate required variables are set
REQUIRED=(DATABASE_URL API_KEY SECRET_KEY)
for var in "${REQUIRED[@]}"; do
  [[ -n "${!var:-}" ]] || ab::log::fatal "Required variable not set: ${var}"
done

ab::log::info "Environment: ${APP_ENV}"
ab::log::info "Database: ${DATABASE_URL%%@*}@..." # log without credentials
```

---

## See Also

- [env module](env.md) — environment variable access and management
- [config module](config.md) — structured config files (YAML/TOML/JSON)
- [ini module](ini.md) — INI file configuration
