# validate — Input Validation

**العربية | [Arabic](validate.ar.md)**

The `validate` module gives you 34 composable, typed validators for user
input, config values and CLI arguments. All validators are **pure
predicates**: they return 0 (pass) or 1 (fail) and never print, so they
compose naturally with `if`, `&&` and `||`. On top of the predicates sit
three combinators — `all`, `any`, and `assert` (which throws a typed error
on failure). Everything is pure shell regex: zero external tools.

```bash
ab::import validate
```

> **Accuracy note (2026-12-14, AstraBash 2.3.9).** This page documents the
> **real** `validate` API — all **35** exported functions, every example
> executed before publication. This page previously documented a fictional
> fluent-API (`ab::validate::begin`, `ab::validate::field`,
> `ab::validate::errors`, `ab::validate::ok`, `ab::validate::none`,
> `ab::validate::email`, `ab::validate::url`, …) that does not exist — the
> real names are `is_email`, `is_url`, and so on, and there is no builder
> object: you call plain functions. See the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page.** Predicates: `if ab::validate::is_email "$x";
> then …; fi`. Combinators take *validator names* (without the
> `ab::validate::` prefix) as arguments. `assert` aborts with a typed error
> unless you catch it — see its section.

---

## Format validators

### `ab::validate::is_email STRING`

RFC-style email check (local@domain.tld, TLD ≥ 2 chars).

```bash
ab::validate::is_email 'user@example.com' && echo ok || echo bad   # → ok
ab::validate::is_email 'not-an-email'     && echo ok || echo bad   # → bad
```

### `ab::validate::is_url STRING`

Matches `http`, `https` and `ftp` URLs with any allowed URL characters.

```bash
ab::validate::is_url 'https://github.com/Alqudimi/AstraBash' && echo ok || echo bad  # → ok
ab::validate::is_url 'ftp://files.example.org/pub'           && echo ok || echo bad  # → ok
ab::validate::is_url 'github.com/Alqudimi'                   && echo ok || echo bad  # → bad (no scheme)
```

### `ab::validate::is_ipv4 STRING`

Dotted quad with each octet ≤ 255.

```bash
ab::validate::is_ipv4 '192.168.1.10' && echo ok || echo bad   # → ok
ab::validate::is_ipv4 '999.1.1.1'    && echo ok || echo bad   # → bad
```

### `ab::validate::is_ipv6 STRING`

Accepts full (8 groups) and compressed (`::`) forms.

```bash
ab::validate::is_ipv6 '::1'    && echo ok || echo bad   # → ok
ab::validate::is_ipv6 'nope'   && echo ok || echo bad   # → bad
```

### `ab::validate::is_cidr STRING`

IPv4 CIDR notation — valid IPv4 part plus prefix `/0`–`/32`.

```bash
ab::validate::is_cidr '10.0.0.0/8'   && echo ok || echo bad   # → ok
ab::validate::is_cidr '10.0.0.0/33'  && echo ok || echo bad   # → bad
```

### `ab::validate::is_port STRING`

Valid TCP/UDP port: integer 1–65535.

```bash
ab::validate::is_port '8080'  && echo ok || echo bad   # → ok
ab::validate::is_port '70000' && echo ok || echo bad   # → bad
```

### `ab::validate::is_hostname STRING`

RFC 1123 hostname (labels ≤ 63 chars, total ≤ 253).

```bash
ab::validate::is_hostname 'api.example.com' && echo ok || echo bad   # → ok
```

### `ab::validate::is_date STRING [FORMAT]`

Date-format check — `iso` (default): `YYYY-MM-DD`; `us`: `MM/DD/YYYY`;
`eu`: `DD.MM.YYYY`.

```bash
ab::validate::is_date '2026-12-14'          && echo ok || echo bad   # → ok
ab::validate::is_date '12/14/2026' us       && echo ok || echo bad   # → ok
ab::validate::is_date '14.12.2026' eu       && echo ok || echo bad   # → ok
```

### `ab::validate::is_time STRING`

24-hour clock: `HH:MM` or `HH:MM:SS`.

```bash
ab::validate::is_time '23:59' && echo ok || echo bad   # → ok
ab::validate::is_time '24:00' && echo ok || echo bad   # → bad
```

---

## Type validators

### `ab::validate::is_integer STRING`

Decimal integer, optionally negative.

```bash
ab::validate::is_integer '-42' && echo ok || echo bad   # → ok
ab::validate::is_integer '4.5' && echo ok || echo bad   # → bad
```

### `ab::validate::is_positive_integer STRING`

Integer ≥ 1 (no sign, no zero).

```bash
ab::validate::is_positive_integer '7'  && echo ok || echo bad   # → ok
ab::validate::is_positive_integer '0'  && echo ok || echo bad   # → bad
```

### `ab::validate::is_float STRING`

Integer or decimal, optional sign and scientific notation (`1e5`).

```bash
ab::validate::is_float '3.14'  && echo ok || echo bad   # → ok
ab::validate::is_float '2e-3'  && echo ok || echo bad   # → ok
```

### `ab::validate::is_numeric STRING`

Integer **or** float (thin wrapper over the two above).

```bash
ab::validate::is_numeric '2.5' && echo ok || echo bad   # → ok
ab::validate::is_numeric 'abc' && echo ok || echo bad   # → bad
```

### `ab::validate::is_alpha STRING` / `ab::validate::is_alphanumeric STRING`

Letters only / letters+digits only.

```bash
ab::validate::is_alpha        'abcXyz' && echo ok || echo bad   # → ok
ab::validate::is_alphanumeric 'abc123' && echo ok || echo bad   # → ok
```

### `ab::validate::is_hex STRING`

Hexadecimal digits, with or without `0x` prefix.

```bash
ab::validate::is_hex '0xFF'      && echo ok || echo bad   # → ok
ab::validate::is_hex 'deadbeef'  && echo ok || echo bad   # → ok
```

### `ab::validate::is_base64 STRING`

Base64 alphabet with correct `=` padding (length multiple of 4).

```bash
ab::validate::is_base64 'aGVsbG8='     && echo ok || echo bad   # → ok
ab::validate::is_base64 'not base64!!' && echo ok || echo bad   # → bad
```

### `ab::validate::is_uuid STRING`

UUID v1–v5 shape (8-4-4-4-12 hex, case-insensitive). Pair it with
[`ab::crypto::uuid`](crypto.md) to generate one:

```bash
u="$(ab::crypto::uuid)"   # → 6fb09df7-ed41-4a66-916e-b734fed9b2ee
ab::validate::is_uuid "$u" && echo ok || echo bad               # → ok
ab::validate::is_uuid '123e4567-e89b-12d3-a456-426614174000' && echo ok || echo bad  # → ok
```

### `ab::validate::is_semver STRING`

Semantic version, optional leading `v`, prerelease and build metadata.

```bash
ab::validate::is_semver '2.3.9'         && echo ok || echo bad   # → ok
ab::validate::is_semver 'v1.0.0-beta.1' && echo ok || echo bad   # → ok
```

### `ab::validate::is_slug STRING`

URL/filename-safe slug: lowercase alphanumeric and hyphens, no
leading/trailing hyphen.

```bash
ab::validate::is_slug 'bash-framework'  && echo ok || echo bad   # → ok
ab::validate::is_slug '-bad-slug-'      && echo ok || echo bad   # → bad
```

---

## Length and content guards

### `ab::validate::not_empty STRING`

True when STRING is non-empty.

```bash
ab::validate::not_empty 'x'  && echo ok || echo bad   # → ok
ab::validate::not_empty ''   && echo ok || echo bad   # → bad
```

### `ab::validate::min_len STRING MIN` / `ab::validate::max_len STRING MAX` / `ab::validate::exact_len STRING LEN`

Character-count guards.

```bash
ab::validate::min_len   'hello' 3  && echo ok || echo bad   # → ok
ab::validate::max_len   'hello' 10 && echo ok || echo bad   # → ok
ab::validate::exact_len 'hello' 5  && echo ok || echo bad   # → ok
```

### `ab::validate::matches STRING REGEX` / `ab::validate::not_matches STRING REGEX`

Run an ERE regex against STRING (the regex is passed unquoted so it stays
regex — quote only the string).

```bash
ab::validate::matches    'abc123' '^[a-z]+[0-9]+$' && echo ok || echo bad   # → ok
ab::validate::not_matches 'abc'    '^[0-9]+$'      && echo ok || echo bad   # → ok
```

### `ab::validate::one_of STRING VALUE...` / `ab::validate::not_one_of STRING VALUE...`

Membership test against an explicit list.

```bash
ab::validate::one_of     'prod' dev staging prod && echo ok || echo bad   # → ok
ab::validate::not_one_of 'qa'   dev staging prod && echo ok || echo bad   # → ok
```

### `ab::validate::in_range NUMBER MIN MAX`

Numeric range check (integers and floats, inclusive), via `awk`.

```bash
ab::validate::in_range '50'  1 100 && echo ok || echo bad   # → ok
ab::validate::in_range '150' 1 100 && echo ok || echo bad   # → bad
```

---

## Filesystem validators

### `ab::validate::is_file` / `ab::validate::is_dir` / `ab::validate::is_executable`

Thin, readable wrappers over `-f`, `-d`, `-x`.

```bash
ab::validate::is_file        '/etc/hostname' && echo ok || echo bad   # → ok
ab::validate::is_dir         '/etc'          && echo ok || echo bad   # → ok
ab::validate::is_executable  '/bin/ls'       && echo ok || echo bad   # → ok
```

---

## Combinators

### `ab::validate::all VALUE VALIDATOR...`

Pass only when **every** validator passes. Pass validator *names* (no
prefix); each receives VALUE. Validators that need extra args cannot be
used here.

```bash
ab::validate::all 'abc123' is_alphanumeric not_empty && echo ok || echo bad   # → ok
ab::validate::all 'abc123' is_alpha not_empty        && echo ok || echo bad   # → bad (is_alpha rejects digits)
```

### `ab::validate::any VALUE VALIDATOR...`

Pass when **at least one** validator passes.

```bash
ab::validate::any 'xyz' is_alpha is_numeric is_alphanumeric && echo ok || echo bad   # → ok
```

### `ab::validate::assert VALUE VALIDATOR [ARGS...] [--msg MESSAGE]`

Run one validator and **throw a typed error** on failure: error code
`ERR_INVALID_ARGS`, message on stderr, return 1. Use it at input
boundaries — the failure is loud, unlike the silent predicates. The error
is catchable by the framework's error plugin layer.

```bash
ab::validate::assert 'user@example.com' is_email   # passes silently, rc 0
ab::validate::assert 'not-an-email' is_email --msg 'Signup email is invalid'
# stderr → [ERROR] ERR_INVALID_ARGS: Signup email is invalid
# rc     → 1
```

A typical input boundary:

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import validate

port="${1:-}"
if ! ab::validate::is_port "$port"; then
  ab::validate::assert "$port" is_port --msg "Invalid port: '$port'"
fi
echo "connecting to port $port …"
```

---

## Function inventory (all 35 exports)

| Function | Kind | Checks |
| --- | --- | --- |
| `ab::validate::is_email` | predicate | email shape |
| `ab::validate::is_url` | predicate | http/https/ftp URL |
| `ab::validate::is_ipv4` | predicate | dotted quad ≤ 255 |
| `ab::validate::is_ipv6` | predicate | full/compressed IPv6 |
| `ab::validate::is_cidr` | predicate | IPv4 CIDR /0–/32 |
| `ab::validate::is_port` | predicate | 1–65535 |
| `ab::validate::is_hostname` | predicate | RFC 1123 |
| `ab::validate::is_date` | predicate | iso/us/eu formats |
| `ab::validate::is_time` | predicate | HH:MM(:SS) 24h |
| `ab::validate::is_integer` | predicate | signed integer |
| `ab::validate::is_positive_integer` | predicate | integer ≥ 1 |
| `ab::validate::is_float` | predicate | int/float/scientific |
| `ab::validate::is_numeric` | predicate | integer or float |
| `ab::validate::is_alpha` | predicate | letters only |
| `ab::validate::is_alphanumeric` | predicate | letters+digits |
| `ab::validate::is_hex` | predicate | hex digits |
| `ab::validate::is_base64` | predicate | base64 + padding |
| `ab::validate::is_uuid` | predicate | UUID shape |
| `ab::validate::is_semver` | predicate | semver |
| `ab::validate::is_slug` | predicate | slug shape |
| `ab::validate::not_empty` | predicate | non-empty |
| `ab::validate::min_len` | predicate | length ≥ MIN |
| `ab::validate::max_len` | predicate | length ≤ MAX |
| `ab::validate::exact_len` | predicate | length == LEN |
| `ab::validate::matches` | predicate | ERE match |
| `ab::validate::not_matches` | predicate | no ERE match |
| `ab::validate::one_of` | predicate | in list |
| `ab::validate::not_one_of` | predicate | not in list |
| `ab::validate::in_range` | predicate | MIN ≤ n ≤ MAX |
| `ab::validate::is_file` | predicate | `-f` |
| `ab::validate::is_dir` | predicate | `-d` |
| `ab::validate::is_executable` | predicate | `-x` |
| `ab::validate::all` | combinator | all pass |
| `ab::validate::any` | combinator | one passes |
| `ab::validate::assert` | combinator | throw on fail |

---

## Related modules

- [`crypto`](crypto.md) — generate the UUIDs/keys you then validate.
- [`cli`](cli.md) — parse CLI args, then validate each with this module.
- [`json`](json.md) — validate JSON documents (`ab::json::validate`).
- [`error`](../../reference/error-codes.md) — how thrown errors (`assert`) surface and are caught.
