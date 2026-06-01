# Tutorial 2: Arrays, Math, and Data Structures

This tutorial covers AstraBash's data manipulation modules: `arr`, `math`, `str`, and `store`.

**Prerequisites:** Completed [Tutorial 1](01-hello-astrabash.md)

**Time required:** ~25 minutes

---

## 2.1 — Arrays

Bash arrays can be tricky. The `arr` module provides a consistent, safe interface:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import arr log

# Create and populate an array
ab::arr::push fruits "apple" "banana" "cherry" "date"

# Get info
ab::log::info "Count: $(ab::arr::length fruits)"
ab::log::info "First: $(ab::arr::get fruits 0)"
ab::log::info "Last:  $(ab::arr::get fruits -1)"

# Iterate
ab::log::info "All fruits:"
ab::arr::each fruits printf '  - %s\n'

# Check membership
if ab::arr::contains fruits "banana"; then
  ab::log::success "banana is in the list"
fi

# Find index
idx="$(ab::arr::index_of fruits "cherry")"
ab::log::info "cherry is at index ${idx}"

# Pop (remove and return last)
last="$(ab::arr::pop fruits)"
ab::log::info "Popped: ${last}"
ab::log::info "Remaining: $(ab::arr::length fruits)"
```

---

## 2.2 — Transforming Arrays

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import arr str log

ab::arr::push words "hello" "WORLD" "  spaces  " "MiXeD"

# Map — apply a function to each element
ab::log::info "Uppercase:"
ab::arr::map words ab::str::upper

# Filter — keep only elements matching a condition
ab::arr::push numbers 1 2 3 4 5 6 7 8 9 10
ab::log::info "Even numbers:"
ab::arr::filter numbers "[[ \$(( item % 2 )) -eq 0 ]]"

# Sort
ab::arr::push names "Charlie" "Alice" "Bob" "David"
ab::arr::sort names
ab::log::info "Sorted: $(ab::arr::join names ', ')"

# Unique
ab::arr::push dupes "a" "b" "a" "c" "b" "d"
ab::arr::unique dupes
ab::log::info "Unique: $(ab::arr::join dupes ' ')"
```

---

## 2.3 — Math Operations

AstraBash's `math` module provides integer arithmetic with safe, portable functions:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import math log

# Basic operations
ab::log::info "10 + 20 + 30 = $(ab::math::add 10 20 30)"
ab::log::info "100 - 37 = $(ab::math::sub 100 37)"
ab::log::info "7 × 8 = $(ab::math::mul 7 8)"
ab::log::info "100 ÷ 4 = $(ab::math::div 100 4)"
ab::log::info "17 mod 5 = $(ab::math::mod 17 5)"

# Comparisons and utilities
ab::log::info "max(3,7,2,9,1) = $(ab::math::max 3 7 2 9 1)"
ab::log::info "min(3,7,2,9,1) = $(ab::math::min 3 7 2 9 1)"
ab::log::info "abs(-42) = $(ab::math::abs -42)"
ab::log::info "clamp(15, 0, 10) = $(ab::math::clamp 15 0 10)"
ab::log::info "2^10 = $(ab::math::pow 2 10)"

# Conditional use
for n in 1 2 3 4 5 6; do
  if ab::math::is_even "${n}"; then
    ab::log::info "${n} is even"
  else
    ab::log::info "${n} is odd"
  fi
done
```

> ⚠️ **Important:** Never use `(( counter++ ))` when `counter` starts at 0 under `set -e`. Use `counter=$(( counter + 1 ))`.

---

## 2.4 — String Operations

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import str log

# Basic transformations
text="  Hello, World!  "
ab::log::info "trim:     '$(ab::str::trim "${text}")'"
ab::log::info "upper:    '$(ab::str::upper "${text}")'"
ab::log::info "lower:    '$(ab::str::lower "${text}")'"
ab::log::info "length:   $(ab::str::length "${text}")"

# Search
if ab::str::contains "${text}" "World"; then
  ab::log::success "Contains 'World'"
fi

if ab::str::starts_with "foobar" "foo"; then
  ab::log::success "Starts with 'foo'"
fi

# Manipulation
replaced="$(ab::str::replace "hello world" "world" "AstraBash")"
ab::log::info "replaced: ${replaced}"

# Splitting
ab::log::info "Split by comma:"
ab::str::split "a,b,c,d,e" "," | while read -r part; do
  ab::log::info "  part: ${part}"
done

# Padding
ab::log::info "pad_left:  '$(ab::str::pad_left "42" 8 "0")'"
ab::log::info "pad_right: '$(ab::str::pad_right "hello" 10 ".")'"

# Repeat
ab::log::info "repeat:   '$(ab::str::repeat "ab" 5)'"
```

---

## 2.5 — The Key-Value Store

The `store` module persists data between script runs:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import store log

# Store values
ab::store::set "app.version"     "2.3.0"
ab::store::set "app.environment" "production"
ab::store::set "session.token"   "abc123xyz"  3600   # expires in 1 hour
ab::store::set "temp.value"      "42"          10    # expires in 10 seconds

# Retrieve
version="$(ab::store::get "app.version")"
ab::log::info "App version: ${version}"

# Check existence
if ab::store::has "session.token"; then
  ab::log::success "Session token present"
fi

# List all keys
ab::log::info "All stored keys:"
ab::store::list | while read -r key; do
  val="$(ab::store::get "${key}")"
  ab::log::info "  ${key} = ${val}"
done

# The temp value expires after 10 seconds
sleep 11
if ! ab::store::has "temp.value"; then
  ab::log::success "temp.value expired as expected"
fi

# Delete
ab::store::delete "app.environment"

# Full dump
ab::log::section "Store Dump"
ab::store::dump
```

---

## 2.6 — Putting It Together: File Inventory

A real-world example using all these modules:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import arr str math log format store

TARGET_DIR="${1:-.}"
CACHE_KEY="inventory_$(echo "${TARGET_DIR}" | md5sum | cut -d' ' -f1)"

# Use cache if available (expires after 5 minutes)
if ab::store::has "${CACHE_KEY}"; then
  ab::log::info "Using cached inventory"
  ab::store::get "${CACHE_KEY}"
  exit 0
fi

ab::log::info "Building file inventory for: ${TARGET_DIR}"

ab::arr::push ext_types "sh" "md" "yml" "json" "txt"
declare -A counts=()
total=0

for ext in "${ext_types[@]}"; do
  count="$(find "${TARGET_DIR}" -name "*.${ext}" 2>/dev/null | wc -l)"
  counts["${ext}"]="${count}"
  total="$(ab::math::add "${total}" "${count}")"
done

ab::log::section "File Inventory: ${TARGET_DIR}"
for ext in "${ext_types[@]}"; do
  pct="$(ab::format::percent "${counts[${ext}]}" "${total}")"
  ab::log::info "*.${ext}: $(ab::format::number "${counts[${ext}]}") files (${pct})"
done
ab::log::info "Total: $(ab::format::number "${total}") files"

# Cache for 5 minutes
result="$(declare -p counts 2>/dev/null)"
ab::store::set "${CACHE_KEY}" "${result}" 300
```

---

## Summary

| Module | Use For |
|---|---|
| `arr` | Collections — push, pop, map, filter, sort, join |
| `math` | Integer arithmetic — add, max, min, clamp, pow |
| `str` | Text manipulation — trim, upper, replace, split, pad |
| `store` | Persistence — key-value with optional TTL |

## Next Tutorial

[Tutorial 3: Async Tasks and Parallel Execution →](03-async-tasks.md)
