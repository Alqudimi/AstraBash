# arr — Array Utilities

The `arr` module provides pure-bash array manipulation: queries, in-place mutation, slicing, sorting, joining/splitting, functional helpers (filter/map/reduce), set operations, and misc utilities.

```bash
ab::import arr
```

> **How to read this page.** Functions that take an *array variable name*
> mutate that array **in place** in the current shell. Functions that
> "print" write their result to stdout (capture with `x="$(...)"`).
> **In-place changes are lost if you call the function inside a command
> substitution** — `sorted=($(ab::arr::sort A))` runs in a subshell and
> discards the mutation; call `ab::arr::sort A` directly instead.

> **Security contract (v2.3.11).** Every public function below takes an
> *array variable NAME* that is expanded inside an `eval` string. Names are
> gated to strict shell identifiers `^[A-Za-z_][A-Za-z0-9_]*$` — a name
> containing `$()`, backticks, quotes or brackets previously executed
> arbitrary commands (canary-confirmed; fixed 2026-12-15). A rejected name
> prints `[arr] WARN: rejected unsafe array name: …` to stderr and returns
> rc=1 without touching anything. Subscript arguments (`slice` start/length,
> `splice` start/count, `chunk` size) must be integers — `chunk` size must
> be ≥ 1 (size 0 previously looped forever); `slice` accepts negative
> starts (counting from the end) but rejects negative lengths.

---

## Query

### `ab::arr::contains ARRAY_VAR VALUE`

Return 0 if VALUE is an element, 1 otherwise.

```bash
FRUITS=(apple banana cherry)
ab::arr::contains FRUITS banana && echo "yes"   # → yes
```

### `ab::arr::index_of ARRAY_VAR VALUE`

Print the 0-based index of the first occurrence, or `-1` when missing
(always rc 0).

```bash
ab::arr::index_of FRUITS cherry   # → 2
ab::arr::index_of FRUITS kiwi     # → -1
```

### `ab::arr::count ARRAY_VAR`

Print the number of elements.

```bash
ab::arr::count FRUITS   # → 3
```

### `ab::arr::first ARRAY_VAR` / `ab::arr::last ARRAY_VAR`

Print the first / last element (empty output for an empty array).

```bash
ab::arr::first FRUITS   # → apple
ab::arr::last FRUITS    # → cherry
```

---

## Mutation (in place)

### `ab::arr::push ARRAY_VAR VALUE`

Append VALUE.

```bash
ab::arr::push FRUITS kiwi   # FRUITS=(apple banana cherry kiwi)
```

### `ab::arr::pop ARRAY_VAR`

Remove the last element.

```bash
ab::arr::pop FRUITS   # FRUITS=(apple banana cherry)
```

### `ab::arr::shift ARRAY_VAR` / `ab::arr::unshift ARRAY_VAR VALUE`

Remove the first element / prepend VALUE.

```bash
ab::arr::shift FRUITS          # FRUITS=(banana cherry)
ab::arr::unshift FRUITS apple  # FRUITS=(apple banana cherry)
```

### `ab::arr::reverse ARRAY_VAR`

Reverse the element order.

```bash
ab::arr::reverse FRUITS   # FRUITS=(cherry banana apple)
```

### `ab::arr::unique ARRAY_VAR`

Keep the first occurrence of every distinct element, preserving order.

```bash
TAGS=(a b a c b)
ab::arr::unique TAGS      # TAGS=(a b c)
```

### `ab::arr::flatten ARRAY_VAR`

Split every element on whitespace (unquoted word splitting) and collect
all words as elements — a shallow flatten of string elements.

```bash
NESTED=("p q" "r s")
ab::arr::flatten NESTED   # NESTED=(p q r s)
```

---

## Slice / splice

### `ab::arr::slice ARRAY_VAR START [LENGTH]`

Print elements from START, up to LENGTH of them (all remaining when
omitted). Prints one element per line.

```bash
NUMS=(0 1 2 3 4)
ab::arr::slice NUMS 1 2   # → 1
                          # → 2
ab::arr::slice NUMS 2     # → 2
                          # → 3
                          # → 4
```

### `ab::arr::splice ARRAY_VAR START DELETE_COUNT [VALUE...]`

In place: remove DELETE_COUNT elements at START and insert the
remaining VALUEs there.

```bash
A=(1 2 3 4 5)
ab::arr::splice A 1 2 X Y   # A=(1 X Y 4 5)
```

---

## Sorting (in place)

> **Since 2.3.9** the sort family preserves every element. Previously a
> single `read -ra` captured only the first line and silently dropped
> the rest — `(banana apple cherry)` sorted down to `(apple)`.

### `ab::arr::sort ARRAY_VAR`

Ascending lexicographic sort.

```bash
S=(banana apple cherry)
ab::arr::sort S   # S=(apple banana cherry)
```

### `ab::arr::sort_desc ARRAY_VAR`

Descending lexicographic sort.

```bash
ab::arr::sort_desc S   # S=(cherry banana apple)
```

### `ab::arr::sort_by ARRAY_VAR [MODE]`

Sort by MODE — not a key function. MODE is one of:

| MODE | Meaning |
|------|---------|
| `alpha` (default) | lexicographic ascending (same as `sort`) |
| `num` / `numeric` | numeric ascending (`sort -n`) |
| `rnum` | numeric descending (`sort -rn`) |

```bash
N=(30 10 20)
ab::arr::sort_by N num   # N=(10 20 30)
ab::arr::sort_by N rnum  # N=(30 20 10)
```

---

## Join / split

### `ab::arr::join ARRAY_VAR [DELIMITER]`

Print all elements joined by DELIMITER (default `,`).

```bash
JOIN_ARR=(a b c)
ab::arr::join JOIN_ARR ","     # → a,b,c
ab::arr::join JOIN_ARR " "     # → a b c
```

### `ab::arr::split INPUT [DELIMITER] ARRAY_VAR`

Split INPUT on DELIMITER (default space) into a new array. Empty fields
between delimiters are preserved; a trailing delimiter adds no trailing
empty element; empty input yields an empty array.

```bash
ab::arr::split "a b c" " " WORDS       # WORDS=(a b c)
ab::arr::split "x=1,y=2" "," PAIRS     # PAIRS=(x=1 y=2)
ab::arr::split "a,,b" "," WITH_EMPTY   # WITH_EMPTY=(a "" b)
```

---

## Functional — filter, map, reduce

All three take **function names** (not strings) as callbacks.

### `ab::arr::filter ARRAY_VAR PREDICATE_FUNCTION [RESULT_ARRAY_NAME]`

Keep elements for which PREDICATE_FUNCTION returns 0. Mutates the array
in place, or writes a separate array when RESULT_ARRAY_NAME is given.
A failing predicate simply means "not kept" — it never aborts.

```bash
is_long() { [[ "${#1}" -gt 5 ]]; }
FRUITS=(apple banana cherry kiwi)
ab::arr::filter FRUITS is_long   # FRUITS=(banana cherry)
```

### `ab::arr::map ARRAY_VAR FUNCTION [RESULT_ARRAY_NAME]`

Transform every element with FUNCTION (FUNCTION must print the new
value). Mutates in place, or writes a separate array when
RESULT_ARRAY_NAME is given.

```bash
to_upper() { ab::str::upper "$1"; }
ab::arr::map FRUITS to_upper   # FRUITS=(BANANA CHERRY)
```

> **Callback failure (since 2.3.9):** if FUNCTION fails (non-zero rc),
> `map` stops, assigns the elements mapped so far into the result array,
> and returns the callback's rc — it never aborts the caller under
> `set -e` (same contract as `ab::task::reduce`).

```bash
process() { printf '%s' "$1"; [[ "$1" != skip-me ]]; }
ITEMS=(ok skip-me never-reached)
ab::arr::map ITEMS process || printf 'callback failed with rc=%d\n' "$?"
# → callback failed with rc=1
# ITEMS now: ("ok" "")   — "never-reached" was never mapped
```

### `ab::arr::reduce ARRAY_VAR FUNCTION INITIAL`

Fold left with FUNCTION(accumulator, element); prints the final value.

```bash
add() { printf '%d' "$(( $1 + $2 ))"; }
NUMS=(1 2 3 4 5)
ab::arr::reduce NUMS add 0        # → 15

max() { [[ "$1" -ge "$2" ]] && printf '%d' "$1" || printf '%d' "$2"; }
ab::arr::reduce NUMS max 0        # → 5
```

> **Callback failure (since 2.3.9):** if FUNCTION fails, `reduce` prints
> the last accumulated value and returns the callback's rc — the caller
> is never aborted under `set -e`.

### `ab::arr::find ARRAY_VAR PREDICATE_FUNCTION`

Print the first element for which PREDICATE_FUNCTION returns 0 (rc 0);
return 1 when nothing matches.

```bash
is_odd() { (( $1 % 2 == 1 )); }
NUMS=(2 4 5 6)
ab::arr::find NUMS is_odd   # → 5
```

### `ab::arr::every ARRAY_VAR PREDICATE_FUNCTION` / `ab::arr::some ARRAY_VAR PREDICATE_FUNCTION`

`every` returns 0 when ALL elements match; `some` returns 0 when AT
LEAST ONE matches.

```bash
ab::arr::every NUMS is_odd || echo "not all odd"
ab::arr::some NUMS is_odd && echo "at least one odd"
```

---

## Set operations

All three write a RESULT array; the inputs are never modified.

### `ab::arr::intersect A B RESULT`

Elements present in both A and B (duplicates in A produce duplicates in
RESULT).

```bash
A=(a b c) B=(b c d)
ab::arr::intersect A B INTER   # INTER=(b c)
```

### `ab::arr::union A B RESULT`

All elements of A then B, deduplicated.

```bash
ab::arr::union A B UNI   # UNI=(a b c d)
```

### `ab::arr::diff A B RESULT`

Elements of A that do not appear in B.

```bash
ab::arr::diff A B DIF   # DIF=(a)
```

---

## Misc

### `ab::arr::chunk ARRAY_VAR SIZE`

Print elements in groups of SIZE, one group per line, space-joined.

```bash
G=(1 2 3 4 5)
ab::arr::chunk G 2
# → 1 2
# → 3 4
# → 5
```

### `ab::arr::zip A B`

Print pairwise `a b` lines for indices `0..min(len)-1`.

```bash
X=(a b) Y=(x y z)
ab::arr::zip X Y
# → a x
# → b y
```

### `ab::arr::shuffle ARRAY_VAR`

Random permutation, in place (Fisher–Yates over `$RANDOM`).

```bash
ab::arr::shuffle S
```

### `ab::arr::random ARRAY_VAR`

Print one random element.

```bash
PICK="$(ab::arr::random S)"
```

> **Since 2.3.9:** an empty array returns rc 1 with a warning instead of
> triggering a division-by-zero abort under `set -e`.

---

## Production Example: Batch File Processor

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import arr log str

# Collect files
declare -a ALL_FILES
mapfile -t ALL_FILES < <(find /data -name "*.csv")

# Keep only non-empty files (mutates in place)
is_nonempty() { [[ -s "$1" ]]; }
ab::arr::filter ALL_FILES is_nonempty FILES

# Sort by name, in place
ab::arr::sort FILES

ab::log::info "Processing $(ab::arr::count FILES) non-empty CSV files"

# Unique parent directories — map prints the new value per element
get_dir() { dirname "$1"; }
declare -a DIRS
ab::arr::map FILES get_dir DIRS
ab::arr::unique DIRS

# Single line, comma-separated
ab::log::info "Directories: $(ab::arr::join DIRS ", ")"

# Per-directory logging (each = plain loop over the array)
while IFS= read -r dir; do
  ab::log::info "  ${dir}"
done < <(printf '%s\n' "${DIRS[@]}")
```

---

## See Also

- [str module](str.md) — string operations (often used together with arr)
- [task module](task.md) — parallel processing of array items
- [math module](math.md) — numeric operations on array elements
