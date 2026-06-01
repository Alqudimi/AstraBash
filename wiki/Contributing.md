# Contributing

> Quick reference for AstraBash contributors. For the complete guide, see
> [CONTRIBUTING.md](../CONTRIBUTING.md).

---

## Quick Start

```bash
# 1. Fork https://github.com/Alqudimi/AstraBash on GitHub

# 2. Clone your fork
git clone https://github.com/YOUR_USERNAME/AstraBash.git
cd AstraBash
git remote add upstream https://github.com/Alqudimi/AstraBash.git

# 3. Install dev dependencies
sudo apt-get install -y shellcheck   # or: brew install shellcheck
# Install shfmt: https://github.com/mvdan/sh/releases

# 4. Verify your setup — all 4 stages must pass
make qa

# 5. Create a branch
git checkout -b feature/my-feature

# 6. Make changes (see coding standards below)
# ...

# 7. Format + test
make fmt          # auto-format with shfmt
make shellcheck   # static analysis
make test         # 40+ test files, 1517+ assertions
make test-health  # 162-assertion health gate

# 8. Push and open a PR
git push origin feature/my-feature
```

---

## The 4-Stage QA Pipeline

Every PR must pass all four stages in order:

```
Stage 1: make fmt-check    — shfmt formatting check (~31s)
Stage 2: make shellcheck   — shellcheck static analysis (~29s)
Stage 3: make test         — 1517+ assertions (~120s)
Stage 4: make test-health  — 162 health assertions (~11s)

Total CI time: ~3 minutes

Run locally: make qa  (all four stages)
```

---

## What Makes a Good PR

| Requirement | Details |
|---|---|
| Tests included | Every change needs corresponding tests |
| CHANGELOG updated | Add to `[Unreleased]` section |
| Conventional commit | `type(scope): description` format |
| All QA stages pass | `make qa` must exit 0 |
| No new shellcheck warnings | `make shellcheck` must be clean |
| Docs updated | New modules need API docs + CHANGELOG entry |

---

## Contribution Types

| Type | Where | Requirements |
|---|---|---|
| 🐛 Bug fix | Any module or runtime | Regression test + CHANGELOG |
| 💡 New module | `modules/<name>/` | Tests + manifest + CHANGELOG |
| 🔌 New plugin | `plugins/<name>/` | Tests + CHANGELOG |
| ⚡ Performance | Any | Before/after benchmark data in PR description |
| 📝 Documentation | `docs/` or `*.md` | Code examples must work |
| 🔒 Security | — | See SECURITY.md — do NOT open a public issue |

---

## Code Style at a Glance

```bash
# ── Naming conventions ────────────────────────────────────────────────────────
ab::module::verb()       # public API function
_ab_module_internal()    # private helper
_AB_MODULE_STATE         # internal state variable
AB_BOOT_MODE             # public environment variable

# ── Load guard (EVERY module) ─────────────────────────────────────────────────
[[ -n "${_AB_MOD_MYMODULE_LOADED:-}" ]] && return 0
readonly _AB_MOD_MYMODULE_LOADED=1

# ── Safe arithmetic (CRITICAL — never use (( expr )) with set -e at zero) ─────
count=$(( count + 1 ))   # ✅ always safe
(( count++ ))            # ❌ exits when count=0

# ── Printf with format string (ALWAYS) ────────────────────────────────────────
printf '%s\n' "${val}"   # ✅ correct
printf "${val}"          # ❌ injection risk

# ── Cross-shell compatibility ─────────────────────────────────────────────────
ab::compat::upper "${var}"   # ✅ works on bash4, bash5, zsh
echo "${var^^}"              # ❌ bash-only

# ── Function call: capture task IDs ───────────────────────────────────────────
ab::task::run_async work     # ✅ returns immediately
TID="${_AB_TASK_LAST_ID}"   # ✅ capture output param

TID="$(ab::task::run_async work)"  # ❌ blocks for duration of task
```

---

## Module Checklist

Before submitting a module PR:

```
[ ] modules/<name>/<name>.sh      — implementation file exists
[ ] modules/<name>/manifest.sh    — manifest file exists
[ ] AB_MODULE_ID matches directory name
[ ] Load guard uses [[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]]
[ ] All public functions in AB_MODULE_EXPORTS
[ ] All public functions use ab::<name>::<verb> prefix
[ ] All private functions use _ab_<name>_<verb> prefix
[ ] All state variables use _AB_<NAME>_<VAR> prefix
[ ] tests/modules/test_<name>.sh — test file with ≥ 10 assertions
[ ] make qa passes
[ ] bash bin/ab generate run (autoload map updated)
[ ] CHANGELOG.md [Unreleased] section updated
```

---

## Plugin Checklist

```
[ ] plugins/<name>/plugin.sh         — implementation
[ ] plugins/<name>/plugin.manifest   — metadata
[ ] AB_PLUGIN_ID matches directory name
[ ] Both on_activate and on_deactivate implemented
[ ] Modules imported INSIDE on_activate (NOT at file top)
[ ] ALL event subscriptions (from on_activate) are unsubscribed in on_deactivate
[ ] Event handlers use || true on all operations
[ ] No exit 1 in handlers (use return 1)
[ ] Load guard: [[ -n "${_AB_PLUGIN_<NAME>_LOADED:-}" ]]
[ ] tests/plugins/test_<name>.sh exists
[ ] AB_PLUGINS_ENABLED=0 in all non-plugin test files
[ ] make qa passes
```

---

## Commit Message Format

```
type(scope): short description (max 72 chars)

Optional body explaining WHY (not what — the diff shows what).

Closes #123  (if applicable)
```

| Type | When to use |
|---|---|
| `feat` | New feature or module |
| `fix` | Bug fix |
| `docs` | Documentation only |
| `test` | New/updated tests |
| `perf` | Performance improvement |
| `refactor` | Internal refactoring, no API change |
| `chore` | Build, CI, tooling changes |
| `security` | Security fix |

**Examples:**

```
feat(modules): add format module with bytes/duration/number
fix(lock): correct inverted timeout check in acquire loop
docs(task): document _AB_TASK_LAST_ID output parameter pattern
test(task): add tests for run_pool and parallel fan-out
perf(events): replace grep subshell with case-match in on()
security(lock): sanitize lock names to prevent path traversal
```

---

## Branching Convention

```
feature/short-description     # new feature
fix/issue-number-description  # bug fix
docs/what-you-documented      # documentation only
perf/what-you-optimized       # performance
refactor/what-changed         # internal refactoring
security/issue-description    # security fix
```

---

## Review Criteria

Reviewers check for:

1. **Correctness** — does it do what it claims?
2. **Test coverage** — is the behavior tested thoroughly?
3. **Naming** — follows `ab::module::verb` and `_AB_MODULE_` conventions?
4. **No global leaks** — all function variables are `local`?
5. **Set -e safety** — no unsafe `(( expr ))` arithmetic?
6. **Printf safety** — format strings used?
7. **Cross-shell** — Bash 4.4+ and Zsh 5.0+ compatible?
8. **Performance** — no new subshell spawns in hot paths?
9. **Security** — no injection vectors?
10. **Docs** — API docs and CHANGELOG updated?

---

## See Also

- [CONTRIBUTING.md](../CONTRIBUTING.md) — complete contributor guide
- [Testing Guide](Testing-Guide) — writing and running tests
- [Creating Modules](Creating-Modules) — full module development guide
- [Creating Plugins](Creating-Plugins) — full plugin development guide
- [Code Style Guide](../docs/contributor/code-style.md) — detailed style reference
