# str — String Processing

**العربية | [Arabic](str.ar.md)**

The `str` module is pure-bash string work: trimming, case conversion,
measurement, search, replacement, padding, split/join, a tiny `{{VAR}}`
template engine, and ANSI stripping. Everything runs on parameter expansion
and builtins — zero subprocesses in the hot paths, so it is safe to call
inside loops.

```bash
ab::import str
```

> **Accuracy note (2026-12-14, AstraBash 2.3.9).** This page documents the
> **real** `str` API — all **32** exported functions, every example executed
> before publication. This page previously documented a fictional API
> (`ab::str::length`, `ab::str::capitalize`, `ab::str::char_at`,
> `ab::str::collapse`, `ab::str::html_escape`, `ab::str::lines`,
> `ab::str::remove`, `ab::str::split_into`, `ab::str::trim_left`,
> `ab::str::trim_right`, `ab::str::url_encode`, `ab::str::url_decode`,
> `ab::str::sprintf`, …) that does not exist — the real names are `len`,
> `title`, `substr`, `normalize_ws`, `split`, `trim`/`ltrim`/`rtrim`, and
> URL encoding lives in [`url`](url.md)/[`http`](http.md). See the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page.** Every printer writes to stdout — capture with
> `x="$(ab::str::lower "$s")"`. The argument is **positional**, not stdin:
> pass the string as `"$1"`-style argument, quoted. `split` is the one
> function that mutates: it fills an array variable *by name* in the
> current shell.

---

## Whitespace

### `ab::str::trim STRING`

Strip leading and trailing whitespace (spaces, tabs). Single pass, zero
subprocesses.

```bash
s="$(ab::str::trim '   hello world   ')"
echo "s=$s"   # → s=hello world
```

### `ab::str::ltrim STRING` / `ab::str::rtrim STRING`

Strip only the left / only the right side.

```bash
echo "$(ab::str::ltrim '   hello   ')"   # → hello   (trailing spaces kept)
echo "$(ab::str::rtrim '   hello   ')"   # →    hello (leading spaces kept)
```

### `ab::str::normalize_ws STRING`

Trim, then collapse every run of internal spaces to a single space.

```bash
echo "$(ab::str::normalize_ws '  too   many    spaces  ')"   # → too many spaces
```

---

## Case conversion

### `ab::str::upper STRING` / `ab::str::lower STRING`

Uppercase / lowercase (bash `${var^^}` / `${var,,}`, zsh equivalents).

```bash
echo "$(ab::str::upper 'hello World')"   # → HELLO WORLD
echo "$(ab::str::lower 'Hello WORLD')"   # → hello world
```

### `ab::str::title STRING`

Capitalize the first letter of every word.

```bash
echo "$(ab::str::title 'hello world bash')"   # → Hello World Bash
```

---

## Measurement

### `ab::str::len STRING`

Print the character count.

```bash
echo "$(ab::str::len 'hello')"   # → 5
```

### `ab::str::count STRING NEEDLE`

Print how many times NEEDLE occurs (non-overlapping).

```bash
echo "$(ab::str::count 'a-b-c-a-b' 'b')"    # → 2
echo "$(ab::str::count 'aaaa' 'aa')"        # → 2 (non-overlapping)
```

---

## Search

### `ab::str::contains STRING NEEDLE`

Predicate: does STRING contain NEEDLE anywhere?

```bash
ab::str::contains 'hello world' 'wor' && echo yes || echo no   # → yes
```

### `ab::str::starts_with STRING PREFIX` / `ab::str::ends_with STRING SUFFIX`

```bash
ab::str::starts_with 'hello world' 'hell' && echo yes || echo no   # → yes
ab::str::ends_with   'hello world' 'rld'  && echo yes || echo no   # → yes
```

### `ab::str::index_of STRING NEEDLE`

Print the 0-based index of the first occurrence, or `-1` when missing.

```bash
echo "$(ab::str::index_of 'hello world' 'world')"   # → 6
echo "$(ab::str::index_of 'hello world' 'xyz')"     # → -1
```

---

## Transformation

### `ab::str::replace STRING FROM TO`

Replace the **first** occurrence of FROM.

```bash
echo "$(ab::str::replace 'a-b-c' '-' '+')"   # → a+b-c
```

### `ab::str::replace_all STRING FROM TO`

Replace **every** occurrence of FROM.

```bash
echo "$(ab::str::replace_all 'a-b-c-d' '-' '+')"   # → a+b+c+d
```

### `ab::str::reverse STRING`

Reverse the characters.

```bash
echo "$(ab::str::reverse 'abcdef')"   # → fedcba
```

### `ab::str::substr STRING START [LENGTH]`

Substring from 0-based START; without LENGTH it runs to the end.

```bash
echo "$(ab::str::substr 'hello world' 6 5)"   # → world
echo "$(ab::str::substr 'hello world' 6)"     # → world
```

### `ab::str::truncate STRING [MAX] [SUFFIX]`

Cut STRING to MAX characters (default 80) appending SUFFIX (default `...`);
strings already short enough pass through unchanged.

```bash
echo "$(ab::str::truncate 'a very long sentence about bash frameworks' 20)"  # → a very long sente...
echo "$(ab::str::truncate 'short' 20)"                                       # → short
```

### `ab::str::slug STRING`

URL/filename-friendly slug: lowercase, non-alphanumerics → hyphen, spaces →
hyphen, trim edges. Note: runs of *both* a converted space and a converted
symbol can leave a double hyphen (verified behavior — the collapse pass
handles pairs, not triples):

```bash
echo "$(ab::str::slug 'Hello World Framework')"         # → hello-world-framework
echo "$(ab::str::slug '  Postgres Backup & Restore  ')" # → postgres-backup--restore
```

Pair with [`ab::validate::is_slug`](validate.md#abvalidateis_slug-string)
to check the result.

### `ab::str::indent STRING [LEVEL] [CHARS]`

Prefix every line with LEVEL copies of CHARS (default: two spaces).

```bash
printf '%s\n' "$(ab::str::indent 'line1
line2' 2)"
# →     line1
#     line2
```

### `ab::str::dedent STRING`

Remove the smallest common leading indentation from every line.

### `ab::str::strip_ansi STRING`

Remove all ANSI escape sequences (colors, cursor moves) — handy before
logging decorated output to a file.

```bash
plain="$(ab::str::strip_ansi "$(printf '\033[31mred\033[0m')")"
echo "plain=$plain"   # → plain=red
```

### `ab::str::repeat STRING COUNT`

Repeat STRING COUNT times.

```bash
echo "$(ab::str::repeat 'ab' 3)"   # → ababab
```

---

## Padding

### `ab::str::pad_left STRING WIDTH [CHAR]` / `ab::str::pad_right STRING WIDTH [CHAR]` / `ab::str::pad_center STRING WIDTH [CHAR]`

Pad to WIDTH (default char: space). Strings already ≥ WIDTH pass through.

```bash
echo "$(ab::str::pad_left '7' 3 '0')"      # → 007
echo "$(ab::str::pad_right 'ab' 5 '.')"    # → ab...
echo "$(ab::str::pad_center 'hi' 6 '-')"   # → --hi--
```

---

## Split and join

### `ab::str::split INPUT DELIMITER RESULT_ARRAY_NAME`

Split INPUT into the array named RESULT_ARRAY_NAME — **in place**, by name,
in the current shell (nameref). Works for multi-char delimiters on zsh and
single-char on bash.

```bash
ab::str::split 'a,b,c' ',' parts
echo "${parts[0]} ${parts[1]} ${parts[2]} (len=${#parts[@]})"   # → a b c (len=3)
```

### `ab::str::join DELIMITER ITEM...`

Join items with DELIMITER.

```bash
echo "$(ab::str::join ', ' one two three)"   # → one, two, three
```

---

## Checks and template

### `ab::str::is_empty STRING`

Predicate: empty string.

```bash
ab::str::is_empty ''  && echo yes || echo no   # → yes
ab::str::is_empty 'x' && echo yes || echo no   # → no
```

### `ab::str::is_numeric STRING`

Predicate: optional sign, digits, optional decimal part.

```bash
ab::str::is_numeric '3.14' && echo yes || echo no   # → yes
ab::str::is_numeric 'abc'  && echo yes || echo no   # → no
```

### `ab::str::is_alpha STRING`

Predicate: letters only.

```bash
ab::str::is_alpha 'Hello' && echo yes || echo no   # → yes
```

### `ab::str::template TEMPLATE [KEY=VALUE...]`

Expand `{{VAR}}` placeholders: explicit `KEY=VALUE` pairs first, then
remaining placeholders from the environment. The KEY must be a valid
identifier.

```bash
NAME="AstraBash"   # env value
echo "$(ab::str::template 'Hello {{NAME}}, welcome to {{CITY}}!' CITY='Riyadh')"
# → Hello AstraBash, welcome to Riyadh!
```

---

## Function inventory (all 32 exports)

| Function | Kind | Purpose |
| --- | --- | --- |
| `ab::str::trim` | printer | strip both ends |
| `ab::str::ltrim` | printer | strip left |
| `ab::str::rtrim` | printer | strip right |
| `ab::str::normalize_ws` | printer | trim + collapse spaces |
| `ab::str::upper` | printer | uppercase |
| `ab::str::lower` | printer | lowercase |
| `ab::str::title` | printer | capitalize words |
| `ab::str::len` | printer | length |
| `ab::str::count` | printer | occurrences |
| `ab::str::contains` | predicate | substring test |
| `ab::str::starts_with` | predicate | prefix test |
| `ab::str::ends_with` | predicate | suffix test |
| `ab::str::index_of` | printer | first index / -1 |
| `ab::str::replace` | printer | first replace |
| `ab::str::replace_all` | printer | global replace |
| `ab::str::reverse` | printer | reverse |
| `ab::str::substr` | printer | substring |
| `ab::str::truncate` | printer | cut + suffix |
| `ab::str::slug` | printer | slugify |
| `ab::str::indent` | printer | prefix lines |
| `ab::str::dedent` | printer | strip common indent |
| `ab::str::strip_ansi` | printer | remove escapes |
| `ab::str::repeat` | printer | repeat |
| `ab::str::pad_left` | printer | left-pad |
| `ab::str::pad_right` | printer | right-pad |
| `ab::str::pad_center` | printer | center-pad |
| `ab::str::split` | mutator (by name) | fill array |
| `ab::str::join` | printer | join items |
| `ab::str::is_empty` | predicate | empty test |
| `ab::str::is_numeric` | predicate | numeric shape |
| `ab::str::is_alpha` | predicate | letters only |
| `ab::str::template` | printer | `{{VAR}}` expansion |

---

## Related modules

- [`arr`](arr.md) — array operations once strings become arrays.
- [`validate`](validate.md) — stronger format validation (email, URL, UUID, …).
- [`fmt`](fmt.md) — visual formatting (tables, boxes, alignment).
- [`url`](url.md) — percent-encoding and URL parsing.
