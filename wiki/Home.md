# AstraBash Wiki

> **AstraBash v2.3.0** — A production-grade modular runtime framework for Bash and Zsh.  
> Created by [Abdulaziz Alqudimi](https://github.com/Alqudimi) · [github.com/Alqudimi/AstraBash](https://github.com/Alqudimi/AstraBash)

This wiki is a deep-dive companion to the official documentation. It contains architectural
explanations, community patterns, extended examples, migration guides, internals references,
and engineering decisions that go beyond the surface-level docs.

---

## 🚀 Start Here

| If you are... | Go here |
|---|---|
| **New to AstraBash** | [Quick Start](#getting-started) → [Installation Guide](Installation-Guide) → [First Tutorial](../docs/tutorials/01-hello-astrabash.md) |
| **A Bash/Zsh scripter** | [Module System](Module-System) → [API Reference](Module-API-Reference) → [Cookbook](Cookbook-File-Processing) |
| **A DevOps engineer** | [Boot Modes](Boot-Modes) → [Performance Guide](Performance-Guide) → [CI/CD Integration](CI-CD-Integration) |
| **Building a plugin** | [Plugin System](Plugin-System) → [Creating Plugins](Creating-Plugins) → [Plugin Examples](Plugin-Examples) |
| **Reading internals** | [Architecture Overview](Architecture-Overview) → [Boot Sequence](Boot-Sequence) → [Task Engine Internals](Task-Engine-Internals) |
| **Debugging an issue** | [Troubleshooting](Troubleshooting) → [Debugging Guide](Debugging-Guide) → [Error Handling](Error-Handling) |
| **Contributing** | [Contributing Guide](Contributing) → [Writing Tests](Writing-Tests) → [Module Best Practices](Module-Best-Practices) |

---

## Getting Started

### Installation (One Line)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)
```

### Manual Installation

```bash
git clone https://github.com/Alqudimi/AstraBash.git ~/.local/share/astrabash
echo 'source ~/.local/share/astrabash/astrabash.sh' >> ~/.bashrc
source ~/.bashrc
```

### Your First Script

```bash
#!/usr/bin/env bash
source ~/.local/share/astrabash/astrabash.sh

ab::import log str arr

ab::log::info "Hello, AstraBash!"
ab::log::success "Version: ${AB_VERSION}"

name="astrabash"
upper="$(ab::str::upper "${name}")"
ab::log::info "Uppercased: ${upper}"

# Array operations
declare -a items=("apple" "banana" "cherry")
ab::arr::each items _print_item
_print_item() { ab::log::info "  - $1"; }
```

### Verify Installation

```bash
bash bin/ab doctor      # 160+ diagnostic checks
bash bin/ab health      # quick health check
bash bin/ab info        # runtime version and stats
```

---

## Navigation

### 📖 Getting Started
| Page | Description |
|---|---|
| [Installation Guide](Installation-Guide) | All installation methods, requirements, verification |
| [Quick Start](Quick-Start) | Write your first AstraBash script in 5 minutes |
| [FAQ](FAQ) | Frequently asked questions |
| [Troubleshooting](Troubleshooting) | Common problems and solutions |
| [Migration Guide](Migration-Guide) | Migrate from plain Bash or older AstraBash versions |
| [Shell Compatibility](Shell-Compatibility) | Bash/Zsh version matrix and known differences |

### 🏗 Architecture & Internals
| Page | Description |
|---|---|
| [Architecture Overview](Architecture-Overview) | Four-layer architecture, 14 subsystems, design decisions |
| [Boot Sequence](Boot-Sequence) | Detailed trace of `source astrabash.sh` |
| [Boot Modes](Boot-Modes) | ultra/minimal/fast/scan/preload — when to use each |
| [Task Engine Internals](Task-Engine-Internals) | Async job state machine, file layout, `disown` semantics |
| [Lock Subsystem](Lock-Subsystem) | Atomic `mkdir(2)` mutex, stale lock detection |
| [Compat Layer](Compat-Layer) | Bash/Zsh abstraction API, known differences |
| [Internals Architecture](Internals-Architecture) | Deep runtime internals for contributors |

### 🧩 Module System
| Page | Description |
|---|---|
| [Module System](Module-System) | How modules work, lazy loading, manifests |
| [Creating Modules](Creating-Modules) | Step-by-step module development guide |
| [Module API Reference](Module-API-Reference) | All 29+ modules with complete function signatures |
| [Module Best Practices](Module-Best-Practices) | Naming, load guards, error handling, testing |

### 🔌 Plugin System
| Page | Description |
|---|---|
| [Plugin System](Plugin-System) | Plugin lifecycle, event hooks, vs modules |
| [Creating Plugins](Creating-Plugins) | Build a plugin from scratch |
| [Plugin Examples](Plugin-Examples) | Real-world plugin implementations |
| [Runtime API Reference](Runtime-API-Reference) | Runtime subsystem APIs available to plugins |

### 📡 Event & Concurrency Systems
| Page | Description |
|---|---|
| [Event System](Event-System) | Pub/sub API, built-in events, custom events |
| [Error Handling](Error-Handling) | `ab::error::*`, stack traces, exit codes |
| [Lock Subsystem](Lock-Subsystem) | File-based mutex API and internals |

### ⚡ Performance & Optimization
| Page | Description |
|---|---|
| [Performance Guide](Performance-Guide) | Boot modes, subshell cost, lazy loading |
| [Performance Tuning](Performance-Tuning) | Advanced optimization, profiling methodology |
| [Compatibility Matrix](Compatibility-Matrix) | Shell/OS/CI compatibility data |

### 🔧 Developer Guides
| Page | Description |
|---|---|
| [Testing Guide](Testing-Guide) | Running and writing tests |
| [Writing Tests](Writing-Tests) | Test infrastructure, helpers, assertions |
| [Debugging Guide](Debugging-Guide) | Runtime inspection, profiler, diagnostics |
| [Contributing](Contributing) | How to contribute, PR process, standards |
| [CI/CD Integration](CI-CD-Integration) | Using AstraBash in GitHub Actions, GitLab CI, etc. |
| [Configuration Reference](Configuration-Reference) | All environment variables and settings |

### 🍳 Cookbook (Real-World Examples)
| Page | Description |
|---|---|
| [File Processing](Cookbook-File-Processing) | Batch processing, transformation, monitoring |
| [Network & APIs](Cookbook-Network-APIs) | HTTP calls, API polling, webhooks |
| [DevOps Patterns](Cookbook-DevOps) | Deployment, health checks, rollbacks |
| [Parallel Execution](Cookbook-Parallel) | Task pools, fan-out/fan-in, parallel pipelines |

### 🔒 Security
| Page | Description |
|---|---|
| [Security Guide](Security-Guide) | Injection prevention, secret handling, permissions |
| [Environment Variables](Environment-Variables) | All AB_* variables, their types and defaults |
| [Advanced Patterns](Advanced-Patterns) | Power-user patterns and runtime extension techniques |

---

## Module Quick Reference

```bash
# ── Text & Format ──────────────────────────────────────────────────
ab::import str       # trim, upper, lower, replace, split, pad, contains
ab::import fmt       # banner, hr, align_left, align_right, table_row
ab::import format    # bytes, duration_s, number, percent, truncate
ab::import template  # render {{vars}}, escape_html, slug
ab::import color     # red, green, blue, bold, reset, rgb
ab::import ansi      # cursor_up, erase_line, style

# ── Data Structures ────────────────────────────────────────────────
ab::import arr       # push, pop, shift, each, map, filter, sort, unique
ab::import math      # add, sub, mul, div, mod, max, min, abs, pow, clamp
ab::import json      # get, set, array, object, parse, pretty, compact
ab::import store     # set/get/has/delete/list with TTL, typed storage

# ── I/O & System ──────────────────────────────────────────────────
ab::import log       # debug, info, success, warn, error, fatal (+ structured)
ab::import file      # read, write, append, exists, size, copy, move, watch
ab::import path      # join, dirname, basename, expand, relative, normalize
ab::import env       # require, default, export_all, load_file, list
ab::import os        # is_linux, is_macos, is_ci, distro, arch, kernel

# ── Async & Concurrency ────────────────────────────────────────────
ab::import task      # run_async, wait, status, output, run_parallel, pool
ab::import mutex     # acquire, release, with, try_acquire, is_held
ab::import retry     # run, with_timeout, exponential_backoff

# ── DevOps ────────────────────────────────────────────────────────
ab::import http      # get, post, put, delete, download, with_auth
ab::import git       # status, branch, commit, tag, log, diff
ab::import docker    # build, run, push, pull, images, containers, exec

# ── UI & Interaction ──────────────────────────────────────────────
ab::import spinner   # start, stop, update, with_spinner
ab::import progress  # bar, percent, step, finish
ab::import prompt    # ask, confirm, choose, password, multi_select
ab::import table     # render tabular data with alignment

# ── Utilities ─────────────────────────────────────────────────────
ab::import time      # now, format, elapsed, sleep_until, timestamp, diff
ab::import crypto    # sha256, md5, base64_encode, base64_decode, random_hex
ab::import notify    # send, info, warn, error, success (desktop notifications)
ab::import clipboard # copy, paste, clear, copy_file
ab::import uuid      # v4, v5, is_valid
ab::import semver    # compare, gte, lte, increment, parse
```

---

## Runtime API Quick Reference

These are always available after `source astrabash.sh` — no `ab::import` needed:

```bash
# Module management
ab::import <name> [name...]    # lazy-import one or more modules
ab::require <name>             # import or exit with error

# Event system
ab::events::on EVENT HANDLER   # subscribe
ab::events::off EVENT HANDLER  # unsubscribe
ab::events::emit EVENT [args]  # fire synchronously
ab::events::once EVENT HANDLER # subscribe, auto-unsubscribe after first fire
ab::events::wait_for EVENT     # block until event fires

# Locking
ab::lock::acquire NAME [TIMEOUT_SECS]
ab::lock::release NAME
ab::lock::with NAME COMMAND... | ab::lock::with_timeout TIMEOUT NAME COMMAND...

# Registry
ab::registry::is_loaded NAME   # → 0/1
ab::registry::list_modules     # print all loaded module IDs
ab::registry::stats            # fork-free stats: count, loaded

# Cache
ab::cache::l1::set KEY VALUE [TTL]
ab::cache::l1::get KEY
ab::cache::l2::set KEY VALUE [TTL]
ab::cache::l2::get KEY

# Error handling
ab::error::throw MESSAGE [CODE]
ab::error::context KEY VALUE
ab::error::last_message

# Context (call-stack scoped)
ab::context::set KEY VALUE
ab::context::get KEY
ab::context::push KEY VALUE
ab::context::pop KEY

# Capabilities
ab::capability::has NAME       # → 0/1
ab::capability::require NAME   # → 0 or fatal error
ab::capability::backend NAME   # → backend name (e.g., "jq" or "python3")
```

---

## Key Design Decisions

| Decision | Rationale |
|---|---|
| `mkdir(2)` for locks, not `flock` | `flock` is Linux-only; `lockfile` requires procmail. `mkdir(2)` is atomic on every POSIX filesystem. |
| `_AB_TASK_LAST_ID` output param, not `$(return)` | `$()` spawns a subshell that kills background jobs. Output params avoid subshells. |
| `:-` in load guard | `set -u` errors on unset vars. `${_AB_MOD_X:-}` safely returns empty string when unset. |
| 2-space indentation | Shell code nests deeply. 4-space indentation pushes code off the right edge regularly. |
| No external test framework | Zero runtime dependencies. `bats` is available for development, but the built-in runner is always available on any machine with Bash. |
| Topological sort for deps | Module A depending on B depending on C must source C before B before A. Kahn's algorithm guarantees correct order and detects cycles. |
| `disown` for async tasks | Without `disown`, the shell keeps background jobs in its job table and waits for them on exit, breaking true async. `disown` removes them from the table. |
| Manifests as bash files, not YAML/TOML | Zero external parsing dependencies. A manifest is just a bash file that sets variables — `source manifest.sh` is the parser. |

---

## Community & Links

| Resource | URL |
|---|---|
| 📦 Repository | [github.com/Alqudimi/AstraBash](https://github.com/Alqudimi/AstraBash) |
| 📖 Official Docs | [docs/introduction/overview.md](../docs/introduction/overview.md) |
| 🐛 Report a Bug | [Issues → New Bug Report](https://github.com/Alqudimi/AstraBash/issues/new?template=bug_report.md) |
| ✨ Request a Feature | [Issues → Feature Request](https://github.com/Alqudimi/AstraBash/issues/new?template=feature_request.md) |
| 💬 Discussions | [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions) |
| 🔒 Security | [Security Advisories](https://github.com/Alqudimi/AstraBash/security/advisories/new) |
| 📋 Changelog | [CHANGELOG.md](../CHANGELOG.md) |
| 🗺 Roadmap | [ROADMAP.md](../ROADMAP.md) |

---

*Version: 2.3.0 · License: MIT · Maintainer: Abdulaziz Alqudimi*
