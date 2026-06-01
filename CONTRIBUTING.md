# Contributing to AstraBash

Thank you for contributing to AstraBash! This guide covers everything from filing your first bug report to building a new runtime subsystem.

---

## Table of Contents

1. [Ways to Contribute](#ways-to-contribute)
2. [Development Setup](#development-setup)
3. [Coding Standards](#coding-standards)
4. [Module Development](#module-development)
5. [Plugin Development](#plugin-development)
6. [Testing Requirements](#testing-requirements)
7. [Pull Request Process](#pull-request-process)
8. [Commit Conventions](#commit-conventions)
9. [Documentation Requirements](#documentation-requirements)
10. [Review Process](#review-process)
11. [Release Process](#release-process)

---

## Ways to Contribute

| Contribution Type | How |
|---|---|
| 🐛 Bug report | [GitHub Issue → Bug Report](.github/ISSUE_TEMPLATE/bug_report.md) |
| 💡 Feature request | [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions) |
| 📝 Documentation fix | PR against `docs/` or root `.md` files |
| 🧩 New module | PR with module + manifest + tests |
| 🔌 New plugin | PR with plugin + manifest |
| ⚡ Performance improvement | PR with before/after benchmark data |
| 🔒 Security issue | See [SECURITY.md](SECURITY.md) — **do not open a public issue** |

---

## Development Setup

### Prerequisites

```bash
# Required
bash --version    # 4.4+ required
git --version     # any version

# Recommended
shellcheck --version   # static analysis
shfmt --version        # formatter
```

On Ubuntu/Debian:
```bash
sudo apt-get install bash git shellcheck
# shfmt via snap:
sudo snap install shfmt
# or via Go:
go install mvdan.cc/sh/v3/cmd/shfmt@latest
```

On macOS:
```bash
brew install bash git shellcheck shfmt
```

### Fork and Clone

```bash
# 1. Fork https://github.com/Alqudimi/AstraBash on GitHub

# 2. Clone your fork
git clone https://github.com/YOUR_USERNAME/AstraBash.git
cd AstraBash

# 3. Add upstream remote
git remote add upstream https://github.com/Alqudimi/AstraBash.git
```

### Verify Setup

```bash
# Run the full QA pipeline — all must pass
make qa

# Expected output:
# [1/4] Format check — PASS
# [2/4] Shellcheck — PASS
# [3/4] Test suite (40+ tests) — PASS
# [4/4] Health check (162 assertions) — PASS
```

---

## Coding Standards

### Shebang and Strict Mode

Every shell file must start with:

```bash
#!/usr/bin/env bash
set -euo pipefail
```

### Naming Conventions

Follow the established conventions without exception:

| Type | Pattern | Example |
|---|---|---|
| Public function | `ab::<module>::<verb>` | `ab::str::trim` |
| Internal function | `_ab_<module>_<name>` | `_ab_str_expand` |
| Module load guard | `_AB_MOD_<NAME>_LOADED` | `_AB_MOD_STR_LOADED` |
| Internal state var | `_AB_<NAME>_<VAR>` | `_AB_LOG_LEVEL` |
| Public env var | `AB_<NAME>` | `AB_LOG_FILE` |

**`<NAME>` is always uppercase. `<name>` is always lowercase.**

### Safe Arithmetic

Never use `(( counter++ ))` with `set -e` when the counter might be 0:

```bash
# WRONG — exits with code 1 when counter == 0
(( counter++ ))

# CORRECT
counter=$(( counter + 1 ))

# Also correct (prevents exit via || true)
(( counter++ )) || true
```

### `printf` with Format Strings

Always use a format string:

```bash
# WRONG — values starting with '-' are parsed as flags
printf "${message}"
printf '-1'

# CORRECT
printf '%s\n' "${message}"
printf '%d\n' -1
```

### Cross-Shell Compatibility

Use the compat layer for all shell-specific operations:

```bash
# WRONG (Bash-only)
echo "${var^^}"          # uppercase
declare -A my_map        # associative array

# CORRECT (cross-shell)
ab::compat::declare_assoc my_map
upper="$(ab::str::upper "${var}")"
```

### HTML Escaping (Bash 5.2+)

Never use `&` in parameter expansion replacements:

```bash
# WRONG — Bash 5.2 treats & as the matched text
result="${input//</&lt;}"

# CORRECT — use sed
result="$(printf '%s' "${input}" | sed 's/</\&lt;/g; s/>/\&gt;/g')"
```

### Formatting

- 2-space indentation
- `case` statement indentation enabled (shfmt `-ci` flag)
- Maximum line length: 100 characters (soft limit)
- No trailing whitespace

Run `make fmt` before submitting to auto-fix formatting.

---

## Module Development

### Directory Structure

```
modules/<name>/
  <name>.sh       ← implementation
  manifest.sh     ← module metadata and exports list
```

### Load Guard (Required)

The **first two executable lines** of every module:

```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1
```

### Manifest Format

```bash
#!/usr/bin/env bash
AB_MODULE_ID="<name>"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="One-line description"
AB_MODULE_AUTHOR="Your Name"
AB_MODULE_LAZY=1                      # 1=lazy (default), 0=eager
AB_MODULE_DEPS=("log" "str")          # required dependencies
AB_MODULE_OPTIONAL_DEPS=("json")      # nice-to-have (not auto-imported)
AB_MODULE_REQUIRES=("curl" "jq")      # external commands to check
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("utility")
AB_MODULE_EXPORTS=(
  "ab::<name>::function1"
  "ab::<name>::function2"
)
```

### After Adding a Module

```bash
# Register the module
bash bin/ab generate

# Run the new module's tests
bash tests/modules/test_<name>.sh

# Run the full suite
make qa
```

---

## Plugin Development

### Directory Structure

```
plugins/<name>/
  plugin.sh           ← implementation
  plugin.manifest     ← plugin metadata
```

### Required Lifecycle Functions

```bash
ab::plugin::<name>::on_activate()   { ... }  # required
ab::plugin::<name>::on_deactivate() { ... }  # required
```

### Key Rules

1. **Import modules inside `on_activate`** — never at the top of `plugin.sh`
2. **Always unsubscribe in `on_deactivate`** — leaked handlers survive restarts
3. **Use load guard** — `[[ -n "${_AB_PLUGIN_<NAME>_LOADED:-}" ]] && return 0`
4. **Test with plugins disabled** — `AB_PLUGINS_ENABLED=0 source astrabash.sh`

---

## Testing Requirements

### Every Contribution Must Include Tests

- **New module** → `tests/modules/test_<name>.sh` with ≥ 10 assertions
- **Bug fix** → Test that reproduces the bug and verifies the fix
- **Performance change** → Before/after benchmark data in the PR description
- **Documentation** → No test required, but verify all code examples work

### Test File Template

```bash
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import <module_name>

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok()   { TESTS_PASSED=$(( TESTS_PASSED + 1 )); printf '  \033[0;32m✔\033[0m %s\n' "$1"; }
_t_fail() { TESTS_FAILED=$(( TESTS_FAILED + 1 )); printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"; }
_t_eq()   { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() { local n="$1"; shift; if "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_false(){ local n="$1"; shift; if ! "$@" 2>/dev/null; then _t_ok "${n}"; else _t_fail "${n}"; fi; }
_t_hdr()  { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

_t_hdr "Basic Operations"
# ... your test cases ...

printf '\n\033[1;36m── Results ──\033[0m\n'
printf '  \033[0;32mPassed:  %d\033[0m\n' "${TESTS_PASSED}"
printf '  \033[0;31mFailed:  %d\033[0m\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
```

### Running Tests

```bash
# Full suite
make test

# Single file
bash tests/modules/test_mymodule.sh

# With timeout
timeout 30 bash tests/modules/test_mymodule.sh

# Health check (run before every PR)
make test-health
```

---

## Pull Request Process

### Before Submitting

Complete this checklist:

```
[ ] make fmt     — formatting applied
[ ] make shellcheck — zero warnings
[ ] make test    — all tests pass
[ ] make test-health — 162 assertions pass
[ ] New module has tests/modules/test_<name>.sh
[ ] Manifest exports list matches actual function names
[ ] bash bin/ab generate — autoload map regenerated
[ ] No internal functions called from outside the module
[ ] No $() with run_async
[ ] PR description explains the motivation
```

### Branch Naming

```
feature/short-description     # new feature
fix/issue-number-description  # bug fix
docs/what-you-documented      # documentation
perf/what-you-optimized       # performance improvement
refactor/what-you-refactored  # internal refactoring
```

### PR Description Template

Use the [PR template](.github/PULL_REQUEST_TEMPLATE.md). It prompts for:
- What changed and why
- How it was tested
- Performance impact (if any)
- Breaking changes (if any)

---

## Commit Conventions

Format: `type(scope): short description`

Types:
- `feat` — new feature or module
- `fix` — bug fix
- `docs` — documentation only
- `test` — new or updated tests
- `perf` — performance improvement
- `refactor` — internal refactoring without API change
- `chore` — build, CI, tooling changes
- `security` — security fix

Examples:
```
feat(modules): add format module with bytes/duration/number
fix(lock): correct inverted timeout condition in acquire loop
docs(api): complete task module API reference
test(task): add run_pool and map/filter/reduce tests
perf(events): replace grep subshell with case-match in on()
fix(template): use sed for HTML escaping (Bash 5.2 & backref)
```

---

## Documentation Requirements

Every new module or feature must include:

1. **Inline comments** — explain non-obvious logic
2. **Module header** — one-line description in module file
3. **Public API entries in `docs/api/modules.md`** — description, parameters, return, examples
4. **README update** — add to module catalog table if it's a new module category
5. **CHANGELOG entry** — add to `[Unreleased]` section

---

## Review Process

PRs are reviewed by maintainers within 5–7 business days.

Review criteria:
- Correctness — does it do what it claims?
- Test coverage — is the behavior tested?
- Code quality — naming, formatting, no internal leaks
- Performance — no new subshell spawns in hot paths
- Cross-shell compatibility — Bash 4.4+ and Zsh 5.0+
- Documentation — API docs and CHANGELOG updated
- Security — no new code injection vectors

---

## Release Process

Releases are managed by the maintainer. If you want to propose a release:

1. Ensure all PRs targeting the milestone are merged
2. Update version in `astrabash.sh`: `export AB_VERSION="X.Y.Z"`
3. Update `[Unreleased]` section in `CHANGELOG.md` to the new version
4. Run `make qa` — all 4 stages must pass
5. Run `make release` — builds `dist/astrabash-vX.Y.Z.tar.gz`
6. Verify: `sha256sum -c dist/astrabash-vX.Y.Z.sha256`
7. Tag: `git tag vX.Y.Z`
8. Push: `git push upstream vX.Y.Z`
9. Create GitHub Release with the tar.gz and sha256 files

---

*Questions? Open a [GitHub Discussion](https://github.com/Alqudimi/AstraBash/discussions). We'd love to have you involved!*
