# store — Advanced Patterns

This page supplements the [main store API reference](../index.md#store) with TTL patterns, cross-script sharing, serialization, and performance guidance.

---

## TTL (Time-to-Live) Patterns

### Caching Expensive Operations

```bash
ab::import store time

cached_api_call() {
  local endpoint="$1"
  local cache_key="api:${endpoint//[^a-zA-Z0-9]/_}"

  # Cache hit — return immediately
  if ab::store::has "${cache_key}"; then
    ab::store::get "${cache_key}"
    return 0
  fi

  # Cache miss — call API and cache for 15 minutes
  local result
  result="$(ab::http::get "${endpoint}")"
  ab::store::set "${cache_key}" "${result}" 900   # 900s = 15min
  printf '%s' "${result}"
}

# First call: makes HTTP request
DATA="$(cached_api_call "https://api.example.com/config")"

# Second call within 15min: instant return from cache
DATA="$(cached_api_call "https://api.example.com/config")"
```

### Rate Limiting

```bash
# Limit to at most one send per 5 minutes
send_alert() {
  local key="alert:${1//[^a-zA-Z0-9]/_}"

  if ab::store::has "${key}"; then
    ab::log::debug "Alert suppressed (rate limit)"
    return 0
  fi

  # Mark as sent; expires after 5 minutes
  ab::store::set "${key}" "$(ab::time::now)" 300

  # Do the actual send
  ab::notify::error "Alert" "$1"
}
```

### Session Tokens

```bash
create_session() {
  local user_id="$1"
  local token
  token="$(ab::crypto::uuid)"

  # Store token → user_id for 1 hour
  ab::store::set "session:${token}" "${user_id}" 3600

  printf '%s' "${token}"
}

validate_session() {
  local token="$1"

  ab::store::has "session:${token}" || return 1
  ab::store::get "session:${token}"   # returns user_id
}
```

---

## Persistent Store (Cross-Script)

By default, the store is in-memory (lost when script exits). Enable file persistence:

```bash
# Enable file persistence
export AB_STORE_FILE="/var/cache/myapp/store.db"
source astrabash.sh

# Now store persists across script runs
ab::store::set "last_run" "$(ab::time::now)"
ab::store::set "run_count" "${count}" 86400   # expire after 24h
```

```bash
# Next script run reads persisted data
source astrabash.sh
LAST_RUN="$(ab::store::get "last_run")"
echo "Last run: ${LAST_RUN}"
```

---

## Namespaces

Use key prefixes as namespaces:

```bash
# User data namespace
ab::store::set "user:alice:role" "admin"
ab::store::set "user:alice:email" "alice@example.com"
ab::store::set "user:bob:role" "viewer"

# List all user keys
ab::store::list | grep "^user:"

# Clear a namespace
ab::store::list | grep "^user:alice:" | while IFS= read -r key; do
  ab::store::delete "${key}"
done
```

---

## Serializing Complex Values

Store arrays and hashes via serialization:

```bash
# Store an array (join with delimiter)
ITEMS=("alpha" "beta" "gamma")
ab::store::set "items" "$(IFS=':'; echo "${ITEMS[*]}")"

# Restore the array
IFS=':' read -ra RESTORED <<< "$(ab::store::get "items")"

# Store a JSON object
CONFIG="$(ab::json::object "host" "db.internal" "port" "5432")"
ab::store::set "db_config" "${CONFIG}"

# Restore and query
DB_HOST="$(ab::json::get "$(ab::store::get "db_config")" "host")"
```

---

## Counters

```bash
# Thread-safe counter using lock
increment_counter() {
  local key="$1"
  local current
  current="$(ab::store::get "${key}" 2>/dev/null || echo "0")"
  ab::lock::with "counter:${key}" bash -c "
    ab::store::set '${key}' '$(( current + 1 ))'
  "
}

# Atomic counter without lock (if only one process)
ab::store::set "requests" "0"
# ...
CURRENT="$(ab::store::get "requests")"
ab::store::set "requests" "$(( CURRENT + 1 ))"
```

---

## Stats

```bash
# List all keys with metadata
ab::store::dump
# → key1=value1 (expires: never)
#   key2=value2 (expires: in 3600s)

# Count all keys
COUNT="$(ab::store::list | wc -l)"
ab::log::info "Store has ${COUNT} entries"
```

---

## Performance Notes

- **L1 (in-memory):** `get`/`set` are O(1) — assoc array operations
- **L2 (file):** adds ~1ms per read/write (file I/O)
- **TTL check:** performed on every `get` — no background expiry process
- **Avoid large values:** the store is not a database; keep values < 10KB each
- **Batch reads:** if you need many keys from the same namespace, `dump` is faster than N individual `get` calls

---

## See Also

- [store basics](../index.md#store) — core API
- [cache internals](../../internals/runtime-kernel.md#the-cache) — L1/L2 cache detail
- [lock module](../index.md#lock) — mutex for concurrent store updates
