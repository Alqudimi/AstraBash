# ini — INI File Parser

The `ini` module provides reading, writing, and manipulation of INI configuration files.

```bash
ab::import ini
```

---

## Reading

### `ab::ini::get FILE SECTION KEY [DEFAULT]`

Get a value from an INI file.

```bash
# config.ini:
# [database]
# host = postgres.internal
# port = 5432
# name = myapp

HOST="$(ab::ini::get config.ini database host)"
PORT="$(ab::ini::get config.ini database port 5432)"
SSL="$(ab::ini::get config.ini database ssl false)"   # DEFAULT if key missing
```

### `ab::ini::get_section FILE SECTION`

Print all key=value pairs in a section.

```bash
ab::ini::get_section config.ini database
# → host=postgres.internal
# → port=5432
# → name=myapp
```

### `ab::ini::sections FILE`

List all section names.

```bash
ab::ini::sections config.ini
# → database
# → cache
# → app
```

### `ab::ini::keys FILE SECTION`

List all keys in a section.

```bash
ab::ini::keys config.ini database
# → host
# → port
# → name
```

### `ab::ini::has FILE SECTION [KEY]`

Exit 0 if section (and optionally key) exists.

```bash
ab::ini::has config.ini database     && echo "section exists"
ab::ini::has config.ini database ssl && echo "ssl key exists"
```

---

## Writing

### `ab::ini::set FILE SECTION KEY VALUE`

Set a value (creates section/key if missing).

```bash
ab::ini::set config.ini database host "newhost.internal"
ab::ini::set config.ini newSection newKey "newValue"
```

### `ab::ini::delete_key FILE SECTION KEY`

Delete a key.

```bash
ab::ini::delete_key config.ini database ssl
```

### `ab::ini::delete_section FILE SECTION`

Delete an entire section.

```bash
ab::ini::delete_section config.ini debug
```

---

## Loading into Variables

### `ab::ini::load FILE [PREFIX]`

Load all values as variables `PREFIX_SECTION_KEY=value`.

```bash
ab::ini::load config.ini "CFG"

echo "${CFG_DATABASE_HOST}"  # → postgres.internal
echo "${CFG_DATABASE_PORT}"  # → 5432
echo "${CFG_APP_NAME}"       # → myapp
```

### `ab::ini::load_section FILE SECTION [PREFIX]`

Load a single section.

```bash
ab::ini::load_section config.ini database "DB"

echo "${DB_HOST}"  # → postgres.internal
echo "${DB_PORT}"  # → 5432
```

---

## Creating INI Files

### `ab::ini::create FILE`

Create an empty INI file (or clear an existing one).

```bash
ab::ini::create /tmp/config.ini
ab::ini::set /tmp/config.ini app name "MyApp"
ab::ini::set /tmp/config.ini app version "1.0.0"
ab::ini::set /tmp/config.ini db host "localhost"
```

### `ab::ini::merge FILE_A FILE_B OUTPUT`

Merge two INI files (B overwrites A on key conflicts).

```bash
ab::ini::merge defaults.ini local.ini merged.ini
```

---

## Format Support

The parser handles common INI variations:

| Feature | Supported |
|---|---|
| `[Section]` headers | ✅ |
| `key = value` with spaces | ✅ |
| `key=value` without spaces | ✅ |
| `; comment` lines | ✅ |
| `# comment` lines | ✅ |
| Inline comments | ✅ (stripped) |
| Multi-line values | ✅ (via `\` continuation) |
| Quoted values `"val"` | ✅ (quotes stripped) |
| Empty values `key =` | ✅ |
| Global section (before first `[...]`) | ✅ |

---

## Production Example

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import ini log validate

CONFIG_FILE="${HOME}/.config/myapp/settings.ini"

# Create defaults if not present
if ! ab::file::exists "${CONFIG_FILE}"; then
  ab::ini::create "${CONFIG_FILE}"
  ab::ini::set "${CONFIG_FILE}" server host "0.0.0.0"
  ab::ini::set "${CONFIG_FILE}" server port "8080"
  ab::ini::set "${CONFIG_FILE}" logging level "info"
  ab::log::info "Created default config: ${CONFIG_FILE}"
fi

# Load config
ab::ini::load "${CONFIG_FILE}" "CFG"

# Validate
ab::validate::is_integer "${CFG_SERVER_PORT}" || \
  ab::log::fatal "Invalid port: ${CFG_SERVER_PORT}"

ab::validate::one_of "${CFG_LOGGING_LEVEL}" "debug" "info" "warn" "error" || \
  ab::log::fatal "Invalid log level: ${CFG_LOGGING_LEVEL}"

ab::log::info "Server: ${CFG_SERVER_HOST}:${CFG_SERVER_PORT}"
ab::log::info "Log level: ${CFG_LOGGING_LEVEL}"
```

---

## See Also

- [config module](config.md) — YAML/TOML/JSON config (superset of ini)
- [env module](env.md) — `.env` file loading
- [dotenv module](dotenv.md) — dedicated `.env` parser
