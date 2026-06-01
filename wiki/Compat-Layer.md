# Compat Layer

The compatibility layer (`runtime/compat.sh`) abstracts Bash/Zsh differences. It's loaded first in the boot sequence — every other subsystem depends on it.

## Why It's Needed

| Feature | Bash 4.4 | Bash 5.x | Zsh 5.x |
|---|---|---|---|
| Associative arrays | `declare -A` | `declare -A` | `typeset -A` |
| Uppercase | `"${var^^}"` | `"${var^^}"` | `"${(U)var}"` |
| Lowercase | `"${var,,}"` | `"${var,,}"` | `"${(L)var}"` |
| `${#assoc[@]}` with `set -u` | 🐛 error on empty | ✅ ok | ✅ ok |
| `EPOCHREALTIME` | ❌ no | ✅ yes | ✅ yes |
| `BASH_SOURCE` | ✅ | ✅ | `$0` equivalent |

## Core API

### Associative Arrays

```bash
# Declare
ab::compat::declare_assoc my_map

# Set / Get / Has / Unset
ab::compat::assoc_set my_map "key"  "value"
ab::compat::assoc_get my_map "key"         # prints value
ab::compat::assoc_has my_map "key"         # exit 0 if present
ab::compat::assoc_unset my_map "key"

# Keys and count
ab::compat::assoc_keys my_map             # prints each key on a line
ab::compat::assoc_count my_map            # prints count (fork-free)
ab::compat::assoc_count my_map VAR        # stores count in VAR (no subshell)
```

### Timing

```bash
# Millisecond timestamp — fork-free on Bash 5.x, falls back on 4.x
ab::compat::hrtime_ms    # prints current time in milliseconds
```

### Introspection

```bash
# Check if a shell function exists
ab::compat::function_exists "ab::str::trim"   # exit 0 if exists
```

## The `assoc_count` Nounset Fix

The most subtle bug in the compat layer:

```bash
# Bash 4.x raises "unbound variable" with set -u
# when an associative array is declared but has zero elements
declare -A empty_map
echo "${#empty_map[@]}"    # ← ERROR under set -u on Bash 4.x
```

The fix uses a temporary `set +u` guard:

```bash
ab::compat::assoc_count() {
  local array_name="$1"
  local _count=0

  # Guard: temporarily disable nounset for the expansion
  set +u
  local _ref="${array_name}[@]"
  local _val="${!_ref}"
  set -u

  # Count words
  local _tmp=( ${_val} )
  _count="${#_tmp[@]}"

  if [[ -n "${2:-}" ]]; then
    printf -v "$2" '%d' "${_count}"
  else
    printf '%d\n' "${_count}"
  fi
}
```

The VAR form (`ab::compat::assoc_count NAME VAR`) is fork-free — it stores the count directly in the variable without a subshell.

## Shell Detection

At boot, `AB_SHELL` is set automatically:

```bash
if [[ -n "${ZSH_VERSION:-}" ]]; then
  AB_SHELL="zsh"
else
  AB_SHELL="bash"
fi
```

All compat functions use `AB_SHELL` internally. You can also check it:

```bash
if [[ "${AB_SHELL}" == "zsh" ]]; then
  # Zsh-specific behavior
fi
```
