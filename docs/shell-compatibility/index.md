# Shell Compatibility Guide

AstraBash supports Bash 4.4+ and Zsh 5.0+. This guide covers compatibility patterns for code that must run on both.

---

## Compatibility Matrix

| Feature | Bash 4.4 | Bash 5.x | Zsh 5.0+ | AstraBash Solution |
|---|---|---|---|---|
| Associative arrays | ✅ | ✅ | ✅ (typeset) | `ab::compat::declare_assoc` |
| `${var^^}` uppercase | ✅ | ✅ | ❌ | `ab::str::upper` |
| `${var,,}` lowercase | ✅ | ✅ | ❌ | `ab::str::lower` |
| `${#assoc[@]}` with `set -u` | 🐛 empty=error | ✅ | ✅ | `ab::compat::assoc_count` |
| `EPOCHREALTIME` | ❌ | ✅ | ✅ | `ab::compat::hrtime_ms` |
| `BASH_SOURCE[0]` | ✅ | ✅ | ❌ | `${(%):-%x}` in Zsh |
| `declare -n` nameref | ✅ | ✅ | 5.1+ | `printf -v` alternative |
| Process substitution `<()` | ✅ | ✅ | ✅ | Direct use (both support) |
| `mapfile` / `readarray` | ✅ | ✅ | ❌ | `while read -r` loop |
| Glob `**/` | 4.x needs shopt | ✅ | ✅ | `find` instead |
| `&` in parameter replacement | ✅ | 🐛 changed | N/A | `sed` replacement |

---

## Using the Compat Layer

```bash
ab::import str   # cross-shell string ops

# These work identically on Bash 4.4, 5.x, and Zsh 5.x
ab::str::upper "${var}"          # not: "${var^^}"
ab::str::lower "${var}"          # not: "${var,,}"
ab::compat::declare_assoc mymap  # not: declare -A mymap
ab::compat::assoc_set mymap k v  # not: mymap[k]="v"
ab::compat::assoc_get mymap k    # not: "${mymap[k]}"
ab::compat::hrtime_ms            # not: printf '%d' "${EPOCHREALTIME/./}"
```

---

## Common Incompatibilities

### String Case Conversion

```bash
# WRONG — Bash-only
upper="${var^^}"
lower="${var,,}"

# CORRECT — cross-shell
upper="$(ab::str::upper "${var}")"
lower="$(ab::str::lower "${var}")"
```

### `mapfile` / `readarray`

```bash
# WRONG — Bash-only
mapfile -t lines < file.txt

# CORRECT — cross-shell
lines=()
while IFS= read -r line; do
  lines+=("${line}")
done < file.txt
```

### `EPOCHREALTIME`

```bash
# WRONG — Bash 5.x only
ms=$(( ${EPOCHREALTIME/./} / 1000 ))

# CORRECT — cross-shell
ms="$(ab::compat::hrtime_ms)"
```

### `${#assoc[@]}` with `set -u`

```bash
# WRONG — Bash 4.x errors on empty array with set -u
declare -A empty_map
count="${#empty_map[@]}"   # error!

# CORRECT
ab::compat::declare_assoc empty_map
ab::compat::assoc_count empty_map count   # stores in count, no subshell
# or
ab::compat::assoc_count empty_map          # prints to stdout
```

### HTML Escaping (Bash 5.2 change)

```bash
# WRONG on Bash 5.2+ — & is now treated as matched text
escaped="${raw//</&lt;}"   # broken!

# CORRECT — all versions
escaped="$(printf '%s' "${raw}" | sed 's/</\&lt;/g; s/>/\&gt;/g')"
```

### Zsh BASH_SOURCE

```bash
# WRONG — Bash-only
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# CORRECT — cross-shell (in modules, runtime sets AB_ROOT_DIR)
# For standalone scripts, use:
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
  SCRIPT_DIR="$(cd "$(dirname "${0}")" && pwd)"   # Zsh
fi
```

---

## Detecting the Active Shell

```bash
if [[ "${AB_SHELL}" == "zsh" ]]; then
  # Zsh-specific code
else
  # Bash-specific code
fi

# Or manually
if [[ -n "${ZSH_VERSION:-}" ]]; then
  echo "Running in Zsh ${ZSH_VERSION}"
else
  echo "Running in Bash ${BASH_VERSION}"
fi
```

---

## Testing Compatibility

The CI pipeline tests on both shells:

```bash
# Via Makefile
make test          # runs on current shell
make test-zsh      # forces Zsh execution

# Manually
bash -c 'source astrabash.sh; ab::import str; ab::str::upper "hello"'
zsh  -c 'source astrabash.sh; ab::import str; ab::str::upper "hello"'
```

---

## Module Compatibility Declarations

In every module manifest:
```bash
# Which shells this module supports
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")  # all three
AB_MODULE_COMPAT=("bash5")                 # Bash 5.x only
AB_MODULE_COMPAT=("bash4" "bash5")         # Bash only
```

At import time, if the current shell doesn't match, a warning is emitted. The import still proceeds to allow graceful degradation.
