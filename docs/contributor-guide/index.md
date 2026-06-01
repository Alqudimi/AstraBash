# Contributor Guide

Welcome to the AstraBash contributor community! This guide covers everything you need to make your first contribution.

---

## Ways to Contribute

You don't have to write code to contribute. Here are all the ways to help:

| Contribution | Impact | Effort |
|---|---|---|
| Fix a typo in documentation | Small | Very low |
| Add an example to the cookbook | Medium | Low |
| Report a bug with a reproduction case | High | Low |
| Fix a bug | High | Medium |
| Improve test coverage | High | Medium |
| Add a new module | Very high | High |
| Improve performance | Very high | High |

---

## First-Time Contributors

### 1. Good First Issues

Look for issues labeled [`good first issue`](https://github.com/Alqudimi/AstraBash/labels/good%20first%20issue) on GitHub. These are specifically chosen for new contributors.

### 2. Documentation Contributions

Documentation PRs are especially welcome and require no Bash expertise:
- Fix unclear explanations
- Add examples to API reference
- Correct typos or grammar
- Translate content

### 3. Testing Contributions

Help increase test coverage:
- Add tests for edge cases in existing modules
- Add tests for error paths
- Improve test organization

---

## Development Environment Setup

```bash
# 1. Fork and clone
git clone https://github.com/YOUR_USERNAME/AstraBash.git
cd AstraBash

# 2. Add upstream
git remote add upstream https://github.com/Alqudimi/AstraBash.git

# 3. Install development tools
# Ubuntu/Debian:
sudo apt-get install -y bash shellcheck
curl -L https://github.com/mvdan/sh/releases/download/v3.7.0/shfmt_v3.7.0_linux_amd64 \
  -o /usr/local/bin/shfmt && chmod +x /usr/local/bin/shfmt

# macOS:
brew install bash shellcheck shfmt

# 4. Verify setup
make qa
# All 4 stages must pass
```

---

## Development Workflow

### Branch Naming

```bash
git checkout -b feature/add-json-pretty-print
git checkout -b fix/lock-timeout-off-by-one
git checkout -b docs/improve-task-examples
git checkout -b perf/eliminate-subshell-in-str-trim
```

### Before Every Commit

```bash
# Format code
make fmt

# Static analysis
make shellcheck

# Run affected tests
bash tests/modules/test_mymodule.sh

# Full QA (before PR)
make qa
```

### Commit Message Format

```
type(scope): short imperative description

type:   feat | fix | docs | test | perf | refactor | chore | security
scope:  module name, subsystem name, or "ci", "docs", "build"

Examples:
  feat(modules): add format module with bytes/duration/number
  fix(lock): correct inverted timeout condition in acquire loop
  docs(api): complete task module API reference
  test(task): add run_pool and map/filter tests
  perf(events): replace grep subshell with case-match in on()
```

---

## Code Review Process

PRs are reviewed by the maintainer. Typical timeline:
- First response: within 5–7 business days
- Review rounds: 1–3 (depends on complexity)
- Merge: after all review comments addressed and CI passes

During review, the reviewer will check:
1. **Correctness** — does it work as claimed?
2. **Tests** — is behavior tested? Edge cases covered?
3. **Shell compatibility** — Bash 4.4+ and Zsh 5.0+?
4. **Performance** — no new subshell spawns in hot paths?
5. **Naming conventions** — strictly follows the convention
6. **Documentation** — API docs and CHANGELOG updated?

---

## Architecture Decisions

Understanding these decisions helps you write code that fits naturally:

### Why file-based locks instead of `flock`?

`flock` is Linux-specific and not available on macOS. The `mkdir(2)` approach works on all POSIX systems.

### Why `_AB_TASK_LAST_ID` instead of return values?

Bash functions can only return integers (exit codes). String return values require subshells `$()`. Subshells kill async tasks (they wait for background jobs). The global variable approach is the only way to return a string from a function without a subshell.

### Why not Bats for testing?

Bats is a good framework, but it adds an external dependency. AstraBash's own test infrastructure is simpler, has no dependencies, and is sufficient for the project's needs.

### Why 2-space indentation instead of 4?

Shell scripts have many levels of nesting (function → if → for → case). 4-space indentation quickly pushes code off the right margin. 2-space is the community standard for shell (`shfmt` default).

---

## Module Development Standards

See [Creating Modules](../module-system/creating-modules.md) for the complete guide.

Quick checklist for module PRs:
```
[ ] Load guard is the first two executable lines
[ ] AB_MODULE_EXPORTS lists EVERY public function (exactly)
[ ] No Bash-only syntax (use compat layer)
[ ] Safe arithmetic: counter=$(( counter + 1 ))
[ ] printf always uses format strings
[ ] Tests: tests/modules/test_<name>.sh with ≥ 10 assertions
[ ] bash bin/ab generate run
[ ] make qa passes all 4 stages
[ ] docs/api/modules.md updated
[ ] CHANGELOG.md [Unreleased] updated
```

---

## Getting Help

Stuck on something while contributing? Options:
- Comment on the PR or issue with your question
- Ask in [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions)
- Read the relevant skill documentation in `.agents/skills/`

We want you to succeed. Don't hesitate to ask.

---

## Recognition

All contributors are recognized in:
- Git history (your name in commits)
- The GitHub Contributors page
- Explicit credit in CHANGELOG.md for significant contributions
