# AstraBash Documentation

Welcome to the AstraBash documentation — the complete reference for the AstraBash modular runtime framework for Bash and Zsh.

**Version:** 2.3.12 | **Repository:** [github.com/Alqudimi/AstraBash](https://github.com/Alqudimi/AstraBash)

---

## Getting Started

| Guide | Description |
|---|---|
| [Quick Start](quickstart/index.md) | Your first AstraBash script in 5 minutes |
| [Installation](installation/index.md) | All installation methods, platforms, Docker |
| [Tutorial 1: Hello, AstraBash!](tutorials/01-hello-astrabash.md) | Modules, imports, logging |
| [Tutorial 2: Data Structures](tutorials/02-data-structures.md) | Arrays, math, strings, store |
| [Tutorial 3: Async Tasks](tutorials/03-async-tasks.md) | Parallel execution, task engine |
| [Migration from Plain Bash](migration/from-plain-bash.md) | Incrementally adopt AstraBash |

---

## Core Concepts

| Concept | Description |
|---|---|
| [Architecture Overview](architecture/overview.md) | 4-layer architecture, 14 subsystems |
| [Boot Sequence](runtime/boot-sequence.md) | Detailed boot trace, all 8 phases |
| [Module System](module-system/overview.md) | How modules work, catalog of 29+ |
| [Plugin System](plugin-system/creating-plugins.md) | Event-driven runtime extensions |
| [Event System](event-system/index.md) | Publish-subscribe communication |
| [Autoloading](autoloading/index.md) | Lazy loading engine internals |
| [Dependency Resolution](dependency-resolution/index.md) | Topological sort, DAG |
| [Manifests](manifests/format.md) | Module manifest file format |

---

## API Reference

| Reference | Description |
|---|---|
| [API Index](api/index.md) | Complete function reference for all modules |
| [Environment Variables](reference/environment-variables.md) | All `AB_*` configuration |
| [Exit Codes](reference/exit-codes.md) | Return values from all functions |
| [Error Codes](reference/error-codes.md) | Error messages and their meanings |
| [Naming Conventions](reference/naming-conventions.md) | Functions, variables, files |

---

## Runtime Internals

| Subsystem | Description |
|---|---|
| [Boot Sequence](runtime/boot-sequence.md) | Full boot trace with timing |
| [Task Engine](internals/task-engine.md) | Async execution internals |
| [Lock Subsystem](internals/lock-subsystem.md) | Atomic `mkdir(2)` mutex |
| [Runtime Hooks](advanced/runtime-hooks.md) | Events, signals, context, profiler |
| [Shell Compatibility](shell-compatibility/index.md) | Bash/Zsh compat patterns |

---

## Developer Guides

| Guide | Description |
|---|---|
| [Creating Modules](module-system/creating-modules.md) | Step-by-step module development |
| [Creating Plugins](plugin-system/creating-plugins.md) | Plugin lifecycle and hooks |
| [Testing Guide](testing/guide.md) | Writing tests, async patterns, common mistakes |
| [CI/CD Integration](ci-cd/integration.md) | GitHub Actions, GitLab CI, Jenkins |
| [Build System](build-system/index.md) | Makefile targets, QA pipeline |
| [Debugging Guide](debugging/guide.md) | Diagnostics, profiler, common errors |
| [Performance Tuning](advanced/performance-tuning.md) | Subshell costs, caching, parallel |
| [Profiling](profiling/index.md) | Profiler API, boot profiling, benchmarks |
| [Security Guide](security/guide.md) | Input validation, secrets, plugins |
| [Contributor Guide](contributor-guide/index.md) | How to contribute |
| [Diagnostics](diagnostics/index.md) | `ab doctor`, runtime inspection |

---

## Real-World Examples

| Example | Description |
|---|---|
| [Cookbook Index](cookbook/index.md) | File processing, APIs, DevOps, parallel |
| [Parallel Processing](examples/parallel-processing.md) | Fan-out/fan-in, worker pools, progress |
| [Deployment Scripts](examples/deployment-scripts.md) | Blue-green deploy, migrations, releases |
| [System Administration](examples/system-administration.md) | Inventory, monitoring, multi-server |

---

## Man Pages

```bash
man ab           # CLI reference
man astrabash    # concepts and overview
man astrabash-modules  # module catalog
man ab-generate  # regenerate discovery files
man ab-new       # scaffold new components
man ab-inspect   # module information
```

Or view online:
- [man/man1/ab.1](../man/man1/ab.1)
- [man/man7/astrabash.7](../man/man7/astrabash.7)
- [man/man7/astrabash-modules.7](../man/man7/astrabash-modules.7)

---

## Wiki

The [GitHub Wiki](https://github.com/Alqudimi/AstraBash/wiki) contains supplementary docs, community patterns, and quick references:

- [Home](../wiki/Home.md) — Navigation hub
- [FAQ](../wiki/FAQ.md) — Common questions
- [Troubleshooting](../wiki/Troubleshooting.md) — Problem solutions
- [Module API Reference](../wiki/Module-API-Reference.md) — Quick API lookup
- [Runtime API Reference](../wiki/Runtime-API-Reference.md) — Runtime functions
- [Boot Modes](../wiki/Boot-Modes.md) — Speed comparison
- [Architecture Overview](../wiki/Architecture-Overview.md) — Visual summary

---

## Documentation Structure

```
docs/
  index.md                    ← this file
  quickstart/                 ← 5-minute start
  installation/               ← all install methods
  tutorials/                  ← step-by-step learning
  module-system/              ← module concepts + creation
  plugin-system/              ← plugin creation
  api/                        ← complete function reference
  architecture/               ← system design
  runtime/                    ← boot sequence
  internals/                  ← deep technical docs
  event-system/               ← events, subscriptions
  autoloading/                ← lazy loading engine
  dependency-resolution/      ← dep graph
  manifests/                  ← manifest format
  advanced/                   ← hooks, performance
  profiling/                  ← profiler guide
  shell-compatibility/        ← Bash/Zsh compat
  testing/                    ← test guide
  ci-cd/                      ← CI integration
  build-system/               ← Makefile reference
  debugging/                  ← debug guide
  diagnostics/                ← diagnostic tools
  security/                   ← security guide
  migration/                  ← from plain Bash
  contributor-guide/          ← contributing
  reference/                  ← env vars, exit codes, etc.
  cookbook/                   ← real-world examples
  examples/                   ← complete scripts

wiki/                         ← GitHub Wiki pages
man/man1/                     ← CLI man pages
man/man7/                     ← concept man pages
```
