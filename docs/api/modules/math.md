# math — Integer Arithmetic

The `math` module provides safe integer arithmetic, bitwise operations, random number generation, statistics, and number theory utilities — all without floating-point unless explicitly requested.

```bash
ab::import math
```

> **Note:** All operations use integer arithmetic (bash `$(( ))`) unless noted with `[float]`. For floating-point, use `bc` via `ab::math::bc_calc`.

---

## Basic Arithmetic

### `ab::math::add NUM...`

Sum of all arguments.

```bash
ab::math::add 10 20 30       # → 60
ab::math::add 100 -25 -30    # → 45
```

### `ab::math::sub NUM1 NUM2`

Subtraction.

```bash
ab::math::sub 100 25    # → 75
ab::math::sub 5 10      # → -5
```

### `ab::math::mul NUM...`

Product of all arguments.

```bash
ab::math::mul 7 8        # → 56
ab::math::mul 2 3 4 5    # → 120
```

### `ab::math::div NUM1 NUM2`

Integer division (truncated toward zero).

```bash
ab::math::div 100 4     # → 25
ab::math::div 7 2       # → 3 (truncated)
ab::math::div 100 0     # → error: division by zero
```

### `ab::math::mod NUM1 NUM2`

Modulo (remainder).

```bash
ab::math::mod 17 5    # → 2
ab::math::mod 100 7   # → 2
```

### `ab::math::pow BASE EXPONENT`

Integer exponentiation.

```bash
ab::math::pow 2 10    # → 1024
ab::math::pow 3 3     # → 27
ab::math::pow 10 6    # → 1000000
```

### `ab::math::sqrt NUM`

Integer square root (floor).

```bash
ab::math::sqrt 16     # → 4
ab::math::sqrt 17     # → 4 (floor)
ab::math::sqrt 100    # → 10
```

---

## Comparison & Logic

### `ab::math::max NUM...`

Largest value.

```bash
ab::math::max 3 7 2 9 1    # → 9
```

### `ab::math::min NUM...`

Smallest value.

```bash
ab::math::min 3 7 2 9 1    # → 1
```

### `ab::math::abs NUM`

Absolute value.

```bash
ab::math::abs -42    # → 42
ab::math::abs 7      # → 7
```

### `ab::math::sign NUM`

Print `-1`, `0`, or `1`.

```bash
ab::math::sign -42    # → -1
ab::math::sign 0      # → 0
ab::math::sign 7      # → 1
```

### `ab::math::clamp VALUE MIN MAX`

Clamp to [MIN, MAX].

```bash
ab::math::clamp 15 0 10    # → 10
ab::math::clamp -5 0 10    # → 0
ab::math::clamp 5  0 10    # → 5
```

### `ab::math::is_even NUM`

Exit 0 if even.

```bash
ab::math::is_even 4    # → exit 0
ab::math::is_even 7    # → exit 1
```

### `ab::math::is_odd NUM`

Exit 0 if odd.

### `ab::math::is_positive NUM`

Exit 0 if > 0.

### `ab::math::is_negative NUM`

Exit 0 if < 0.

### `ab::math::is_zero NUM`

Exit 0 if == 0.

### `ab::math::eq A B`

Exit 0 if A == B.

### `ab::math::gt A B`

Exit 0 if A > B.

### `ab::math::lt A B`

Exit 0 if A < B.

### `ab::math::ge A B`

Exit 0 if A >= B.

### `ab::math::le A B`

Exit 0 if A <= B.

---

## Rounding & Conversion

### `ab::math::ceil_div A B`

Ceiling division: `ceil(A / B)`.

```bash
ab::math::ceil_div 7 2    # → 4
ab::math::ceil_div 8 2    # → 4
```

### `ab::math::round FLOAT [PRECISION]`

Round a float to N decimal places. Default: 0.

```bash
ab::math::round 3.7       # → 4
ab::math::round 3.14159 2 # → 3.14
```

### `ab::math::floor FLOAT`

Floor division.

```bash
ab::math::floor 3.9    # → 3
```

### `ab::math::to_hex NUM`

Convert decimal to hexadecimal.

```bash
ab::math::to_hex 255     # → ff
ab::math::to_hex 65535   # → ffff
```

### `ab::math::from_hex HEX`

Convert hexadecimal to decimal.

```bash
ab::math::from_hex "ff"     # → 255
ab::math::from_hex "0x1a"   # → 26
```

### `ab::math::to_binary NUM`

Convert to binary string.

```bash
ab::math::to_binary 42    # → 101010
```

### `ab::math::from_binary BITS`

Convert binary to decimal.

```bash
ab::math::from_binary "101010"    # → 42
```

---

## Bitwise Operations

### `ab::math::bit_and A B`

Bitwise AND.

```bash
ab::math::bit_and 0b1100 0b1010    # → 8 (0b1000)
```

### `ab::math::bit_or A B`

Bitwise OR.

### `ab::math::bit_xor A B`

Bitwise XOR.

### `ab::math::bit_not NUM`

Bitwise NOT.

### `ab::math::bit_lshift NUM BITS`

Left shift.

```bash
ab::math::bit_lshift 1 4    # → 16 (2^4)
```

### `ab::math::bit_rshift NUM BITS`

Right shift.

```bash
ab::math::bit_rshift 256 4    # → 16
```

---

## Statistics

### `ab::math::sum NUMBERS...`

Sum a list of numbers.

```bash
ab::math::sum 1 2 3 4 5    # → 15
```

### `ab::math::average NUMBERS...`

Integer average (floor).

```bash
ab::math::average 10 20 30    # → 20
```

### `ab::math::median NUMBERS...`

Median value.

```bash
ab::math::median 3 1 4 1 5    # → 3
```

### `ab::math::range NUMBERS...`

Range (max - min).

```bash
ab::math::range 3 1 7 2 9    # → 8 (9 - 1)
```

### `ab::math::percent VALUE TOTAL`

Calculate percentage.

```bash
ab::math::percent 75 100    # → 75
ab::math::percent 1 3       # → 33
```

### `ab::math::percent_of PERCENT TOTAL`

Calculate a percentage of a value.

```bash
ab::math::percent_of 25 200    # → 50  (25% of 200)
```

---

## Random Numbers

### `ab::math::random [MIN MAX]`

Print a random integer. Without args: 0–32767.

```bash
ab::math::random            # → 0–32767
ab::math::random 1 100      # → 1–100
ab::math::random 1 6        # → dice roll
```

### `ab::math::random_choice ITEMS...`

Print a random item from the list.

```bash
WINNER="$(ab::math::random_choice "Alice" "Bob" "Carol")"
COLOR="$(ab::math::random_choice "red" "green" "blue")"
```

---

## Number Theory

### `ab::math::gcd A B`

Greatest common divisor.

```bash
ab::math::gcd 48 18    # → 6
```

### `ab::math::lcm A B`

Least common multiple.

```bash
ab::math::lcm 4 6    # → 12
```

### `ab::math::is_prime NUM`

Exit 0 if NUM is prime.

```bash
ab::math::is_prime 17    # → exit 0
ab::math::is_prime 18    # → exit 1
```

### `ab::math::factors NUM`

Print prime factors.

```bash
ab::math::factors 60    # → 2 2 3 5
```

---

## Floating-Point (via bc)

### `ab::math::bc_calc EXPRESSION [SCALE]`

Evaluate a floating-point expression using `bc`. Requires `bc` in PATH.

```bash
ab::math::bc_calc "3.14159 * 10 * 10"     # → 314.159
ab::math::bc_calc "sqrt(2)" 4             # → 1.4142
ab::math::bc_calc "1.5 + 2.7 * 3.0" 2    # → 9.60
```

---

## Production Example: Resource Allocation

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import math log os format

TOTAL_CORES="$(ab::os::cpu_count)"
TOTAL_MEM="$(ab::os::total_memory)"

# Allocate 75% of memory to the application
APP_MEM="$(ab::math::percent_of 75 "${TOTAL_MEM}")"
APP_CORES="$(ab::math::clamp "$(ab::math::ceil_div "${TOTAL_CORES}" 2)" 1 "${TOTAL_CORES}")"

ab::log::info "System: ${TOTAL_CORES} cores, $(ab::format::bytes "${TOTAL_MEM}")"
ab::log::info "App allocation: ${APP_CORES} cores, $(ab::format::bytes "${APP_MEM}")"

# Calculate worker threads
WORKERS="$(ab::math::mul "${APP_CORES}" 2)"
QUEUE_SIZE="$(ab::math::pow "${WORKERS}" 2)"

ab::log::info "Workers: ${WORKERS}, Queue: ${QUEUE_SIZE}"
```

---

## See Also

- [format module](../index.md#format) — `format::number`, `format::percent`
- [time module](time.md) — timestamp arithmetic
- [validate module](validate.md) — numeric validation
