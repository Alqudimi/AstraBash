# json — JSON Handling

The `json` module provides JSON parsing, querying, manipulation, and generation with automatic backend selection (`jq` when available, pure-shell fallback).

```bash
ab::import json
```

**Capability:** `AB_CAP_JSON` is set to `jq` or `shell` depending on backend availability.

---

## Parsing & Querying

### `ab::json::get JSON_STRING KEY_PATH`

Extract a value by key path. Supports dot notation.

```bash
DATA='{"name":"Alice","age":30,"addr":{"city":"NYC"}}'

ab::json::get "${DATA}" "name"            # → Alice
ab::json::get "${DATA}" "age"             # → 30
ab::json::get "${DATA}" "addr.city"       # → NYC
```

### `ab::json::get_raw JSON_STRING KEY_PATH`

Like `get` but preserves JSON types (strings stay quoted, objects/arrays as JSON).

```bash
ab::json::get_raw "${DATA}" "addr"   # → {"city":"NYC"}
```

### `ab::json::array_get JSON_STRING INDEX`

Extract an element from a JSON array by 0-based index.

```bash
ITEMS='["a","b","c"]'
ab::json::array_get "${ITEMS}" 0   # → a
ab::json::array_get "${ITEMS}" 2   # → c
```

### `ab::json::array_length JSON_STRING`

Print the length of a JSON array.

```bash
COUNT="$(ab::json::array_length "${ITEMS}")"
```

### `ab::json::keys JSON_STRING [KEY_PATH]`

List all keys in a JSON object.

```bash
ab::json::keys "${DATA}"          # → name age addr
ab::json::keys "${DATA}" "addr"   # → city
```

### `ab::json::has KEY JSON_STRING [KEY_PATH]`

Exit 0 if key exists.

```bash
ab::json::has "name" "${DATA}" && echo "has name"
```

### `ab::json::query JSON_STRING JQ_EXPRESSION`

Execute a raw `jq` expression. Falls back gracefully if `jq` not available.

```bash
ab::json::query "${DATA}" '.addr | to_entries[] | .key'
```

---

## Construction

### `ab::json::object KEY VALUE [KEY VALUE...]`

Build a JSON object from key-value pairs.

```bash
JSON="$(ab::json::object \
  "name" "Alice" \
  "age" "30" \
  "active" "true"
)"
# → {"name":"Alice","age":30,"active":true}
```

### `ab::json::array VALUE [VALUE...]`

Build a JSON array.

```bash
JSON="$(ab::json::array "a" "b" "c")"
# → ["a","b","c"]
```

### `ab::json::string VALUE`

Escape a value as a JSON string.

```bash
SAFE="$(ab::json::string "it's a \"test\"")"
# → "it's a \"test\""
```

### `ab::json::number VALUE`

Validate and emit a JSON number.

```bash
ab::json::number "42"       # → 42
ab::json::number "3.14"     # → 3.14
```

### `ab::json::bool VALUE`

Emit a JSON boolean.

```bash
ab::json::bool "true"   # → true
ab::json::bool "1"      # → true
ab::json::bool "0"      # → false
```

### `ab::json::null`

Emit JSON null.

---

## Manipulation

### `ab::json::set JSON_STRING KEY_PATH VALUE`

Set a key to a new value.

```bash
UPDATED="$(ab::json::set "${DATA}" "age" "31")"
UPDATED="$(ab::json::set "${DATA}" "addr.city" "Boston")"
```

### `ab::json::delete JSON_STRING KEY_PATH`

Remove a key from a JSON object.

```bash
STRIPPED="$(ab::json::delete "${DATA}" "addr")"
```

### `ab::json::merge JSON1 JSON2`

Deep merge two JSON objects.

```bash
DEFAULTS='{"timeout":30,"retries":3}'
CONFIG='{"timeout":60}'
FINAL="$(ab::json::merge "${DEFAULTS}" "${CONFIG}")"
# → {"timeout":60,"retries":3}
```

### `ab::json::array_push JSON_ARRAY VALUE`

Append a value to a JSON array.

```bash
LIST='["a","b"]'
LIST="$(ab::json::array_push "${LIST}" "c")"
# → ["a","b","c"]
```

---

## Formatting

### `ab::json::pretty JSON_STRING [INDENT]`

Pretty-print JSON with indentation.

```bash
ab::json::pretty "${DATA}" 2
```

### `ab::json::compact JSON_STRING`

Compact JSON to a single line.

```bash
COMPACT="$(ab::json::compact "${PRETTY_JSON}")"
```

### `ab::json::validate JSON_STRING`

Exit 0 if valid JSON.

```bash
ab::json::validate "${INPUT}" || ab::log::fatal "Invalid JSON input"
```

---

## File Operations

### `ab::json::read_file PATH [KEY_PATH]`

Read JSON from a file. Optionally extract a key path.

```bash
CONFIG="$(ab::json::read_file /etc/app/config.json)"
DB_HOST="$(ab::json::read_file /etc/app/config.json "database.host")"
```

### `ab::json::write_file JSON_STRING PATH`

Write JSON to a file (atomic write).

```bash
ab::json::write_file "${NEW_CONFIG}" /etc/app/config.json
```

---

## Iteration

### `ab::json::each_key JSON_STRING CALLBACK`

Call CALLBACK for each key-value pair.

```bash
print_pair() {
  local key="$1" value="$2"
  printf '  %s = %s\n' "${key}" "${value}"
}

ab::json::each_key "${DATA}" print_pair
```

### `ab::json::each_item JSON_ARRAY CALLBACK`

Call CALLBACK for each element of a JSON array.

```bash
process_item() {
  local item="$1"
  ab::log::info "Processing: ${item}"
}

ab::json::each_item "${ITEMS_ARRAY}" process_item
```

---

## Backend Detection

```bash
if ab::json::backend_is "jq"; then
  ab::log::info "Using jq for fast JSON processing"
else
  ab::log::info "Using pure-shell JSON (slower, no jq)"
fi
```

---

## Production Example: API Response Handling

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import json http log

API_URL="https://api.github.com/repos/Alqudimi/AstraBash/releases/latest"

RESPONSE="$(ab::http::get "${API_URL}" "Accept: application/vnd.github.v3+json")"

ab::json::validate "${RESPONSE}" || ab::log::fatal "Invalid API response"

TAG="$(ab::json::get "${RESPONSE}" "tag_name")"
NAME="$(ab::json::get "${RESPONSE}" "name")"
PUBLISHED="$(ab::json::get "${RESPONSE}" "published_at")"
DOWNLOADS="$(ab::json::array_length "$(ab::json::get_raw "${RESPONSE}" "assets")")"

ab::log::info "Latest release: ${NAME}"
ab::log::info "Tag: ${TAG}"
ab::log::info "Published: ${PUBLISHED}"
ab::log::info "Assets: ${DOWNLOADS}"
```

---

## See Also

- [http module](../index.md#http) — HTTP client for fetching JSON APIs
- [store module](../index.md#store) — key-value caching of JSON responses
- [template module](template.md) — render JSON data into text templates
