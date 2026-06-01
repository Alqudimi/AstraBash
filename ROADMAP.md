# AstraBash Roadmap

This document outlines the development direction for AstraBash. Roadmap items are subject to change based on community feedback and technical discoveries.

---

## Current Stable: v2.3.0

**Released:** 2024

The current stable release includes:
- 29+ modules across all functional categories
- 14 core runtime subsystems
- 4 boot modes (fast, minimal, scan, preload)
- File-based mutex with stale-lock recovery
- Async task engine with callbacks, pooling, parallel execution
- Plugin system with lifecycle hooks and event bus
- 1517+ test assertions across 40+ test files
- Cross-shell compatibility (Bash 4.4+, Zsh 5.0+)
- Profiler with checkpoint API and top-N reporting
- Clipboard, notify, mutex, and format modules

---

## v2.4.0 — Performance & Bundling

**Target:** Q2 2024  
**Theme:** Developer experience and deployment

### Planned Features

#### Native Acceleration Layer
- Compiled helper for performance-critical operations (string manipulation, regex)
- Optional `native/` directory with pre-built binaries
- Transparent fallback to pure-Bash implementations
- Benchmark: target 10× speedup for `str::*` operations in tight loops

#### Single-File Bundle (`ab bundle`)
- Generate a self-contained, portable single-file version of AstraBash
- All modules inlined, no directory dependencies
- Suitable for embedding in Docker images, deployment artifacts
- Target file size < 500KB for the standard bundle

#### Enhanced Autoload Map
- Function-level dependency tracking
- Partial loading: only source the functions actually called
- Map validation command: `ab generate --verify`

#### New Modules
- `crypto::hash` — SHA256/MD5 without external dependencies
- `net::dns` — DNS resolution utilities
- `sys::cgroup` — cgroup/namespace awareness for containerized scripts

---

## v2.5.0 — Interactive Experience

**Target:** Q3 2024  
**Theme:** Shell-as-platform

### Planned Features

#### Interactive REPL (`ab repl`)
- Full AstraBash interactive shell with tab completion
- Module browser and function discovery
- History search across sessions
- Persistent session variables

#### Enhanced Completion System
- Bash and Zsh completion scripts for all `ab` CLI commands
- Per-module completion for `ab::*` functions
- Dynamic completion based on loaded modules

#### Module Hot-Reload
- Reload a module without restarting the shell
- `ab::reload mymodule` command
- Useful for module development workflows

#### Documentation Viewer (`ab docs`)
- Terminal-based documentation browser
- `ab docs task` — view task module docs in pager
- `ab docs --search "parallel"` — search across all docs

---

## v3.0.0 — Compiler & Type System

**Target:** 2025  
**Theme:** Advanced engineering platform  
**Note:** Contains breaking changes to public API

### Planned Features

#### Static Type Checking
- Optional `ab::typed` decorator for function parameter types
- Type errors reported at import time (not runtime)
- Integration with LSP for editor support

#### Compiled Modules
- Write performance-critical modules in a compiled language (Go/Rust)
- Seamless integration with the module loader
- Same `ab::import` interface

#### Dependency Pinning
- `AstraBash.lock` file for reproducible installations
- Module version resolution algorithm
- `ab lock` command to generate lockfile

#### Breaking Changes (v3.0)
- Minimum Bash: 5.0 (dropping 4.x support)
- Manifest format v3 (with backward compatibility layer)
- Plugin API v2 (structured event data instead of string args)

---

## Ongoing Work (All Versions)

### Documentation
- Complete API reference for all 29+ modules
- Video tutorials for beginner onboarding
- Interactive examples (runnable in browser)
- Translation program for major languages

### Testing
- Property-based testing for string and math modules
- Fuzzing harness for the template engine
- Cross-platform CI matrix (Ubuntu, macOS, Alpine, Arch)
- Performance regression detection in CI

### Community
- Module registry / ecosystem index
- Plugin directory
- "Awesome AstraBash" curated list
- Regular release cadence (bugfix patches monthly, features quarterly)

---

## Ideas Under Consideration

These are not committed — they need more design work or community validation:

- **`ab serve`** — HTTP server mode for script-based microservices
- **`ab watch`** — File watcher with script re-execution on change
- **`ab fmt`** — AstraBash-aware code formatter (beyond shfmt)
- **`ab lint`** — AstraBash-specific linting (beyond shellcheck)
- **Module marketplace** — Community module discovery and installation
- **Windows/WSL2 support** — Compatibility layer for Windows Subsystem for Linux

---

## How to Influence the Roadmap

1. **GitHub Discussions** — Vote on existing proposals or start new ones
2. **GitHub Issues** — File detailed feature requests with use-case descriptions
3. **Pull Requests** — Implement features and submit for review
4. **RFC Process** — Major features follow a Request for Comments process

Roadmap priorities are driven by:
1. Security fixes (always highest priority)
2. Bug fixes affecting production use
3. Community-voted feature requests
4. Maintainer-driven architectural improvements

---

## Version Support Policy

| Version | Status | Support Ends |
|---|---|---|
| 2.3.x | ✅ Current stable | 12 months after v2.4.0 release |
| 2.2.x | 🔒 Security fixes only | 6 months after v2.3.0 release |
| 2.1.x | ⛔ End of life | Ended |
| 2.0.x | ⛔ End of life | Ended |
| < 2.0 | ⛔ End of life | Ended |

---

*Last updated: 2024 · Maintained by [Abdulaziz Alqudimi](https://github.com/Alqudimi)*
