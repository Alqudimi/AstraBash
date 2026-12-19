# config — In-Memory Configuration Store

The `config` module gives a script one shared place to keep settings: it parses `.env`, `.ini` and flat `key=value` files into a single in-memory store, lets you read and override values at runtime (with optional *sections* to isolate groups), and writes the store back to disk.

Everything is **pure bash** — the store is a single associative array, so reads and writes are plain array lookups with no subprocess and no locking. Values are always strings; there is no type coercion, no dot notation, and no JSON support (see the [json module](json.md) for JSON, the [dotenv module](dotenv.md) for standalone `.env` handling, the [ini module](ini.md) for standalone INI parsing).

```bash
ab::import config
```

---

## Quick Start

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import config

# Load files — both land in the same store
ab::config::load "app.env"      # KEY=VALUE lines
ab::config::load "db.ini"       # [section] key=value blocks

# Read (missing key → rc=1, no output)
APP_PORT="$(ab::config::get APP_PORT)"                # → 8080
DB_HOST="$(ab::config::get host)"                     # → db.internal (flat key)
REPL_DB="$(ab::config::get host replica)"             # → replica.internal (section key)

# Override at runtime without touching what the file said
ab::config::set port 9999 override
ab::config::get port override   # → 9999
ab::config::get port            # → 5432 (unchanged)

# Persist the whole store back
ab::config::write_ini "snapshot.ini"
```

---

## The Storage Model

All values live in one associative array. Internally each entry is `SECTION · KEY`; the flat area (keys loaded from `.env` files, or set without a section) is stored under the reserved section name `_`.

Three rules follow from this model and apply everywhere:

1. **Sections isolate.** `ab::config::get host` and `ab::config::get host replica` read two different entries. A key only exists in the section where it was loaded or set.
2. **Loaders accumulate.** Every `load*` call adds to / overwrites in the same store — nothing is cleared first. Call `ab::config::clear` yourself when you need a fresh start.
3. **The flat section is named `_`.** You cannot use `_` as a normal section name; `ab::config::sections` never lists it.

---

## Loading Files

### `ab::config::load FILE`

Auto-detecting loader. Detection order:

| Condition | Result |
|---|---|
| First non-comment, non-blank line matches `[section]` | parsed as INI |
| else extension is `.ini`, `.cfg` or `.conf` | parsed as INI |
| else | parsed as `.env` |

A file named `app.env` whose first content line is `[main]` is parsed as INI; a file named `service.conf` with plain `key=value` lines is parsed as INI (extension wins after the content check fails). `load` returns the underlying loader's exit code.

```bash
ab::config::load "app.env"        # KEY=VALUE lines
ab::config::load "db.ini"         # [section] blocks
ab::config::load "service.conf"   # .conf extension → INI parser
```

### `ab::config::load_env FILE`

Parses `.env`-style lines into the **flat** section:

- `KEY=VALUE` — key must match `[A-Za-z_][A-Za-z0-9_]*`.
- A leading `export ` is stripped (`export APP_DEBUG=true` behaves like `APP_DEBUG=true`).
- Full-line `#` comments and blank lines are skipped.
- Values are trimmed, then unquoted: `"double quoted"` values understand `\"`, `\n`, `\t` escapes; `'single quoted'` values are taken literally.
- `KEY=` with nothing after it stores an **empty string** (`has` still returns 0).

```bash
# app.env
# APP_NAME=myapp
# export APP_DEBUG=true
# APP_EMPTY=
ab::config::load_env "app.env"
ab::config::get APP_NAME     # → myapp
ab::config::get APP_DEBUG    # → true
ab::config::get APP_EMPTY    # → "" (rc=0 — the key exists)
```

### `ab::config::load_ini FILE`

Parses INI files. `[section]` headers switch the current section; keys before any header land in the flat section.

- Separator is `=` **or** `:` (`enabled: true` works).
- Keys allow letters, digits, `_`, `.`, `-` and spaces (`db.host`, `old-key` and `my key` are all valid keys — the key is trimmed).
- Full-line `#` and `;` comments are skipped.
- Values are trimmed, then unquoted exactly like `load_env`.

```bash
# db.ini
# host = db.internal
# port = 5432
#
# [replica]
# host = replica.internal
# port = 5433
# enabled: true
ab::config::load_ini "db.ini"
ab::config::sections            # → replica
ab::config::get host            # → db.internal (flat)
ab::config::get host replica    # → replica.internal
ab::config::get enabled replica # → true
ab::config::count replica       # → 3
```

### `ab::config::load_kv FILE [SEPARATOR]`

Parses a flat `key<SEP>value` file. `SEPARATOR` defaults to `=`; the whole first occurrence splits the line. **Values are not trimmed** — with `name: astrabash` the stored value is ` astrabash` (leading space kept); write `name:astrabash` or trim the value yourself. No comment stripping beyond full-line `#`.

```bash
# pairs.txt
# name:astrabash
# lang:bash
ab::config::load_kv "pairs.txt" ":"
ab::config::get name    # → astrabash
```

### Inline comments: whitespace-adjacent and quote-aware (fixed in 2.3.29)

An inline `#` (`.env` and INI) or `;` (INI only) starts a comment only when **whitespace is directly attached to it**, and only **outside the quoted span** of a value that opens with a quote. Before 2.3.29 the strippers cut from the value's **first space** whenever a `#` or `;` appeared anywhere later in the line — `title = hello world # note` stored `hello`, and `"hello world"  # note` stored a dangling `"hello`. Fixed in 2.3.29:

```bash
# title = hello world # note      → hello world            (comment stripped, value kept)
# APP_TAG = "hello world"  # note → hello world            (quotes honored, then unquoted)
# APP_TAG2 = "my #tag"            → my #tag                ('#' inside quotes is data)
# APP_URL = http://x.com/#anchor  → http://x.com/#anchor   (no whitespace before '#')
```

Quote-awareness follows the unquote rule: only a value that **opens** with a quote is treated as quoted — an apostrophe mid-value (`it's a # test` → `it's a`) does not hide a trailing comment, and an unterminated opening quote (`"open # value`) makes the whole value literal. Inside double quotes an escaped `\"` does not close the span. This matches `dotenv`-style expectations and is covered by the `Regression 2.3.29` block in `tests/modules/test_config.sh`.

---

## Reading Values

### `ab::config::get KEY [SECTION]`

Prints the value and returns 0, or prints nothing and returns **1** when the key does not exist in that section. There is **no default-value argument** — supply your own fallback:

```bash
PORT="$(ab::config::get APP_PORT || echo 8080)"
LOG_LEVEL="$(ab::config::get log_level override || echo info)"
```

An empty `KEY` argument throws `ERR_CONFIG_MISSING_ARG` (see [Error model](#error-model)).

### `ab::config::has KEY [SECTION]`

Existence test only — no output. `0` if the key exists (even with an empty value), `1` otherwise.

```bash
ab::config::has APP_PORT && echo "configured"
ab::config::has NOPE          # rc=1
```

### `ab::config::keys [SECTION]`

Prints keys, one per line, sorted. Without an argument it prints the raw keys of **every** section merged together (a `host` from the flat area and a `host` from `[replica]` both appear); with a section it prints only that section's keys.

```bash
ab::config::keys              # all keys, all sections, sorted
ab::config::keys replica      # → enabled / host / port
```

### `ab::config::sections`

Prints the names of all non-flat sections, one per line, sorted. Never prints `_`.

### `ab::config::count [SECTION]`

Prints the number of stored keys — all sections when no argument is given, one section otherwise.

```bash
ab::config::count             # → 10
ab::config::count replica     # → 3
```

### `ab::config::dump [SECTION]`

Prints `KEY=VALUE` lines, sorted. **Values are printed raw — including a value that still holds quotes.** Without an argument the whole store is flattened: raw keys from all sections mix together, so two sections can legitimately print `host=` twice with different values. Use a section argument or `write_ini` when you need structure.

```bash
ab::config::dump replica
# enabled=true
# host=replica.internal
# port=5433
```

---

## Writing Values

### `ab::config::set KEY VALUE [SECTION]`

Stores `VALUE` under `KEY`. Overwrites silently. An empty `VALUE` stores an empty string; an empty `KEY` throws `ERR_CONFIG_MISSING_ARG`.

```bash
ab::config::set port 9999 override   # section "override"
ab::config::set app_name demo        # flat
```

### `ab::config::unset KEY [SECTION]`

Removes the key. A missing or empty key is a **silent no-op** (rc=0) — there is no error for deleting what isn't there.

```bash
ab::config::unset APP_EMPTY
ab::config::unset never_existed   # rc=0
```

### `ab::config::clear [SECTION]`

With no argument, empties the whole store. With a section argument, removes only that section's keys. Always returns 0 — including when the section has no keys (a bare `ab::config::clear nosuchsec` never aborts under `set -e`).

```bash
ab::config::clear            # fresh store
ab::config::clear override   # drop one section
```

---

## Merging Sections

### `ab::config::merge SOURCE_SECTION [TARGET_SECTION]`

Copies every key of `SOURCE_SECTION` into `TARGET_SECTION`, overwriting on clash. Both arguments default to the flat section. Sections keep their independence — merging does not move, only copies.

```bash
ab::config::clear
ab::config::set replicas 3 prod
ab::config::set timeout 30 prod
ab::config::merge prod replica       # replica now has replicas=3, timeout=30
ab::config::get replicas replica     # → 3
ab::config::get replicas prod        # → 3 (prod unchanged)
```

---

## Environment Bridge

### `ab::config::export [SECTION] [PREFIX]`

Exports stored keys as **environment variables** for child processes. The variable name is the raw `${PREFIX}${KEY}` concatenation — nothing is uppercased or transformed:

```bash
ab::config::set name myapp
ab::config::set port 8080
ab::config::export "" APP_
printf '%s\n' "${APP_name}"   # → myapp   (prefix + verbatim key)
printf '%s\n' "${APP_port}"   # → 8080
```

Keys that are not valid shell identifiers (`my-key`, `db.host`) cannot be exported: each gets a `[config] WARN: cannot export invalid identifier: KEY` line on stderr and is skipped — the call still returns 0.

### `ab::config::from_env [PREFIX]`

The inverse: reads the **current environment** into the flat section. Only valid identifier names are imported; with a `PREFIX`, the matching variables are stored **without** the prefix.

```bash
export APP_NAME=roundtripped
ab::config::clear
ab::config::from_env APP_
ab::config::get NAME     # → roundtripped
ab::config::get APP_NAME # rc=1 (prefix was stripped)
```

---

## Persisting to Disk

### `ab::config::write_env FILE [SECTION]`

Writes `.env` format, **sorted by key**. Values containing whitespace, or any of the characters `"`, `'`, backtick, `$` or `\`, get double-quoted with inner `"` escaped, so the output reloads losslessly:

```bash
ab::config::set name myapp
ab::config::set greeting "hello  world  multi"
ab::config::write_env "out.env"
cat out.env
# greeting="hello  world  multi"
# name=myapp
ab::config::clear
ab::config::load_env "out.env"
ab::config::get greeting     # → hello  world  multi (round trip intact)
```

The parent directory is created if missing. An unwritable path returns 1 with `[config] ERROR: cannot write file: …` on stderr instead of aborting the caller under `set -e`.

### `ab::config::write_ini FILE`

Writes the whole store as INI: flat keys first (no header), then one sorted `[section]` block per section in `key = value` form. Keys **inside** each block are written in hash order, not sorted — round-trip safe, but not stable across runs if you diff the file. Reload with `ab::config::load` or `ab::config::load_ini`:

```bash
ab::config::write_ini "snapshot.ini"
ab::config::clear
ab::config::load "snapshot.ini"
ab::config::get host replica   # → replica.internal (round trip intact)
```

---

## Error Model

Errors are reported through the shared runtime convention: a `[ERROR] CODE: message` line on **stderr** plus a non-zero exit code. **Under `set -e` a bare failing call aborts the caller** — guard any call whose inputs you do not control:

```bash
ab::config::load "optional.env" || echo "no optional config"   # guarded — caller survives
if ! ab::config::load_env "${CFG:-/dev/null}"; then exit 1; fi # explicit policy
```

(Reproduced under `set -euo pipefail`: an unguarded `ab::config::load /nonexistent.env` ends the script immediately after printing the error line.)

| Code | Thrown by | Meaning |
|---|---|---|
| `ERR_CONFIG_MISSING_ARG` | `load`, `load_env`, `load_ini`, `load_kv`, `write_env`, `write_ini` (empty FILE), `get`/`set` (empty KEY) | required argument missing |
| `ERR_CONFIG_NOT_FOUND` | `load`, `load_env`, `load_ini`, `load_kv` | FILE does not exist |

Everything else signals by return code only, silently: `get`/`has` → 1 when absent, `unset`/`clear` → 0 always, `export` → 0 with stderr WARN for unexportable names, `write_env`/`write_ini` → 1 with `[config] ERROR` on I/O failure.

---

## Production Example: Layered Bootstrap

A realistic bootstrap: defaults → file → runtime override, all in one store, then persistence. Executed verbatim (2026-12-20, v2.3.28):

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import config

WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT

# 0) Fixtures (normally these files already exist on disk)
printf '# Application settings\nAPP_NAME=myapp\nAPP_PORT=8080\n' > "${WORK}/app.env"
printf 'host = db.internal\nport = 5432\n\n[replica]\nhost = replica.internal\n' > "${WORK}/db.ini"

# 1) File layer — flat settings and sectioned database config
ab::config::load "${WORK}/app.env"
ab::config::load "${WORK}/db.ini"

# 2) Runtime layer — compute what the file could not know
ab::config::set port "${PORT:-8080}" override
ab::config::set log_level info override

# 3) Guarded reads with fallbacks
APP_NAME="$(ab::config::get APP_NAME || echo unnamed)"
DB_HOST="$(ab::config::get host || echo localhost)"
DB_REPL="$(ab::config::get host replica || echo none)"
LOG_LEVEL="$(ab::config::get log_level override || echo info)"

printf 'app=%s db=%s replica=%s log=%s port=%s\n' \
  "${APP_NAME}" "${DB_HOST}" "${DB_REPL}" "${LOG_LEVEL}" \
  "$(ab::config::get port override)"

# 4) Hand the settings to child processes
ab::config::export "" APP_

# 5) Snapshot for the next run
ab::config::write_ini "${WORK}/snapshot.ini"
ab::config::clear
ab::config::load "${WORK}/snapshot.ini"
echo "snapshot reload: replica db = $(ab::config::get host replica)"
```

```text
$ ./bootstrap.sh
app=myapp db=db.internal replica=replica.internal log=info port=8080
snapshot reload: replica db = replica.internal
```

---

## See Also

- [dotenv module](dotenv.md) — standalone `.env` loading into real environment variables
- [ini module](ini.md) — INI parsing with typed access and a different storage model
- [env module](env.md) — environment variable helpers (`is_set`, `namespace`, …)
- [json module](json.md) — when your configuration is actually JSON
- [store advanced patterns](store_advanced.md) — persistent key/value storage with TTL and cross-script sharing
- [Arabic twin](config.ar.md) — الترجمة العربية الكاملة لهذه الصفحة
