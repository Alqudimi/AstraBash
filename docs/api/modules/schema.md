# schema — Data Validation Schemas

The `schema` module provides declarative validation for associative arrays and
environment variables: define a named schema once, then validate many inputs
against it. Rules are attached per field; errors accumulate and are reported
together.

```bash
ab::import schema
```

> **Accuracy note (2026-12-14, AstraBash 2.3.10).** This page documents the
> **real** `schema` API — all **9 exported functions**. Every example below was
> executed before publication and its output captured verbatim. The previous
> version of this page documented a fictional API (`ab::schema::define`,
> `ab::schema::validate_strict`, `ab::schema::extend`, `ab::schema::apply_defaults`)
> that does not exist anywhere in the framework, and described `validate` as
> taking JSON strings — it takes the **name of an associative array**. See the
> [accuracy audit report](../accuracy-audit.md).
>
> Boot note: sourcing `astrabash.sh` in its default configuration also prints
> a four-line banner from the bundled example plugin. The full scripts below
> set `AB_PLUGINS_ENABLED=0` for readable output — the flag is optional.

---

## Quick Start (complete, runnable)

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # optional: silence the bundled example plugin banner
source astrabash.sh
ab::import schema

# 1. Create a named schema
ab::schema::new "user"

# 2. Attach fields with rules
ab::schema::field "user" "name"  "required" "type:string" "minlen:2" "maxlen:50"
ab::schema::field "user" "age"   "type:int" "min:0" "max:150"
ab::schema::field "user" "email" "type:email"
ab::schema::field "user" "role"  "default:viewer"

# 3. Validate an associative array (by NAME, not by value)
declare -A alice=([name]="Alice" [age]="30" [email]="alice@example.com")
if ab::schema::validate "user" alice; then
  echo "alice: valid"
else
  echo "alice: invalid"
fi

declare -A bob=([name]="B" [age]="200" [email]="not-an-email")
if ab::schema::validate "user" bob; then
  echo "bob: valid"
else
  ab::schema::errors "user" | sed "s/^/  error: /"
  echo "bob: invalid"
fi
echo "bob role default applied: [${bob[role]}]"
```

Output (executed):

```text
alice: valid
  error: name: length 1 < minlen 2
  error: age: 200 > max 150
  error: email: expected email, got 'not-an-email'
bob: invalid
bob role default applied: [viewer]
```

---

## API Reference

### `ab::schema::new NAME`

Create an empty named schema. `NAME` is required; calling it again resets the
schema.

### `ab::schema::field NAME FIELD_NAME [RULES...]`

Attach a field to the schema with zero or more rules (see the rule table
below). `default:VAL` is a rule like any other. Field names must match
`^[A-Za-z_][A-Za-z0-9_.-]*$` — dots and dashes are allowed (`db.host` is a
valid field name), shell metacharacters are rejected with a warning and rc=1.

```bash
ab::schema::new "r2"
ab::schema::field "r2" "code" "required" "minlen:3" "maxlen:6" "pattern:^[A-Z]{3}[0-9]{3}$"

declare -A good=([code]="ABC123") bad=([code]="abc1")
ab::schema::validate "r2" good && echo "ABC123: accepted"
ab::schema::validate "r2" bad || ab::schema::errors "r2" | sed "s/^/abc1 rejected → /"
```

Output (executed):

```text
ABC123: accepted
abc1 rejected → code: 'abc1' does not match '^[A-Z]{3}[0-9]{3}$'
```

### `ab::schema::validate SCHEMA_NAME ARRAY_NAME`

Validate every field of the schema against the caller's **associative array**
(pass the variable *name*, not its value). Behavior:

- Missing fields with a `default:VAL` rule are filled **in place** in the
  caller's array.
- Every rule violation is appended to the schema's error buffer.
- Returns 0 when all fields pass, 1 otherwise (never aborts under `set -e`).

```bash
ab::schema::new "r1"
ab::schema::field "r1" "port" "type:int" "min:1" "max:65535"
declare -A ok=([port]="5432") bad=([port]="70000")
ab::schema::validate "r1" ok && echo "5432: accepted"
ab::schema::validate "r1" bad || ab::schema::errors "r1" | sed "s/^/70000 rejected → /"
```

Output (executed):

```text
5432: accepted
70000 rejected → port: 70000 > max 65535
```

### `ab::schema::validate_env SCHEMA_NAME`

Validate **environment variables** whose names match the field names. Missing
fields with `default:VAL` are `export`ed. Environment names can only be strict
shell identifiers — a dotted field like `db.host` can never exist as an env
var: it is treated as unset (so `required` fires) and any `default:` export is
skipped with a `[schema] WARN` on stderr instead of aborting the caller under
`set -e`.

```bash
ab::schema::new "app_env"
ab::schema::field "app_env" "APP_MODE"  "required"
ab::schema::field "app_env" "APP_DEBUG" "default:0" "type:bool"
export APP_MODE=production
if ab::schema::validate_env "app_env"; then echo "env valid"; fi
echo "APP_DEBUG default exported: [${APP_DEBUG}]"
```

Output (executed):

```text
env valid
APP_DEBUG default exported: [0]
```

```bash
# Missing required var + dotted field name — caller survives set -e:
ab::schema::new "env2"
ab::schema::field "env2" "REQUIRED_VAR" "required"
ab::schema::field "env2" "db.host" "default:localhost"
ab::schema::validate_env "env2" || true
ab::schema::errors "env2"
```

Output (executed; the WARN goes to stderr):

```text
[schema] WARN: cannot export invalid identifier: db.host
REQUIRED_VAR: required but empty
```

### `ab::schema::errors SCHEMA_NAME`

Print the accumulated errors of the last `validate` / `validate_env` (one per
line, empty when valid). Errors accumulate across rules and fields:

```bash
ab::schema::new "multi"
ab::schema::field "multi" "a" "required" "type:int"
ab::schema::field "multi" "b" "type:email"
declare -A bad=([a]="not-a-number" [b]="also-not")
ab::schema::validate "multi" bad || true
ab::schema::errors "multi"
```

Output (executed):

```text
a: expected integer, got 'not-a-number'
b: expected email, got 'also-not'
```

### `ab::schema::is_valid SCHEMA_NAME`

Returns 0 when the error buffer is empty, 1 otherwise. Use it after a
`validate ... || true` to branch without tripping `set -e`.

### `ab::schema::coerce SCHEMA_NAME ARRAY_NAME`

Coerce field values **in place** in the caller's array, per the field's type
rule: `type:int` truncates at the first non-numeric character (`"3.7"` →
`"3"`); `type:bool` maps `true|1|yes|on|TRUE|YES` → `"true"` and everything
else → `"false"`. Empty values are left untouched. Every field is processed,
including the last one.

```bash
ab::schema::new "types"
ab::schema::field "types" "count"   "type:int"
ab::schema::field "types" "enabled" "type:bool"
declare -A raw=([count]="3.7" [enabled]="yes")
ab::schema::coerce "types" raw
echo "count=[${raw[count]}] enabled=[${raw[enabled]}]"
```

Output (executed):

```text
count=[3] enabled=[true]
```

### `ab::schema::describe SCHEMA_NAME`

Print the schema definition (field names + rules) for debugging:

```bash
ab::schema::new "conf"
ab::schema::field "conf" "host" "required" "type:string"
ab::schema::field "conf" "port" "default:8080" "type:int"
ab::schema::describe "conf"
```

Output (executed; ANSI colors stripped here):

```text
Schema: conf
  host                  required  type:string
  port                  default:8080  type:int
```

### `ab::schema::destroy NAME`

Remove the schema and all its fields/rules/errors from memory.

---

## Field Rules

| Rule | Example | Description |
|---|---|---|
| `required` | `required` | Value must be non-empty |
| `type:string` | `type:string` | Any non-empty value (no check) |
| `type:int` | `type:int` | `^-?[0-9]+$` |
| `type:float` | `type:float` | `^-?[0-9]+(\.[0-9]+)?$` |
| `type:bool` | `type:bool` | `true`, `false`, `1`, `0`, `yes`, `no` |
| `type:email` | `type:email` | Contains exactly one `@` with a dot after it |
| `type:url` | `type:url` | Starts with `http://` or `https://` |
| `type:ip` | `type:ip` | Four dot-separated numeric groups |
| `min:N` | `min:0` | Numeric minimum (numeric values only) |
| `max:N` | `max:65535` | Numeric maximum (numeric values only) |
| `minlen:N` | `minlen:2` | Minimum string length |
| `maxlen:N` | `maxlen:50` | Maximum string length |
| `pattern:REGEX` | `pattern:^[A-Z]{3}[0-9]{3}$` | POSIX-extended regex match |
| `default:VAL` | `default:viewer` | Fill missing fields during validate |

---

## Security Contracts (since 2.3.10)

1. **Field names are data, not code.** A field name must match
   `^[A-Za-z_][A-Za-z0-9_.-]*$`. Before 2.3.10 a name like
   `evil[$(touch canary)]` was interpolated into the validator's internals and
   the command substitution **executed** (confirmed by canary). It is now
   rejected with `[schema] WARN` and rc=1.

   ```bash
   ab::schema::new "sec1"
   ab::schema::field "sec1" "evil[\$(touch /tmp/ab_doc_canary)]" required && echo accepted || echo rejected
   ```

   Output (executed; the WARN goes to stderr):

   ```text
   [schema] WARN: field name rejected (allowed: [A-Za-z_][A-Za-z0-9_.-]): evil[$(touch /tmp/ab_doc_canary)]
   rejected
   ```

2. **Default values are stored literally, never evaluated.** Before 2.3.10 a
   default like `default:$(echo PWNED)` executed the command substitution
   during `validate` (confirmed by canary). It is now stored as plain text.

   ```bash
   ab::schema::new "sec2"
   ab::schema::field "sec2" "greeting" "default:\$(echo PWNED)"
   declare -A d=()
   ab::schema::validate "sec2" d
   echo "stored literally: [${d[greeting]}]"
   ```

   Output (executed):

   ```text
   stored literally: [$(echo PWNED)]
   ```

3. **Array-name arguments are gated.** `validate` and `coerce` take the *name*
   of the caller's array; it must be a strict shell identifier
   (`^[A-Za-z_][A-Za-z0-9_]*$`, same contract as `ab::queue::to_array`).
   Anything else fails loudly with rc=1 instead of an aborting
   "bad substitution" error under `set -e`.

   ```bash
   ab::schema::new "sec3"
   ab::schema::field "sec3" "k" required
   declare -A data=([k]="v")
   ab::schema::validate "sec3" "not a name" && echo accepted || echo "rc=$? (clean failure, caller alive)"
   ```

   Output (executed; the WARN goes to stderr):

   ```text
   [schema] WARN: validate rejected unsafe array name: not a name
   rc=1 (clean failure, caller alive)
   ```

---

## Production Example: CLI Input Validation

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # optional: silence the bundled example plugin banner
source astrabash.sh
ab::import schema log

ab::schema::new "deploy_params"
ab::schema::field "deploy_params" "env"      "required" "pattern:^(production|staging|dev)$"
ab::schema::field "deploy_params" "version"  "required" "pattern:^v[0-9]+\.[0-9]+\.[0-9]+$"
ab::schema::field "deploy_params" "replicas" "default:3" "type:int" "min:1" "max:20"
ab::schema::field "deploy_params" "dry_run"  "default:false" "type:bool"

declare -A params=([env]="production" [version]="v1.4.2")
if ab::schema::validate "deploy_params" params; then
  ab::log::info "Parameters valid — replicas default: ${params[replicas]}, dry_run: ${params[dry_run]}"
else
  ab::schema::errors "deploy_params" | while IFS= read -r e; do
    ab::log::error "  - ${e}"
  done
  exit 1
fi
```

Output (executed):

```text
2026-12-13T21:18:52 INFO Parameters valid — replicas default: 3, dry_run: false
```

An invalid input prints each accumulated error and lets you exit 1:

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # optional: silence the bundled example plugin banner
source astrabash.sh
ab::import schema log

ab::schema::new "deploy_params"
ab::schema::field "deploy_params" "env"     "required" "pattern:^(production|staging|dev)$"
ab::schema::field "deploy_params" "version" "required" "pattern:^v[0-9]+\.[0-9]+\.[0-9]+$"

declare -A params=([env]="production" [version]="1.4.2")   # missing the leading v
if ab::schema::validate "deploy_params" params; then
  ab::log::info "valid"
else
  ab::schema::errors "deploy_params" | while IFS= read -r e; do
    ab::log::error "  - ${e}"
  done
  exit 1
fi
```

Output (executed):

```text
2026-12-13T21:23:37 ERROR   - version: '1.4.2' does not match '^v[0-9]+\.[0-9]+\.[0-9]+$'
```

---

## FAQ / Gotchas

- **Why does `validate` take an array *name*?** Bash cannot pass associative
  arrays by value. Pass the name (`ab::schema::validate "user" alice`), and
  the function writes defaults back **into your array** via `printf -v`.
- **Why did my last field not get coerced / described?** That was a real bug
  before 2.3.10: the internal `printf '%s'` dropped the final line of the
  field list. Fixed — every field is now processed (regression-tested).
- **Why did an array named `ok` break `validate` under `set -u`?** Also real,
  also fixed in 2.3.10: internal locals were named `ok`/`val`/`fname` and
  shadowed the caller's variables. Internal names are now `_ab_sch_`-prefixed.
- **`min`/`max` are ignored for non-numeric values.** The comparison only runs
  when the value matches `^-?[0-9]+$`; combine with `type:int` or
  `pattern:` to enforce numeric-ness.
- **Where is `ab::schema::define`?** Nowhere — it never existed. Fields are
  created with `ab::schema::new` + `ab::schema::field`. The same applies to
  `validate_strict`, `extend` and `apply_defaults` (defaults are applied by
  `validate` itself).

---

## See Also

- [validate module](validate.md) — individual value validation helpers
- [env module](env.md) — environment variable management (`validate_env` pairs well with it)
- [json module](json.md) — JSON parsing (convert JSON to an assoc array, then validate)
- [accuracy audit](../accuracy-audit.md) — how this page was verified
