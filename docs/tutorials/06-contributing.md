# Tutorial 6: Contributing to AstraBash

A practical walkthrough of the complete contribution workflow — from forking the repository to having your pull request merged.

---

## Setup

### Fork and Clone

```bash
# Fork on GitHub: https://github.com/Alqudimi/AstraBash
# Then clone your fork:
git clone https://github.com/YOUR_USERNAME/AstraBash.git
cd AstraBash

# Add upstream remote
git remote add upstream https://github.com/Alqudimi/AstraBash.git
git fetch upstream
```

### Install Development Tools

```bash
# Required
bash --version   # 4.4+ required; 5.1+ recommended
git  --version

# Highly recommended
shellcheck --version   # static analysis
shfmt --version        # formatter
```

### Verify the Test Suite Passes

```bash
make qa
# Should output:
# [1/4] shfmt check .......... OK
# [2/4] shellcheck ........... OK
# [3/4] Tests ............. 40+/40+ PASS
# [4/4] Health check ..... 162/162 PASS
```

---

## Contribution Types

| Type | What's needed |
|---|---|
| 🐛 Bug fix | Module fix + test that reproduces the bug |
| ✨ New module | module.sh + manifest.sh + test file |
| 🔌 New plugin | plugin.sh + plugin.manifest |
| 📈 Performance | Improvement + before/after benchmark |
| 📖 Documentation | Markdown file(s) |
| 🔧 Refactoring | Code change + all tests must pass |

---

## Adding a New Module: Step-by-Step

This is the most common contribution type. We'll create a `crypto` module enhancement as an example.

### 1. Create a Feature Branch

```bash
git checkout -b feat/add-uuid-to-crypto
```

### 2. Write the Module

```bash
# modules/uuid/uuid.sh
cat > modules/uuid/uuid.sh << 'EOF'
#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: uuid — UUID generation and validation
# =============================================================================

[[ -n "${_AB_MOD_UUID_LOADED:-}" ]] && return 0
readonly _AB_MOD_UUID_LOADED=1

# Generate a UUID v4 (random)
ab::uuid::v4() {
  if [[ -f /proc/sys/kernel/random/uuid ]]; then
    cat /proc/sys/kernel/random/uuid
  elif ab::compat::function_exists "ab::sys::has_cmd" && \
       ab::sys::has_cmd uuidgen; then
    uuidgen | tr '[:upper:]' '[:lower:]'
  else
    # Pure-shell fallback using /dev/urandom
    local hex
    hex="$(od -x -N 16 /dev/urandom | head -1 | awk '{print $2$3$4$5$6$7$8$9}')"
    printf '%s-%s-4%s-8%s-%s\n' \
      "${hex:0:8}" "${hex:8:4}" "${hex:13:3}" \
      "${hex:16:3}" "${hex:19:12}"
  fi
}

# Generate a UUID v1 (time-based, simplified)
ab::uuid::v1() {
  local ts
  ts="$(printf '%x' "$(date +%s%3N)")"
  local rand
  rand="$(od -x -N 10 /dev/urandom | head -1 | awk '{print $2$3$4$5$6}')"
  printf '%s-%s-1%s-b%s-%s\n' \
    "${ts:0:8}" "${ts:8:4}" "${rand:0:3}" \
    "${rand:3:3}" "${rand:6:12}"
}

# Validate a UUID string
ab::uuid::is_valid() {
  local uuid="$1"
  [[ "${uuid}" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
}

# Strip hyphens from a UUID
ab::uuid::strip() {
  printf '%s' "${1//-/}"
}

# Add hyphens to a stripped UUID
ab::uuid::format() {
  local u="$1"
  printf '%s-%s-%s-%s-%s' \
    "${u:0:8}" "${u:8:4}" "${u:12:4}" "${u:16:4}" "${u:20:12}"
}
EOF
```

### 3. Write the Manifest

```bash
cat > modules/uuid/manifest.sh << 'EOF'
#!/usr/bin/env bash
# Manifest: uuid — UUID generation and validation

AB_MODULE_ID="uuid"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="UUID v1/v4 generation and validation"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("utility" "uuid" "id")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::uuid::v4"
  "ab::uuid::v1"
  "ab::uuid::is_valid"
  "ab::uuid::strip"
  "ab::uuid::format"
)
EOF
```

### 4. Write the Test File

```bash
cat > tests/modules/test_uuid.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import uuid

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s  (expected=%s got=%s)\n' "$1" "${2:-?}" "${3:-?}"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_false(){ local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "UUID v4 generation"

UUID="$(ab::uuid::v4)"
_t_true  "v4 is valid"   ab::uuid::is_valid "${UUID}"
_t_eq    "v4 has 36 chars" "36" "${#UUID}"

# Generate 10 UUIDs — all should be unique
declare -A SEEN
ALL_UNIQUE=1
for _ in {1..10}; do
  U="$(ab::uuid::v4)"
  [[ -n "${SEEN[${U}]+_}" ]] && ALL_UNIQUE=0
  SEEN["${U}"]=1
done
[[ "${ALL_UNIQUE}" == "1" ]] && _t_ok "10 UUIDs are unique" || _t_fail "duplicate UUID generated"

_t_hdr "UUID validation"

_t_true  "valid uuid"     ab::uuid::is_valid "550e8400-e29b-41d4-a716-446655440000"
_t_false "invalid uuid"   ab::uuid::is_valid "not-a-uuid"
_t_false "short uuid"     ab::uuid::is_valid "550e8400-e29b"

_t_hdr "UUID formatting"

STRIPPED="$(ab::uuid::strip "550e8400-e29b-41d4-a716-446655440000")"
_t_eq "stripped length" "32" "${#STRIPPED}"

REFORMATTED="$(ab::uuid::format "${STRIPPED}")"
_t_true "reformatted is valid" ab::uuid::is_valid "${REFORMATTED}"

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
EOF
```

### 5. Regenerate the Autoload Map

```bash
bash bin/ab generate
```

### 6. Run Quality Checks

```bash
# Run only your new test first
bash tests/modules/test_uuid.sh

# Run the full test suite
make qa
```

### 7. Add to API Documentation

Create `docs/api/modules/uuid.md` documenting every public function (see other modules for format).

---

## Commit Conventions

AstraBash follows [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <description>

[optional body]

[optional footer]
```

**Types:**

| Type | When to use |
|---|---|
| `feat` | New module, feature, or capability |
| `fix` | Bug fix |
| `perf` | Performance improvement |
| `docs` | Documentation only |
| `test` | Adding or fixing tests |
| `refactor` | Code change without feature or fix |
| `chore` | Build, CI, tooling changes |
| `style` | Formatting (shfmt) |

**Examples:**

```bash
git commit -m "feat(uuid): add uuid module with v1/v4 generation and validation"
git commit -m "fix(store): prevent TTL returning garbled output with negative values"
git commit -m "perf(events): replace printf|grep duplicate check with pure-shell case"
git commit -m "docs(api): add complete json module API reference"
git commit -m "test(uuid): add comprehensive uuid module test suite"
```

---

## Pull Request Process

### Before Submitting

```bash
# Final checks
make fmt         # format code
make shellcheck  # static analysis — must be 0 warnings
make test        # all tests must pass
make test-health # 162 assertions

# Run fast-boot test
bash bin/ab generate
AB_BOOT_MODE=fast bash tests/runner.sh
```

### PR Requirements Checklist

```
□ feat: new module has module.sh + manifest.sh + test file
□ fix: includes a test that would have caught the bug
□ docs: all public functions documented
□ CI: all checks pass (fmt, shellcheck, tests, health)
□ Autoload map: regenerated after module changes
□ Breaking changes: documented in PR body with migration path
```

### What Reviewers Look For

1. **Naming conventions** — `ab::<module>::<verb>` for public, `_ab_<module>_<name>` for internal
2. **Load guard** — `[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0`
3. **set -e safety** — no `(( counter++ ))` patterns; use `counter=$(( counter + 1 ))`
4. **Compat layer** — no Bash-only syntax; use `ab::compat::*` for cross-shell ops
5. **printf format string** — always use `printf '%s' "${var}"` not `printf "${var}"`
6. **Test coverage** — happy path, error path, edge cases
7. **Documentation** — public API must be documented in `docs/api/modules/<name>.md`

---

## Getting Help

- **Questions:** [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions)
- **Bugs:** [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues) (use the bug report template)
- **Review feedback:** Respond to each review comment; don't push force-updates without discussion
- **Stuck?** Open a Draft PR early and ask for guidance

---

## See Also

- [CONTRIBUTING.md](../../CONTRIBUTING.md) — full contributor guidelines
- [Coding Standards](../../docs/contributor-guide/index.md) — code style reference
- [Module Development](../../docs/module-system/creating-modules.md) — module authoring guide
- [Plugin Development](05-plugin-development.md) — this tutorial's predecessor
