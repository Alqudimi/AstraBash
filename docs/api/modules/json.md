# json — JSON Handling

The `json` module provides JSON parsing, querying, manipulation, and
serialization with automatic backend selection: `jq` → `python3`/`python` →
`node` → shell fallback. Functions degrade gracefully when no backend is
available.

```bash
ab::import json
```

**Accuracy note (2.3.8):** every function and example on this page was
executed against AstraBash 2.3.8 before publishing. This page previously
documented eight functions that did not exist (`get_raw`, `array_length`,
`object`, `array`, `string`, `number`, `bool`, `null`, plus file/iteration
helpers) — they were removed.

---

## Parsing & Querying

### `ab::json::get JSON_STRING KEY_PATH`

Extract a value by key path (dot notation). The behavior on a missing key
depends on the backend: `jq` prints `null` and exits 0; `python3`/`node`
exit 1 with no output. Use `has` for existence checks — it is safe under
`set -e` on every backend.

```bash
DATA='{"name":"Alice","age":30,"addr":{"city":"NYC"}}'

ab::json::get "${DATA}" "name"            # → Alice
ab::json::get "${DATA}" "addr.city"       # → NYC
ab::json::get "${DATA}" "addr"            # → { "city": "NYC" }  (objects re-serialized)
```

Array elements use the bracket form (this is the documented numeric-index
syntax): `ab::json::get "${DATA}" "items.[1]"`.

### `ab::json::array_get JSON_STRING INDEX`

Extract an element from a JSON array by 0-based index. Same missing-key
semantics as `get` (`null` + rc 0 on jq; rc 1 on python3/node).

```bash
ITEMS='["a","b","c"]'
ab::json::array_get "${ITEMS}" 0   # → a
ab::json::array_get "${ITEMS}" 2   # → c
```

### `ab::json::keys JSON_STRING`

List the keys of a JSON object, one per line.

```bash
ab::json::keys '{"name":"Alice","age":30,"addr":{"city":"NYC"}}'
# addr
# age
# name
```

### `ab::json::has JSON_STRING KEY`

Exit 0 if `KEY` exists and its value is neither empty nor `null`. The
argument order is **JSON first, key second**. Safe to call under
`set -euo pipefail` — a missing key returns 1 without aborting the caller.

```bash
ab::json::has "${DATA}" "name" && echo "has name"   # → has name
ab::json::has "${DATA}" "nokey" || echo "missing"   # → missing
```

### `ab::json::query JSON_STRING EXPRESSION`

Execute an arbitrary backend expression (a jq filter, a Python expression
evaluated as `result = (<expr>)` over `data`, or a JavaScript expression
over `d`). Falls back to echoing the input when no backend exists.

> **Security contract (2.3.8):** `query` is BY DESIGN an arbitrary-code
> interface — the expression is executed as-is, exactly like a jq filter
> you would type yourself. Never pass untrusted strings to `query`. The
> other functions (`get`/`set`/`delete`/`array_push`/`merge` since 2.3.8;
> `array_get`/`pretty` since 2.3.9) are safe with untrusted data (see
> *Security* below).

```bash
ab::json::query "${DATA}" '.addr | to_entries[] | .key'   # → city
```

---

## Manipulation

### `ab::json::set JSON_STRING KEY VALUE`

Set a key to a new value. The value is inserted as a **string** (quoted) on
all backends.

- **jq backend:** a dotted KEY addresses nested paths.
- **python3/node backends:** KEY is stored literally (a single key name);
  `addr.city` becomes a literal key, not a nested path. Do not rely on
  dotted KEYs if your script must be backend-independent.

```bash
ab::json::set "${DATA}" "age" "31"
# {"name":"Alice","age":"31","addr":{"city":"NYC"}}     (python backend)

ab::json::set "${DATA}" "addr.city" "Boston"           # jq backend
# {"name":"Alice","age":30,"addr":{"city":"Boston"}}
```

### `ab::json::delete JSON_STRING KEY`

Remove a key from a JSON object.

```bash
ab::json::delete "${DATA}" "addr"
# {"name":"Alice","age":30}
```

### `ab::json::merge JSON1 JSON2`

Merge two JSON objects.

- **jq backend:** deep merge (`.[0] * .[1]`) — nested objects combine.
- **python3 backend:** shallow update — JSON2's top-level keys replace
  JSON1's.

```bash
ab::json::merge '{"timeout":30,"retries":3,"o":{"a":1}}' '{"timeout":60,"o":{"b":2}}'
# jq backend →     {"timeout":60,"retries":3,"o":{"a":1,"b":2}}
# python backend → {"timeout":60,"retries":3}   (retries kept, o absent in JSON2)
```

### `ab::json::array_push JSON_ARRAY VALUE`

Append a value to a JSON array.

```bash
ab::json::array_push '["a","b"]' "c"
# ["a","b","c"]
```

---

## Formatting & Validation

### `ab::json::pretty JSON_STRING [INDENT]`

Pretty-print JSON with indentation (default 2).

```bash
ab::json::pretty "${DATA}" 2
```

### `ab::json::compact JSON_STRING`

Compact JSON to a single line (no backend required — the shell fallback
strips whitespace).

```bash
ab::json::compact "$(ab::json::pretty "${DATA}" 2)"
# {"name":"Alice","age":30,"addr":{"city":"NYC"}}
```

### `ab::json::validate JSON_STRING`

Exit 0 if the input is valid JSON, 1 otherwise.

```bash
ab::json::validate "${INPUT}" || ab::log::fatal "Invalid JSON input"
```

---

## Environment Serialization

### `ab::json::to_env JSON_STRING [PREFIX]`

Export each key of a JSON object as an environment variable. Keys are
uppercased and optionally prefixed. Keys that are invalid shell identifiers
(e.g. contain `-`) are warned and **skipped** since 2.3.8 instead of
aborting under `set -e`.

```bash
ab::json::to_env '{"db_host":"localhost","db_port":"5432"}' "CFG_"
printf '%s\n' "${CFG_DB_HOST}"   # → localhost
printf '%s\n' "${CFG_DB_PORT}"   # → 5432
```

### `ab::json::from_env PREFIX`

Serialize environment variables starting with PREFIX into a JSON object;
keys are lowercased. Values travel through argv (never interpolated into
interpreter source) since 2.3.8.

```bash
export APP_NAME="myservice" APP_PORT="8080"
ab::json::from_env "APP_"
# {"name":"myservice","port":"8080"}
```

### `ab::json::encode_string VALUE`

Escape a raw string as a JSON string literal (handles `\`, `"`, newlines,
tabs).

```bash
ab::json::encode_string 'quote"and
newline'
# "quote\"and\nnewline"
```

---

## Security Notes (2.3.9)

- **Untrusted data is safe** in `get`, `set`, `delete`, `array_push`,
  `merge`, `to_env`, `from_env`, `array_get`, `pretty`: keys/values/paths
  travel via argv (`sys.argv` / `process.argv`) or jq `--args` positional
  arguments — never interpolated into interpreter source or filter text.
  Before 2.3.8, a value like `x'; import os; os.system('…'); 'y`
  executed arbitrary code on the python backend (verified with a canary
  file during the 2026-12-13 audit — see
  [audit log](../../security/audit-log.md)).
- **Since 2.3.9 the jq backend is closed too.** The earlier "residual
  (low)" note was wrong: interpolating the key into a jq filter
  (`.${key}`) is expression injection — a key like
  `zzz // $ENV.HOME` printed the environment value (canary-verified
  2026-12-14), and any jq build shipping the `system()` builtin turns
  the same vector into command execution. `get`/`set`/`delete` now split
  the key into path parts and walk them with `getpath`/`setpath`/
  `delpaths` over `--args` (dots split; a standalone `[N]` part is a
  numeric index — the documented bracket form).
- **`array_get` takes a plain integer only** and passes it via
  `--argjson`/argv — before 2.3.9 the index was interpolated into the
  python source, where `0 or __import__("os").system("touch canary")`
  executed code (canary-verified 2026-12-14).
- **`pretty` takes a non-negative integer indent only** — the indent
  value used to be interpolated into python/node source.
- **`query` is the one deliberate exception** — an arbitrary-expression
  interface for trusted expressions only.

---

## Production Example: Parse a Config File (fully runnable)

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import json log

# Write a sample config (replace with a real file in your app)
printf '{"service":"api","replicas":3,"tags":["edge","v2"]}' > /tmp/app.json

CONFIG="$(cat /tmp/app.json)"

ab::json::validate "${CONFIG}" || ab::log::fatal "Invalid config JSON"

SERVICE="$(ab::json::get "${CONFIG}" "service")"
REPLICAS="$(ab::json::get "${CONFIG}" "replicas")"
TAG0="$(ab::json::get "${CONFIG}" "tags.[0]")"

ab::log::info "Service: ${SERVICE}"     # Service: api
ab::log::info "Replicas: ${REPLICAS}"   # Replicas: 3
ab::log::info "First tag: ${TAG0}"      # First tag: edge

# Update and persist
CONFIG="$(ab::json::set "${CONFIG}" "replicas" "5")"
printf '%s\n' "$(ab::json::pretty "${CONFIG}" 2)" > /tmp/app.json
```

Every command above was executed successfully on AstraBash 2.3.8 (jq
backend) before publishing.

---

## See Also

- [http module](http.md) — HTTP client for fetching JSON APIs
- [store module](store_advanced.md) — key-value caching of JSON responses
- [template module](template.md) — render JSON data into text templates
- [Security audit log](../../security/audit-log.md) — the 2.3.8 injection fixes
