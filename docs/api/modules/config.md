# config — Configuration Management

The `config` module provides a hierarchical configuration system with support for multiple sources (files, environment variables, defaults), type coercion, validation, and dot-notation access.

```bash
ab::import config
```

---

## Overview

Configuration is loaded from multiple sources in priority order:

```
1. Explicit overrides (ab::config::set)
2. Environment variables (AB_<SECTION>_<KEY>)
3. Config files (JSON, INI, dotenv)
4. Default values
```

Higher-priority sources override lower-priority ones.

---

## Loading Configuration

### `ab::config::load_file PATH [SECTION]`

Load configuration from a file. Supported formats: `.json`, `.ini`, `.env`, `.conf`.

```bash
# Load from JSON
ab::config::load_file /etc/myapp/config.json

# Load into a named section
ab::config::load_file /etc/myapp/db.json "database"
ab::config::load_file /etc/myapp/app.env "app"
```

### `ab::config::load_env [PREFIX]`

Load environment variables as configuration. Default prefix: none.

```bash
# Load all AB_* env vars
ab::config::load_env "AB"

# Load APP_* env vars into "app" section
ab::config::load_env "APP"
```

### `ab::config::load_defaults DEFAULTS_FILE`

Load default values (lowest priority).

```bash
ab::config::load_defaults /etc/myapp/defaults.conf
```

---

## Getting Values

### `ab::config::get KEY [DEFAULT]`

Get a configuration value. Supports dot notation for nested keys.

```bash
PORT="$(ab::config::get "server.port" "8080")"
DB_HOST="$(ab::config::get "database.host" "localhost")"
DEBUG="$(ab::config::get "debug" "false")"
LOG_LEVEL="$(ab::config::get "logging.level" "info")"
```

### `ab::config::get_int KEY [DEFAULT]`

Get a value as integer (fails if not numeric).

```bash
MAX_CONN="$(ab::config::get_int "database.max_connections" "10")"
```

### `ab::config::get_bool KEY [DEFAULT]`

Get a value as boolean. Returns `true` or `false`.

```bash
if [[ "$(ab::config::get_bool "features.beta")" == "true" ]]; then
  enable_beta_features
fi
```

### `ab::config::get_list KEY [SEPARATOR]`

Get a value as a list (newline-separated output). Default separator: `,`.

```bash
while IFS= read -r server; do
  ping_server "${server}"
done < <(ab::config::get_list "servers.list")
```

### `ab::config::get_required KEY [MESSAGE]`

Get a required value — fatal error if not set.

```bash
API_KEY="$(ab::config::get_required "api.key" "Set api.key in /etc/myapp/config.json")"
SECRET="$(ab::config::get_required "app.secret")"
```

---

## Setting Values

### `ab::config::set KEY VALUE`

Set a configuration value (highest priority — overrides everything).

```bash
ab::config::set "debug" "true"
ab::config::set "server.port" "9090"
```

### `ab::config::set_default KEY VALUE`

Set a default value (lowest priority).

```bash
ab::config::set_default "server.port" "8080"
ab::config::set_default "log.level"   "info"
ab::config::set_default "timeout"     "30"
```

---

## Testing Values

### `ab::config::has KEY`

Exit 0 if key is set (from any source).

```bash
ab::config::has "database.password" || ab::log::fatal "No database password configured"
```

### `ab::config::is_set KEY`

Exit 0 if key was explicitly set (not a default).

### `ab::config::is_default KEY`

Exit 0 if key is only set to its default value.

---

## Validation

### `ab::config::validate SCHEMA_FILE`

Validate the loaded configuration against a JSON Schema.

```bash
ab::config::validate /etc/myapp/config.schema.json || \
  ab::log::fatal "Configuration validation failed"
```

### `ab::config::require_keys KEY [KEY...]`

Fatal error if any of the listed keys are not set.

```bash
ab::config::require_keys \
  "database.host" \
  "database.port" \
  "database.name" \
  "api.key"
```

---

## Sections

### `ab::config::section NAME`

Get all keys in a section as `KEY=VALUE` pairs.

```bash
while IFS='=' read -r key value; do
  ab::log::info "  ${key} = ${value}"
done < <(ab::config::section "database")
```

### `ab::config::keys [SECTION]`

List all configuration keys.

```bash
ab::config::keys          # all keys
ab::config::keys database # keys in "database" section
```

---

## Dumping & Debugging

### `ab::config::dump [FORMAT]`

Print all configuration. Format: `pretty` (default), `json`, `env`.

```bash
ab::config::dump
ab::config::dump json
ab::config::dump env
```

### `ab::config::diff`

Show which values differ from defaults.

---

## Config File Formats

### JSON

```json
{
  "server": {
    "host": "0.0.0.0",
    "port": 8080
  },
  "database": {
    "host": "db.internal",
    "port": 5432,
    "name": "myapp"
  },
  "features": {
    "beta": false
  }
}
```

### INI / .conf

```ini
[server]
host = 0.0.0.0
port = 8080

[database]
host = db.internal
port = 5432
name = myapp
```

### dotenv

```bash
SERVER_HOST=0.0.0.0
SERVER_PORT=8080
DATABASE_HOST=db.internal
DATABASE_PORT=5432
DATABASE_NAME=myapp
```

---

## Production Example: Application Bootstrap

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import config log

# Load configuration in priority order
ab::config::set_default "server.port"             "8080"
ab::config::set_default "server.host"             "0.0.0.0"
ab::config::set_default "log.level"               "info"
ab::config::set_default "database.max_connections" "10"
ab::config::set_default "features.beta"           "false"

# Load config files
[[ -f /etc/myapp/config.json ]] && \
  ab::config::load_file /etc/myapp/config.json

[[ -f "${HOME}/.config/myapp/config.json" ]] && \
  ab::config::load_file "${HOME}/.config/myapp/config.json"

# Load environment overrides
ab::config::load_env "MYAPP"

# Validate required settings
ab::config::require_keys \
  "database.host" \
  "database.name"

# Apply to runtime
PORT="$(ab::config::get "server.port")"
HOST="$(ab::config::get "server.host")"
LOG_LEVEL="$(ab::config::get "log.level")"

ab::log::set_level "${LOG_LEVEL}"
ab::log::info "Starting server on ${HOST}:${PORT}"
ab::log::info "Database: $(ab::config::get "database.host"):$(ab::config::get "database.port")"

ab::config::dump
```

---

## See Also

- [dotenv module](dotenv.md) — `.env` file loading
- [ini module](ini.md) — INI file parsing
- [env module](env.md) — environment variable management
- [validate module](validate.md) — value validation
