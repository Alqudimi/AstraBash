# str — String Utilities

The `str` module provides comprehensive string manipulation: trimming, case conversion, splitting, joining, searching, replacing, padding, and more.

```bash
ab::import str
```

---

## Whitespace

### `ab::str::trim STRING`

Remove leading and trailing whitespace.

```bash
ab::str::trim "  hello world  "   # → "hello world"
ab::str::trim $'\t  spaced\t'     # → "spaced"
ab::str::trim ""                  # → ""  (safe on empty)
```

### `ab::str::trim_left STRING`

Remove only leading whitespace.

### `ab::str::trim_right STRING`

Remove only trailing whitespace.

### `ab::str::collapse STRING`

Replace all runs of whitespace with a single space (then trim).

```bash
ab::str::collapse "hello   world   foo"  # → "hello world foo"
```

---

## Case

### `ab::str::upper STRING`

Convert to UPPERCASE.

```bash
ab::str::upper "hello World"   # → "HELLO WORLD"
```

### `ab::str::lower STRING`

Convert to lowercase.

```bash
ab::str::lower "Hello WORLD"   # → "hello world"
```

### `ab::str::title STRING`

Capitalize the first letter of each word.

```bash
ab::str::title "hello world"   # → "Hello World"
```

### `ab::str::capitalize STRING`

Capitalize only the first character.

```bash
ab::str::capitalize "hello world"   # → "Hello world"
```

---

## Search

### `ab::str::contains STRING SUBSTRING`

Exit 0 if STRING contains SUBSTRING.

```bash
ab::str::contains "hello world" "world" && echo "yes"
ab::str::contains "hello world" "xyz"   || echo "not found"
```

### `ab::str::starts_with STRING PREFIX`

Exit 0 if STRING starts with PREFIX.

```bash
ab::str::starts_with "hello" "hel"   # → 0 (true)
ab::str::starts_with "hello" "llo"   # → 1 (false)
```

### `ab::str::ends_with STRING SUFFIX`

Exit 0 if STRING ends with SUFFIX.

```bash
ab::str::ends_with "hello.sh" ".sh"   # → 0 (true)
```

### `ab::str::index_of STRING SUBSTRING`

Print the 0-based index of first occurrence, or -1 if not found.

```bash
ab::str::index_of "hello world" "world"  # → 6
ab::str::index_of "hello world" "xyz"    # → -1
```

### `ab::str::count STRING SUBSTRING`

Count non-overlapping occurrences.

```bash
ab::str::count "aababab" "ab"  # → 3
```

### `ab::str::matches STRING PATTERN`

Exit 0 if STRING matches the glob PATTERN.

```bash
ab::str::matches "file.txt" "*.txt"   # → 0 (true)
ab::str::matches "file.sh"  "*.txt"   # → 1 (false)
```

---

## Manipulation

### `ab::str::replace STRING OLD NEW`

Replace the first occurrence of OLD with NEW.

```bash
ab::str::replace "hello world" "world" "bash"  # → "hello bash"
```

### `ab::str::replace_all STRING OLD NEW`

Replace all occurrences.

```bash
ab::str::replace_all "a-b-c-d" "-" "_"  # → "a_b_c_d"
```

### `ab::str::remove STRING SUBSTRING`

Remove all occurrences of SUBSTRING.

```bash
ab::str::remove "hello world" "l"  # → "heo word"
```

### `ab::str::reverse STRING`

Reverse a string character by character.

```bash
ab::str::reverse "hello"  # → "olleh"
```

### `ab::str::repeat STRING N`

Repeat STRING N times.

```bash
ab::str::repeat "ab" 3   # → "ababab"
ab::str::repeat "-" 40   # → "----------------------------------------"
```

---

## Splitting and Joining

### `ab::str::split STRING DELIMITER`

Split STRING by DELIMITER. Prints each part on its own line.

```bash
ab::str::split "a,b,c,d" ","
# → a
# → b
# → c
# → d

# Capture into array
mapfile -t PARTS < <(ab::str::split "a:b:c" ":")
```

### `ab::str::split_into STRING DELIMITER ARRAY_VAR`

Split into a named array variable.

```bash
ab::str::split_into "one:two:three" ":" PARTS
printf '%s\n' "${PARTS[@]}"
```

### `ab::str::join DELIMITER ITEMS...`

Join ITEMS with DELIMITER.

```bash
ab::str::join ", " "alice" "bob" "carol"   # → "alice, bob, carol"
ab::str::join "/" "usr" "local" "bin"      # → "usr/local/bin"
```

### `ab::str::lines STRING`

Print each line of a multi-line string, line by line.

```bash
ab::str::lines "$(cat /etc/os-release)" | grep "^NAME"
```

---

## Padding and Alignment

### `ab::str::pad_right STRING LENGTH [CHAR]`

Right-pad STRING to LENGTH. Default fill character: space.

```bash
ab::str::pad_right "hi" 8        # → "hi      "
ab::str::pad_right "hi" 8 "*"    # → "hi******"
```

### `ab::str::pad_left STRING LENGTH [CHAR]`

Left-pad STRING to LENGTH.

```bash
ab::str::pad_left "42" 6 "0"   # → "000042"
```

### `ab::str::pad_center STRING LENGTH [CHAR]`

Center STRING within LENGTH.

```bash
ab::str::pad_center "hello" 11  # → "   hello   "
```

### `ab::str::truncate STRING LENGTH [SUFFIX]`

Truncate STRING to LENGTH, optionally adding SUFFIX.

```bash
ab::str::truncate "hello world" 8       # → "hello wo"
ab::str::truncate "hello world" 8 "..."  # → "hello..."
```

---

## Properties

### `ab::str::length STRING`

Print the string length.

```bash
ab::str::length "hello"   # → 5
ab::str::length ""        # → 0
```

### `ab::str::is_empty STRING`

Exit 0 if STRING is empty or only whitespace.

```bash
ab::str::is_empty ""      # → 0 (empty)
ab::str::is_empty "  "    # → 0 (whitespace only)
ab::str::is_empty "a"     # → 1 (not empty)
```

### `ab::str::is_numeric STRING`

Exit 0 if STRING is a valid integer or decimal number.

```bash
ab::str::is_numeric "42"      # → 0
ab::str::is_numeric "3.14"    # → 0
ab::str::is_numeric "12abc"   # → 1
```

### `ab::str::is_alpha STRING`

Exit 0 if STRING contains only letters.

### `ab::str::is_alnum STRING`

Exit 0 if STRING contains only letters and digits.

---

## Character Operations

### `ab::str::char_at STRING INDEX`

Get character at 0-based INDEX.

```bash
ab::str::char_at "hello" 0   # → h
ab::str::char_at "hello" 4   # → o
```

### `ab::str::substr STRING START [LENGTH]`

Extract substring starting at START (0-based), optionally limited to LENGTH.

```bash
ab::str::substr "hello world" 6      # → world
ab::str::substr "hello world" 0 5    # → hello
```

---

## Encoding

### `ab::str::url_encode STRING`

URL-percent-encode a string.

```bash
ab::str::url_encode "hello world & more"  # → hello%20world%20%26%20more
```

### `ab::str::url_decode STRING`

Decode a URL-percent-encoded string.

### `ab::str::html_escape STRING`

Escape HTML special characters (`< > & " '`).

```bash
ab::str::html_escape "<b>hello & world</b>"
# → &lt;b&gt;hello &amp; world&lt;/b&gt;
```

---

## Production Example: Slug Generator

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import str

make_slug() {
  local title="$1"
  local slug

  # Lowercase → replace spaces with hyphens → remove special chars
  slug="$(ab::str::lower "${title}")"
  slug="$(ab::str::replace_all "${slug}" " " "-")"
  # Remove everything except letters, digits, hyphens
  slug="${slug//[^a-z0-9-]/}"
  # Collapse multiple hyphens
  slug="$(ab::str::replace_all "${slug}" "--" "-")"
  slug="$(ab::str::trim "${slug}" "-")"  # trim leading/trailing hyphens

  printf '%s' "${slug}"
}

make_slug "Hello, World! This is AstraBash."   # → hello-world-this-is-astrabash
make_slug "  Multiple   Spaces  "              # → multiple-spaces
make_slug "Special!@#Characters$%^"            # → specialcharacters
```

---

## See Also

- [template module](template.md) — string templates with `{{variable}}` substitution
- [color module](color.md) — colored string formatting
- [format module](../index.md#format) — padding, number formatting
