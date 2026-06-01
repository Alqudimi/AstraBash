# Documentation Contribution Guide

How to write, improve, and maintain AstraBash documentation.

---

## Documentation Structure

```
AstraBash/
├── README.md                  ← Project overview (GitHub landing page)
├── QUICKSTART.md              ← 5-minute quick start
├── INSTALL.md                 ← Detailed installation guide
├── GETTING_STARTED.md         ← Tutorial for absolute beginners
├── CONTRIBUTING.md            ← Contributor process
├── CHANGELOG.md               ← Release notes
├── docs/                      ← Full documentation (mkdocs-ready)
│   ├── index.md               ← Docs home
│   ├── introduction/          ← Philosophy and overview
│   ├── api/                   ← Public API reference
│   │   ├── index.md           ← All modules in one page
│   │   └── modules/           ← Per-module API docs
│   ├── architecture/          ← Internal design docs
│   ├── tutorials/             ← Step-by-step guides
│   ├── cookbook/              ← Real-world recipes
│   ├── performance/           ← Performance guide
│   ├── internals/             ← Runtime internals
│   ├── module-system/         ← Module development
│   ├── plugin-system/         ← Plugin development
│   └── testing/               ← Test infrastructure
└── wiki/                      ← GitHub Wiki pages
    ├── Home.md                ← Wiki entry point
    ├── Architecture-Overview.md
    ├── Module-API-Reference.md
    └── ...                    ← Topic pages
```

---

## Writing Philosophy

Good AstraBash documentation follows these principles:

### Show Code First

Every feature explanation should lead with a working code example. The reader should be able to copy-paste and run it immediately.

```markdown
# ❌ Too theoretical
The `ab::str::trim` function removes leading and trailing whitespace 
from a string by scanning for the first and last non-whitespace character.

# ✅ Code first, then explanation
### `ab::str::trim STRING`
Remove leading and trailing whitespace.

```bash
ab::str::trim "  hello world  "   # → "hello world"
ab::str::trim ""                  # → "" (empty is safe)
```
```

### Parameters Before Prose

Document function signatures with a clear parameter table, then explain.

```markdown
### `ab::retry::run [OPTIONS] CMD [ARGS...]`

| Option | Default | Description |
|---|---|---|
| `--max N` | `3` | Maximum attempts |
| `--delay S` | `1` | Initial delay in seconds |
| `--backoff F` | `2` | Exponential multiplier |

Run CMD with retry logic. Returns 0 on success, last exit code on exhaustion.
```

### Include Production Examples

Every module doc page should end with a realistic, production-quality example that shows how the module is used in real scenarios — not just isolated function calls.

### Link Everything

Cross-link liberally. Every mention of a module or concept should link to its documentation:
- `[task module](../../docs/api/modules/task.md)`
- `[store module](../index.md#store)`
- `[Performance Guide](../../docs/performance/index.md)`

---

## Module API Documentation Template

When adding a new module, create `docs/api/modules/<name>.md`:

```markdown
# <module> — Short Description

One-line description of what the module does.

```bash
ab::import <module>
```

---

## Overview

2-3 paragraph overview of the module's purpose and capabilities.
Include a minimal working example here.

---

## Category 1: Main Feature

### `ab::<module>::main_function PARAM1 [PARAM2]`

Description of what the function does.

**Parameters:**
- `PARAM1` — required parameter description
- `PARAM2` — optional parameter description (default: `default_value`)

```bash
# Basic usage
ab::<module>::main_function "value"

# With optional parameter
ab::<module>::main_function "value" "override"
```

---

## Production Example

A realistic, complete script showing the module in real use.

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import <module> log

# Real-world usage...
```

---

## See Also

- [Related module](related.md) — brief description
- [Cookbook: Category](../../docs/cookbook/index.md#section)
```

---

## Wiki Page Guidelines

Wiki pages are shorter than docs/ pages and link to them:

- **Purpose:** Quick reference, supplementary material, community patterns
- **Length:** 50–250 lines
- **Links:** Always link to the canonical `docs/` page for deep content
- **Freshness:** Update when the linked doc is updated

---

## Writing Style

### Tense

- **Active present tense:** "The `str` module provides string operations" (not "The str module will provide...")
- **Imperative for instructions:** "Run `make qa` before submitting." (not "You should run...")

### Code Blocks

Always specify the language:

````markdown
```bash
# Shell code
ab::import log
```

```json
{"key": "value"}
```

```
# Generic (no highlighting) — use for output/terminal session
$ ab version
AstraBash 2.3.0
```
````

### Admonitions

Use blockquotes for important notices:

```markdown
> **Warning:** Never use `$(ab::task::run_async ...)` — read `_AB_TASK_LAST_ID` instead.

> **Note:** This function requires Bash 5.0+ or Zsh 5.4+ for millisecond precision.

> **Tip:** Set `AB_BOOT_MODE=minimal` for scripts that only use a few modules.
```

### Tables

Use tables for:
- Parameter documentation
- Option flags
- Comparison matrices
- Environment variables

---

## Documentation CI Validation

The `validate-docs.sh` script checks:
- All links in docs/ point to existing files
- All code blocks are properly fenced
- No broken cross-references between docs/

Run before committing:

```bash
bash .github/scripts/validate-docs.sh
```

The docs workflow (`.github/workflows/docs.yml`) runs this check on every PR.

---

## Updating the Changelog

When your code change is ready:

```bash
# Edit CHANGELOG.md
# Find the [Unreleased] section (or create it)
# Add your change under the appropriate heading:

## [Unreleased]

### Added
- `modules/uuid` — UUID v1/v4 generation and validation

### Fixed
- `runtime/events.sh` — handler called once per emit (was called N times)

### Changed
- `modules/str::trim` now handles null bytes safely
```

Follow [Keep a Changelog](https://keepachangelog.com) format exactly.

---

## Submitting Documentation Changes

1. Documentation-only PRs are welcome and encouraged
2. Use commit type `docs` in your commit message: `docs(api): add uuid module reference`
3. For large documentation additions, open an issue first to discuss scope
4. For typo fixes and minor improvements, submit directly

See [Contributing Guide](../../CONTRIBUTING.md) for the full PR process.

---

## See Also

- [CONTRIBUTING.md](../../CONTRIBUTING.md) — full contributor guidelines
- [docs/index.md](../index.md) — documentation home
- [Tutorial 6: Contributing](../tutorials/06-contributing.md) — code contribution walkthrough
