# dotenv — `.env` File Loader

The `dotenv` module loads `.env` files into the shell environment and reads
individual keys, with quote handling, comment stripping, and export control.

```bash
ab::import dotenv
```

**Accuracy note (2.3.8):** every function and example on this page was
executed against AstraBash 2.3.8 before publishing. This page previously
documented five functions that do not exist (`load_into`, `load_strict`,
`load_if_exists`, `keys`, `merge`) and a syntax section that promised
variable interpolation, `;` comments, value-less passthrough, and multiline
values — none of which the parser implements. All removed.

---

## Loading

### `ab::dotenv::load [FILE]`

Parse FILE and **export every valid key** into the current shell. Default
file: `.env` in the current directory. Keys that are invalid shell
identifiers (e.g. `SOME-KEY`) are warned and **skipped** since 2.3.8
instead of aborting under `set -e`.

```bash
ab::dotenv::load             # loads ./.env
ab::dotenv::load .env.production
ab::dotenv::load /etc/myapp/environment
```

Returns 1 with a warning when the file does not exist.

### `ab::dotenv::export_all FILE`

Alias for `ab::dotenv::load` (explicit name).

---

## Reading

### `ab::dotenv::get FILE KEY [DEFAULT]`

Read a single value without exporting anything. Prints DEFAULT when the
file or key is missing (and returns 1 when no DEFAULT was given). Safe
under `set -euo pipefail`.

```bash
DB_URL="$(ab::dotenv::get .env DATABASE_URL "postgres://localhost/dev")"
```

### `ab::dotenv::has FILE KEY`

Exit 0 if KEY exists in FILE.

```bash
ab::dotenv::has .env DATABASE_URL && echo "configured"
```

### `ab::dotenv::list FILE`

Print every `KEY=VALUE` line (comments and blank lines removed, one per
line). Returns 1 when the file is missing.

### `ab::dotenv::read FILE`

Parse FILE into an internal associative array (namespace derived from the
file name) without exporting. Mostly useful to other module functions;
prefer `get`/`load` in scripts. Returns 1 when the file is missing.

---

## Writing

### `ab::dotenv::set FILE KEY VALUE`

Add or update one key in FILE (creates the file if needed). Writes through
a per-process temp file and `mv` — since 2.3.8 an unwritable target
directory produces a clear error and rc=1 instead of aborting under
`set -e`.

```bash
ab::dotenv::set .env PORT "8080"
```

### `ab::dotenv::unset FILE KEY`

Remove KEY from FILE (no-op rc 0 when the file is missing).

```bash
ab::dotenv::unset .env DEBUG
```

---

## Converting & Comparing

### `ab::dotenv::to_json FILE`

Output all variables as a flat JSON object.

```bash
ab::dotenv::to_json .env
# {
#   "NAME": "Alice",
#   "DATABASE_URL": "postgres://u:p@h/db"
# }
```

### `ab::dotenv::diff FILE_A FILE_B`

Show keys whose values differ between two files (`- old` / `+ new` lines,
plus `+ key=value` for keys only present in FILE_B). Since 2.3.8 a missing
input file is a clean rc=1 error instead of an abort.

```bash
ab::dotenv::diff .env.defaults .env.local
```

### `ab::dotenv::template FILE TEMPLATE_STRING`

Substitute `${KEY}` and `$KEY` placeholders in TEMPLATE_STRING with values
from FILE. Placeholders without a matching key are left untouched.

```bash
ab::dotenv::template .env "connect to ${DB_HOST}:${DB_PORT}"
```

---

## Validation

### `ab::dotenv::validate FILE REQUIRED_KEY [REQUIRED_KEY ...]`

Check that every required key exists and is non-empty. Prints one
`[dotenv] ERROR: required key missing or empty: KEY` line per failure and
returns 1 if any failed. Since 2.3.8 this is safe under `set -euo
pipefail` — a missing key is *reported*, never aborts the caller.

```bash
ab::dotenv::validate .env DATABASE_URL API_KEY PORT || \
  ab::log::fatal "Missing required environment variables"
```

---

## Parser Behavior (verified on 2.3.8)

```bash
# Comment lines (#) are ignored

NAME=Alice                        # simple assignment
DATABASE_URL="postgres://u:p@h/db"   # double quotes are stripped
SECRET='my secret value'          # single quotes are stripped
REDIS_URL="redis://${REDIS_HOST}:6379"   # NO interpolation — stays literal
INHERITED_VAR                     # no '=' → line is SKIPPED (not passthrough)
BAD-KEY=1                         # valid for get(), skipped by load() (2.3.8)
```

Line-based parser: one `KEY=VALUE` per line; **multiline values are not
supported**. For unquoted values a trailing `  # comment` (two spaces
before `#`) is stripped. Variable interpolation is NOT performed — pipe
through `ab::env::interpolate` afterwards if you need it:

```bash
ab::dotenv::load .env
MSG="$(ab::env::interpolate "redis://${REDIS_HOST}:6379")"
```

---

## Multi-Environment Pattern (fully runnable)

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import dotenv log

APP_ENV="${APP_ENV:-development}"

# Base config (no abort when absent — load returns 1, || true keeps going)
ab::dotenv::load ".env" || true
# Environment-specific overrides
ab::dotenv::load ".env.${APP_ENV}" || true
# Local overrides (never committed to git)
ab::dotenv::load ".env.local" || true

# Validate required variables (rc=1 + error lines, no abort on 2.3.8)
ab::dotenv::validate ".env" DATABASE_URL API_KEY || {
  ab::log::fatal "Missing required environment variables"
}

ab::log::info "Database host: $(ab::dotenv::get .env DB_HOST unknown)"
```

Every command above was executed successfully on AstraBash 2.3.8 before
publishing.

---

## See Also

- [env module](env.md) — environment variable access and management
- [config module](config.md) — structured config files (YAML/TOML/JSON)
- [ini module](ini.md) — INI file configuration
