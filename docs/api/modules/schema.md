# schema — Data Validation Schemas

The `schema` module provides declarative data structure validation — define a schema once, validate many inputs against it.

```bash
ab::import schema
```

---

## Defining Schemas

### `ab::schema::define NAME RULES...`

Define a named schema.

```bash
ab::schema::define "user" \
  "id:integer:required" \
  "name:string:required:min_length=2:max_length=100" \
  "email:email:required" \
  "age:integer:optional:min=0:max=150" \
  "role:enum=admin,user,viewer:required"

ab::schema::define "config" \
  "host:string:required" \
  "port:integer:required:min=1:max=65535" \
  "timeout:integer:optional:default=30" \
  "ssl:boolean:optional:default=false"
```

---

## Validating

### `ab::schema::validate SCHEMA_NAME DATA`

Validate JSON data against a schema. Returns 0 on success, non-zero with error messages on failure.

```bash
DATA='{"id": 42, "name": "Alice", "email": "alice@example.com", "role": "admin"}'

if ab::schema::validate "user" "${DATA}"; then
  ab::log::success "Valid user data"
else
  ab::log::error "Validation failed"
fi
```

### `ab::schema::validate_strict SCHEMA_NAME DATA`

Like `validate` but also rejects unknown fields.

### `ab::schema::errors SCHEMA_NAME DATA`

Print validation errors (one per line).

```bash
ERRORS="$(ab::schema::errors "user" "${BAD_DATA}")"
while IFS= read -r err; do
  ab::log::warn "  - ${err}"
done <<< "${ERRORS}"
```

---

## Field Rules

| Rule | Example | Description |
|---|---|---|
| Type rules | `integer`, `string`, `boolean`, `email`, `url`, `uuid` | Field type |
| Required/optional | `required`, `optional` | Presence check |
| `default=VAL` | `default=30` | Default if missing |
| `min=N` | `min=0` | Minimum numeric value |
| `max=N` | `max=100` | Maximum numeric value |
| `min_length=N` | `min_length=3` | Minimum string length |
| `max_length=N` | `max_length=255` | Maximum string length |
| `pattern=REGEX` | `pattern=^[A-Z]+$` | Regex pattern match |
| `enum=A,B,C` | `enum=prod,staging,dev` | Allowed values |

---

## Schema Composition

### `ab::schema::extend BASE_SCHEMA NEW_NAME EXTRA_RULES...`

Create a schema that extends another.

```bash
# Base user schema
ab::schema::define "base_user" \
  "id:integer:required" \
  "email:email:required"

# Admin extends base_user
ab::schema::extend "base_user" "admin_user" \
  "role:enum=admin,super_admin:required" \
  "permissions:string:optional"
```

---

## Default Values

### `ab::schema::apply_defaults SCHEMA_NAME DATA`

Fill in default values for missing optional fields.

```bash
INPUT='{"host": "localhost"}'
FULL="$(ab::schema::apply_defaults "config" "${INPUT}")"
# FULL → {"host": "localhost", "port": <required>, "timeout": 30, "ssl": false}
```

---

## Production Example: CLI Input Validation

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import schema cli log json

# Define deployment schema
ab::schema::define "deploy_params" \
  "env:enum=production,staging,dev:required" \
  "version:string:required:pattern=^v[0-9]+\.[0-9]+\.[0-9]+$" \
  "replicas:integer:optional:min=1:max=20:default=3" \
  "dry_run:boolean:optional:default=false"

# Parse CLI
ab::cli::parse "$@"
PARAMS="$(ab::json::object \
  "env"      "$(ab::cli::get --env)" \
  "version"  "$(ab::cli::get --version)" \
  "replicas" "$(ab::cli::get_or_default --replicas 3)" \
  "dry_run"  "$(ab::cli::flag_set --dry-run && echo true || echo false)")"

# Validate
if ! ab::schema::validate "deploy_params" "${PARAMS}"; then
  ab::log::error "Invalid parameters:"
  ab::schema::errors "deploy_params" "${PARAMS}" | while IFS= read -r e; do
    ab::log::error "  - ${e}"
  done
  exit 1
fi

ab::log::success "Parameters valid — starting deployment"
```

---

## See Also

- [validate module](validate.md) — individual field validation
- [json module](json.md) — JSON parsing (schemas work on JSON data)
- [cli module](cli.md) — CLI parsing (often validated with schema)
