# Shell Compatibility

AstraBash runs on Bash 4.4+ and Zsh 5.0+. This page documents known differences and how the compat layer handles them.

---

## Supported Shells

| Shell | Minimum Version | Recommended | Status |
|---|---|---|---|
| Bash | 4.4 | 5.2+ | ✅ Full support |
| Zsh | 5.0 | 5.8+ | ✅ Full support |
| Bash 3.x | — | — | ❌ Not supported |
| Dash/sh | — | — | ❌ Not supported |
| Fish | — | — | ❌ Not supported |

### Checking Your Version

```bash
bash --version   # → GNU bash, version 5.2.15
zsh --version    # → zsh 5.9 (x86_64-pc-linux-gnu)
```

---

## Compatibility Matrix

| Feature | Bash 4.4 | Bash 5.x | Zsh 5.x | Compat Solution |
|---|---|---|---|---|
| Associative arrays | `declare -A` | `declare -A` | `typeset -A` | `ab::compat::declare_assoc` |
| Uppercase: `${var^^}` | ✅ | ✅ | ❌ (use `${(U)var}`) | `ab::str::upper` |
| Lowercase: `${var,,}` | ✅ | ✅ | ❌ (use `${(L)var}`) | `ab::str::lower` |
| Empty assoc `${#arr[@]}` with `set -u` | ❌ fires nounset | ✅ | ✅ | `ab::compat::assoc_count` |
| `EPOCHREALTIME` | ❌ | ✅ (5.0+) | ✅ (5.4+) | `ab::compat::hrtime_ms` |
| `command_not_found_handle` | `_handle` | `_handle` | `_handler` | `autoload.sh` handles both |
| `local -n` nameref | ✅ (4.3+) | ✅ | ✅ | Use carefully, test both |
| `mapfile` / `readarray` | ✅ | ✅ | ✅ (5.1+) | Use with fallback |
| `${!var}` indirect | ✅ | ✅ | ✅ | Direct use OK |
| Process substitution `<()` | ✅ | ✅ | ✅ | Direct use OK |
| `declare -g` global from fn | ✅ | ✅ | ✅ | Direct use OK |
| Regex `=~` | ✅ | ✅ | ✅ | Direct use OK |
| `printf '%b'` | ✅ | ✅ | ✅ | Direct use OK |

---

## How the Compat Layer Works

### Associative Arrays

```bash
# DO NOT USE directly in modules:
declare -A my_map        # ← bash syntax
typeset -A my_map        # ← zsh syntax

# USE the compat layer:
ab::compat::declare_assoc my_map

# The function detects the shell and uses the right syntax:
ab::compat::declare_assoc() {
  if [[ "${AB_SHELL}" == "zsh" ]]; then
    typeset -gA "${1}"     # zsh
  else
    declare -gA "${1}"     # bash
  fi
}
```

### Case Conversion

```bash
# DO NOT USE:
echo "${var^^}"        # ← bash 4.0+ only, not zsh
echo "${(U)var}"       # ← zsh only

# USE:
ab::str::upper "${var}"   # works on bash 4.4+ and zsh 5.0+
ab::str::lower "${var}"
```

### Associative Array Size (Critical Bug in Bash 4.x)

```bash
# BROKEN with set -u on bash 4.x:
declare -A empty_map
echo "${#empty_map[@]}"  # → bash: empty_map: unbound variable

# ALSO BROKEN: || can't rescue it because the error occurs
# during parameter expansion BEFORE || is evaluated:
COUNT="${#empty_map[@]}" || COUNT=0   # ← still fails!

# FIX: use compat layer (temporarily disables set -u):
ab::compat::assoc_count empty_map   # → 0, safe
ab::compat::assoc_count empty_map COUNT  # store in COUNT, no subshell
```

### High-Resolution Timestamps

```bash
# BROKEN: EPOCHREALTIME not in bash 4.x or old zsh:
ms="${EPOCHREALTIME}"   # ← undefined variable

# USE:
ms="$(ab::compat::hrtime_ms)"   # falls back to date +%s%3N if needed
```

---

## Writing Cross-Shell Modules

### Golden Rules

1. **Never use `${var^^}` or `${var,,}`** — use `ab::str::upper/lower`
2. **Never use `declare -A` directly** — use `ab::compat::declare_assoc`
3. **Never use `${#assoc[@]}` without guard** — use `ab::compat::assoc_count`
4. **Never use `EPOCHREALTIME` directly** — use `ab::compat::hrtime_ms`
5. **Always test on both Bash and Zsh** — `make test` runs both

### Testing Cross-Shell

```bash
# Quick cross-shell test
bash tests/modules/test_str.sh
zsh  tests/modules/test_str.sh

# Full cross-shell suite
make test   # auto-runs on both shells if zsh is installed

# Manually specify shell
BATS_SHELL=zsh make test
```

---

## Zsh-Specific Notes

### Word Splitting

Zsh does not word-split unquoted variables by default:

```bash
# Bash: ARGS="--flag value" → two args
# Zsh: ARGS="--flag value" → one arg

# Always use arrays for multi-argument commands
ARGS=(--flag value --other thing)
mycommand "${ARGS[@]}"   # correct on both
```

### Array Indexing

Zsh arrays are 1-indexed by default:

```bash
# Bash: arr[0]=first  arr[1]=second
# Zsh:  arr[1]=first  arr[2]=second (default)

# AstraBash normalizes this: ab::arr::get ARRAY 0 always returns first element
ab::arr::get ITEMS 0   # → first element on bash AND zsh
```

### Glob Expansion

```bash
# Zsh fails with "no matches found" for globs that match nothing
setopt +o nomatch   # add to .zshrc to match bash behavior

# Or use nullglob option in scripts:
setopt nullglob
FILES=(/path/to/*.csv)   # empty array if no match
```

---

## Version-Specific Issues

### Bash 4.4

- `${#assoc[@]}` with `set -u` on empty arrays → nounset error
- No `EPOCHREALTIME` → fallback to `date +%s%3N`
- No `local -n` before 4.3 → test for this

### Bash 5.0

- `EPOCHREALTIME` available
- `wait -n` (wait for any job) available
- `${var@Q}` quoting transform available

### Bash 5.1

- `local -` saves/restores options
- `${!var@a}` attributes query

### Bash 5.2

- `%q` format in `printf` escapes strings for reuse

### Zsh 5.4

- `EPOCHREALTIME` available

### Zsh 5.8+

- Recommended minimum for best AstraBash experience

---

## Reporting Compatibility Issues

If you find a shell compatibility bug:

1. Verify it's reproducible on both affected shells
2. Check the compat layer for an existing solution
3. Open a GitHub issue with:
   - Shell name + version (`bash --version` or `zsh --version`)
   - OS + distribution
   - Minimal reproduction case
   - Expected vs actual behavior

---

## See Also

- [Architecture Overview](../docs/architecture/overview.md) — compat layer design
- [Module Best Practices](Module-Best-Practices.md) — cross-shell rules
- [Compatibility Matrix](Compatibility-Matrix.md) — full feature matrix
