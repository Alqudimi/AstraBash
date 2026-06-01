# uuid — UUID Generation

The `uuid` module generates and validates RFC 4122 UUIDs (v1 and v4).

```bash
ab::import uuid
```

---

## Generation

### `ab::uuid::v4`

Generate a random UUID v4.

```bash
ID="$(ab::uuid::v4)"
echo "${ID}"   # → e.g., "a3f2c1d8-7b4e-4f5a-9c2d-1e8f3b6a7c5d"
```

### `ab::uuid::v1`

Generate a time-based UUID v1.

```bash
ID="$(ab::uuid::v1)"
```

### `ab::uuid::nil`

Print the nil UUID (all zeros).

```bash
ab::uuid::nil   # → 00000000-0000-0000-0000-000000000000
```

---

## Validation

### `ab::uuid::valid UUID`

Exit 0 if UUID is a valid v4 or v1 UUID.

```bash
ab::uuid::valid "a3f2c1d8-7b4e-4f5a-9c2d-1e8f3b6a7c5d" && echo "valid"
ab::uuid::valid "not-a-uuid"                              || echo "invalid"
```

### `ab::uuid::version UUID`

Print the UUID version (1–5).

```bash
ab::uuid::version "a3f2c1d8-7b4e-4f5a-9c2d-1e8f3b6a7c5d"  # → 4
```

---

## Formatting

### `ab::uuid::strip UUID`

Remove hyphens from UUID.

```bash
ab::uuid::strip "a3f2c1d8-7b4e-4f5a-9c2d-1e8f3b6a7c5d"
# → a3f2c1d87b4e4f5a9c2d1e8f3b6a7c5d
```

### `ab::uuid::upper UUID`

Convert UUID to uppercase.

```bash
ab::uuid::upper "a3f2c1d8-7b4e-4f5a-9c2d-1e8f3b6a7c5d"
# → A3F2C1D8-7B4E-4F5A-9C2D-1E8F3B6A7C5D
```

---

## Use as Unique IDs

```bash
# Generate unique filename
TMPFILE="/tmp/work-$(ab::uuid::v4).tmp"

# Generate request ID
REQUEST_ID="$(ab::uuid::v4)"
ab::log::info "Request ${REQUEST_ID}: Processing started"

# Generate API key-style ID
API_KEY="ak_$(ab::uuid::v4 | ab::uuid::strip)"
echo "API Key: ${API_KEY}"
```

---

## Backend Notes

- Prefers `uuidgen` utility when available
- Falls back to `/dev/urandom` + `printf` for pure-shell generation
- Check with `${AB_CAP_UUID}` (set to `uuidgen` or `shell`)

---

## See Also

- [crypto module](../index.md) — hashing and checksums
- [store module](../index.md#store) — store by UUID key
