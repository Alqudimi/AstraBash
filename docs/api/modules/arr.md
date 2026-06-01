# arr — Array Utilities

The `arr` module provides array manipulation: filtering, mapping, sorting, searching, set operations, and transformation.

```bash
ab::import arr
```

---

## Basic Operations

### `ab::arr::length ARRAY_VAR`

Print array length.

```bash
declare -a ITEMS=("a" "b" "c")
ab::arr::length ITEMS   # → 3
```

### `ab::arr::push ARRAY_VAR VALUE...`

Append one or more values.

```bash
ab::arr::push ITEMS "d" "e"
```

### `ab::arr::pop ARRAY_VAR`

Remove and print the last element.

```bash
LAST="$(ab::arr::pop ITEMS)"
```

### `ab::arr::shift ARRAY_VAR`

Remove and print the first element.

```bash
FIRST="$(ab::arr::shift ITEMS)"
```

### `ab::arr::get ARRAY_VAR INDEX`

Get element by 0-based index (supports negative indexing from end).

```bash
ab::arr::get ITEMS 0    # → first element
ab::arr::get ITEMS -1   # → last element
```

### `ab::arr::set ARRAY_VAR INDEX VALUE`

Set element at index.

```bash
ab::arr::set ITEMS 0 "new_first"
```

---

## Search

### `ab::arr::contains ARRAY_VAR VALUE`

Exit 0 if VALUE is in the array.

```bash
FRUITS=("apple" "banana" "cherry")
ab::arr::contains FRUITS "banana"  # → 0 (true)
ab::arr::contains FRUITS "grape"   # → 1 (false)
```

### `ab::arr::index_of ARRAY_VAR VALUE`

Print the first index of VALUE, or -1 if not found.

```bash
ab::arr::index_of FRUITS "banana"  # → 1
ab::arr::index_of FRUITS "grape"   # → -1
```

### `ab::arr::find ARRAY_VAR PREDICATE_FUNCTION`

Print the first element matching PREDICATE_FUNCTION.

```bash
is_long() { [[ "${#1}" -gt 5 ]]; }
ab::arr::find FRUITS is_long  # → banana
```

---

## Transformation

### `ab::arr::map ARRAY_VAR FUNCTION`

Apply FUNCTION to each element. Prints transformed elements line by line.

```bash
to_upper() { ab::str::upper "$1"; }
ab::arr::map FRUITS to_upper
# → APPLE
# → BANANA
# → CHERRY
```

### `ab::arr::map_into ARRAY_VAR FUNCTION OUT_ARRAY_VAR`

Map into a new array variable.

```bash
ab::arr::map_into FRUITS to_upper UPPER_FRUITS
printf '%s\n' "${UPPER_FRUITS[@]}"
```

### `ab::arr::filter ARRAY_VAR PREDICATE_FUNCTION`

Print elements matching PREDICATE_FUNCTION.

```bash
is_long() { [[ "${#1}" -gt 5 ]]; }
ab::arr::filter FRUITS is_long   # → banana, cherry
```

### `ab::arr::filter_into ARRAY_VAR PREDICATE_FUNCTION OUT_ARRAY_VAR`

Filter into a new array variable.

```bash
ab::arr::filter_into FRUITS is_long LONG_FRUITS
```

### `ab::arr::reduce ARRAY_VAR FUNCTION INITIAL`

Reduce array to a single value.

```bash
add() { printf '%d' "$(( $1 + $2 ))"; }
NUMS=(1 2 3 4 5)
ab::arr::reduce NUMS add 0   # → 15

max() { [[ "$1" -ge "$2" ]] && printf '%d' "$1" || printf '%d' "$2"; }
ab::arr::reduce NUMS max 0   # → 5
```

### `ab::arr::each ARRAY_VAR FUNCTION`

Call FUNCTION for each element (no output collection).

```bash
print_item() { ab::log::info "  - $1"; }
ab::arr::each FRUITS print_item
```

---

## Sorting

### `ab::arr::sort ARRAY_VAR`

Sort elements alphabetically in place.

```bash
ITEMS=("banana" "apple" "cherry")
ab::arr::sort ITEMS
printf '%s\n' "${ITEMS[@]}"
# → apple
# → banana
# → cherry
```

### `ab::arr::sort_desc ARRAY_VAR`

Sort in reverse alphabetical order.

### `ab::arr::sort_num ARRAY_VAR`

Numeric sort.

```bash
NUMS=(10 2 30 5)
ab::arr::sort_num NUMS
printf '%s\n' "${NUMS[@]}"
# → 2
# → 5
# → 10
# → 30
```

### `ab::arr::sort_by ARRAY_VAR KEY_FUNCTION`

Sort by a computed key.

```bash
by_length() { printf '%d' "${#1}"; }
ab::arr::sort_by FRUITS by_length
# → apple (5)
# → banana (6)
# → cherry (6)
```

---

## Set Operations

### `ab::arr::unique ARRAY_VAR`

Remove duplicate elements (preserves order).

```bash
VALS=("a" "b" "a" "c" "b")
ab::arr::unique VALS
printf '%s\n' "${VALS[@]}"
# → a b c
```

### `ab::arr::union ARRAY_VAR_A ARRAY_VAR_B`

Print all unique elements from both arrays.

```bash
A=("a" "b" "c")
B=("b" "c" "d")
ab::arr::union A B   # → a b c d
```

### `ab::arr::intersect ARRAY_VAR_A ARRAY_VAR_B`

Print elements present in both arrays.

```bash
ab::arr::intersect A B   # → b c
```

### `ab::arr::diff ARRAY_VAR_A ARRAY_VAR_B`

Print elements in A but not in B.

```bash
ab::arr::diff A B   # → a
```

---

## Slicing

### `ab::arr::slice ARRAY_VAR START [END]`

Print elements from START to END (0-based, exclusive END).

```bash
ITEMS=("a" "b" "c" "d" "e")
ab::arr::slice ITEMS 1 4   # → b c d
ab::arr::slice ITEMS 2     # → c d e (to end)
```

### `ab::arr::first ARRAY_VAR [N]`

Print first N elements (default: 1).

```bash
ab::arr::first ITEMS 3   # → a b c
```

### `ab::arr::last ARRAY_VAR [N]`

Print last N elements (default: 1).

```bash
ab::arr::last ITEMS 2   # → d e
```

### `ab::arr::reverse ARRAY_VAR`

Reverse elements in place.

```bash
ab::arr::reverse ITEMS
printf '%s\n' "${ITEMS[@]}"  # → e d c b a
```

---

## Joining and Splitting

### `ab::arr::join ARRAY_VAR DELIMITER`

Join array elements into a single string.

```bash
PARTS=("usr" "local" "bin")
ab::arr::join PARTS "/"   # → usr/local/bin

WORDS=("hello" "world")
ab::arr::join WORDS ", "  # → hello, world
```

### `ab::arr::to_lines ARRAY_VAR`

Print each element on its own line.

```bash
ab::arr::to_lines FRUITS
# → apple
# → banana
# → cherry
```

---

## Statistics

### `ab::arr::sum ARRAY_VAR`

Sum all numeric elements.

```bash
NUMS=(1 2 3 4 5)
ab::arr::sum NUMS   # → 15
```

### `ab::arr::min ARRAY_VAR`

Print minimum numeric value.

### `ab::arr::max ARRAY_VAR`

Print maximum numeric value.

### `ab::arr::avg ARRAY_VAR`

Print average of numeric elements.

---

## Production Example: Batch File Processor

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import arr log file str

# Collect files
declare -a ALL_FILES
mapfile -t ALL_FILES < <(find /data -name "*.csv")

# Filter out empty files
is_nonempty() { [[ "$(wc -l < "$1")" -gt 1 ]]; }
ab::arr::filter_into ALL_FILES is_nonempty FILES

# Sort by name
ab::arr::sort FILES

ab::log::info "Processing $(ab::arr::length FILES) non-empty CSV files"

# Process each
process_csv() {
  local f="$1"
  ab::log::info "  → $(basename "${f}"): $(wc -l < "${f}") rows"
}
ab::arr::each FILES process_csv

# Get unique directories
get_dir() { dirname "$1"; }
declare -a DIRS
ab::arr::map_into FILES get_dir DIRS
ab::arr::unique DIRS

ab::log::info "Directories: $(ab::arr::length DIRS)"
ab::arr::to_lines DIRS | while IFS= read -r dir; do
  ab::log::info "  ${dir}"
done
```

---

## See Also

- [str module](str.md) — string operations (often used together with arr)
- [task module](../index.md#task) — parallel processing of array items
- [math module](math.md) — numeric operations on array elements
