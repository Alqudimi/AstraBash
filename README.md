<div align="center">

<img src="https://img.shields.io/badge/AstraBash-v2.3.29-6366f1?style=for-the-badge&logo=gnu-bash&logoColor=white" alt="AstraBash v2.3.29"/>
<img src="https://img.shields.io/badge/Bash-4.4%2B-4EAA25?style=for-the-badge&logo=gnu-bash&logoColor=white" alt="Bash 4.4+"/>
<img src="https://img.shields.io/badge/Zsh-5.0%2B-F15A24?style=for-the-badge" alt="Zsh 5.0+"/>
<img src="https://img.shields.io/badge/License-MIT-22c55e?style=for-the-badge" alt="MIT License"/>
<img src="https://img.shields.io/badge/Tests-1517%2B_Assertions-3b82f6?style=for-the-badge" alt="Tests"/>
<img src="https://img.shields.io/badge/Modules-46-f59e0b?style=for-the-badge" alt="46 Modules"/>

<br/>
<br/>

# AstraBash

### A production-grade modular runtime framework for Bash and Zsh

*Write shell scripts like a software engineer — with modules, namespaces, async tasks, type-safe stores, and a plugin ecosystem.*

<br/>

[**Quick Start**](#-quick-start) · [**AI-Friendly Guide**](docs/for-ai-models.md) · [**Runnable Examples**](examples/) · [**API Reference**](docs/api/index.md) · [**Wiki**](wiki/) · [**Contributing**](CONTRIBUTING.md)

<br/>

</div>

---

## Why AstraBash?

Shell scripting is powerful but fragile. Scripts grow into tangled monoliths, state leaks between functions, utilities are copy-pasted across repos, and debugging is painful. AstraBash solves this by bringing software-engineering discipline to the shell.

```bash
source astrabash.sh

ab::import log str task

ab::log::info "Starting pipeline"

ab::task::run_async process_data file1.csv
TID="${_AB_TASK_LAST_ID}"

ab::task::run_async process_data file2.csv
TID2="${_AB_TASK_LAST_ID}"

ab::task::wait "${TID}"
ab::task::wait "${TID2}"

ab::log::info "Pipeline complete"
```

This is real, production-ready shell code. No hacks. No globals. No mess.

---

## Feature Highlights

<table>
<tr>
<td width="50%">

### 🧩 Modular Architecture
29+ modules, each independently loadable. Import only what you need. Every module is idempotent — safe to import multiple times.

```bash
ab::import log str arr math task store
```

### ⚡ Multiple Boot Modes
```bash
AB_BOOT_MODE=fast     # ~2.4s – lazy loading (default)
AB_BOOT_MODE=minimal  # ~0.1s – kernel only
AB_BOOT_MODE=scan     # ~2.9s – rebuild registry
AB_BOOT_MODE=preload  # ~3.5s – eager load all
```

### 🔒 File-Based Mutex
Production-safe concurrency using atomic `mkdir(2)` — no `flock`, no race conditions.

```bash
ab::lock::acquire "my_resource" 10
# ... critical section ...
ab::lock::release "my_resource"
```

</td>
<td width="50%">

### 🚀 Async Task Engine
True background jobs with callbacks, pooling, and parallel execution.

```bash
ab::task::run_async curl https://api.example.com
TID="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID}"
ab::task::output "${TID}"
```

### 🔌 Plugin System
Extend the runtime with full lifecycle hooks and event subscriptions.

```bash
# plugins/myplugin/plugin.sh
ab::plugin::myplugin::on_activate() {
  ab::events::on "BOOT_COMPLETE" handler
}
```

### 🛡 Cross-Shell Compatible
Runs on Bash 4.4+ and Zsh 5.0+. The compat layer abstracts every shell difference.

```bash
ab::compat::declare_assoc my_map
ab::compat::assoc_set my_map "key" "value"
ab::compat::assoc_get my_map "key"
```

</td>
</tr>
</table>

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                        astrabash.sh                              │
│                    (Entry Point / Boot)                          │
└──────────────────────────┬──────────────────────────────────────┘
                           │
         ┌─────────────────▼─────────────────┐
         │          runtime/kernel.sh         │
         │   Module Loader · Boot Orchestrator│
         └──┬──────────┬──────────┬──────────┘
            │          │          │
   ┌────────▼───┐ ┌────▼────┐ ┌──▼──────────┐
   │  compat.sh  │ │event.sh │ │   lock.sh    │
   │  Cross-Shell│ │ Event   │ │  File Mutex  │
   │  Abstracts  │ │   Bus   │ │  (mkdir(2))  │
   └────────────┘ └─────────┘ └─────────────┘
            │          │          │
   ┌────────▼───────────▼──────────▼──────────┐
   │              Module Registry              │
   │    manifest.sh · autoload.map · cache    │
   └──────────────────┬────────────────────────┘
                      │ ab::import <name>
         ┌────────────▼────────────┐
         │     modules/ (29+)       │
         │  log · str · task · arr  │
         │  store · math · fmt ···  │
         └────────────┬────────────┘
                      │
         ┌────────────▼────────────┐
         │     plugins/ (opt-in)   │
         │  Activated at boot when │
         │  AB_PLUGINS_ENABLED=1   │
         └─────────────────────────┘
```

---

## Module Catalog

| Category | Modules |
|---|---|
| **Text** | `str`, `fmt`, `template`, `format` |
| **Data** | `arr`, `math`, `json`, `store`, `csv` |
| **I/O** | `log`, `file`, `path`, `env` |
| **System** | `os`, `sys`, `proc`, `net` |
| **Async** | `task`, `retry`, `mutex` |
| **DevOps** | `docker`, `git`, `http` |
| **UI** | `color`, `ansi`, `spinner`, `progress`, `prompt`, `table`, `ui` |
| **Utility** | `time`, `crypto`, `notify`, `clipboard` |
| **Runtime** | `cli`, `assert`, `cap`, `context` |

---

## Quick Start

### One-Line Install

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)
```

### Manual Install

```bash
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
bash install.sh
```

### First Script

```bash
#!/usr/bin/env bash
source ~/.local/share/astrabash/astrabash.sh

ab::import log str

ab::log::info "Hello from AstraBash!"
ab::log::info "Version: $(ab::version)"

name="world"
upper="$(ab::str::upper "${name}")"
ab::log::info "Uppercased: ${upper}"
```

### Shell Completions

Tab-completion for the `ab` CLI — commands, scaffold targets, and even real
module ids for `ab inspect <TAB>`:

```bash
# bash — add to ~/.bashrc
echo 'source ~/.local/share/astrabash/completions/bash/ab.bash' >> ~/.bashrc

# zsh — add to ~/.zshrc (fpath line must come BEFORE compinit)
echo 'fpath=(~/.local/share/astrabash/completions/zsh $fpath)' >> ~/.zshrc
echo 'autoload -Uz compinit && compinit' >> ~/.zshrc
```

### Stay Updated

```bash
ab outdated          # compare your version against the latest release tag
ab doctor --fix      # diagnose the environment and repair recoverable issues
```

`ab outdated` exits 0 when the comparison succeeded (up to date / update
available / ahead of the release tags) and 1 when it could not determine the
remote state — it never silently claims "up to date". Add `--json` for
machine-readable output.

---

## Runtime Internals

AstraBash boots in five stages:

| Stage | What happens |
|---|---|
| **1. Entry Guard** | Prevents double-sourcing; sets `AB_VERSION`, `AB_ROOT_DIR` |
| **2. Kernel Boot** | Loads `runtime/kernel.sh`; initializes 14 core subsystems |
| **3. Module Discovery** | Reads `autoload.map` (fast) or scans manifests (scan) |
| **4. Capability Detection** | Detects `json`, `http`, `hash` backend availability |
| **5. Plugin Activation** | Discovers and activates all plugins in `plugins/` |

See [Boot Sequence Deep Dive](docs/runtime/boot-sequence.md) for the complete trace.

---

## Performance

> Tests run on physical Linux hardware. Replit/cloud environments add ~2s subshell spawn overhead.

| Metric | Value |
|---|---|
| Minimal boot | **< 10ms** |
| Fast boot | **< 50ms** |
| `str::trim` (1000×) | **< 200ms** |
| `math::add` (500×) | **< 100ms** |
| 5 parallel tasks | **< 500ms** |
| Module import (cached) | **< 1ms** |

**Key optimization:** Lazy loading means you only pay for what you use. A script that imports `log` never pays for `task`'s async machinery.

```bash
# Profile any script instantly
AB_PROFILER_ENABLED=1 bash my-script.sh
```

---

## Testing

```bash
# Run full test suite (40+ test files, 1517+ assertions)
make test

# Run health check (162 assertions across all subsystems)
make test-health

# Run 4-stage QA pipeline
make qa

# Run benchmarks
make benchmark
```

Expected result: **all tests pass, zero failures**.

---

## Plugin Development

Create powerful runtime extensions in two files:

```
plugins/myplugin/
  plugin.sh          ← implementation + lifecycle hooks
  plugin.manifest    ← metadata + dependencies
```

```bash
# plugin.sh
ab::plugin::myplugin::on_activate() {
  ab::events::on "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::on "ERROR_THROWN"  ab::plugin::myplugin::_on_error
  ab::import log
}

ab::plugin::myplugin::_on_boot() {
  ab::log::info "[myplugin] Runtime ready"
}
```

See the [Plugin Development Guide](docs/plugin-system/creating-plugins.md) for the complete API.

---

## Contributing

AstraBash welcomes contributions from shell engineers of all skill levels.

- **Bug reports** → [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues)
- **Feature requests** → [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions)
- **Code contributions** → [Contributing Guide](CONTRIBUTING.md)
- **Documentation** → [Docs Contributing](docs/contributor-guide/documentation.md)

```bash
# Development setup
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
make qa  # Ensure all checks pass before submitting a PR
```

---

## Roadmap

| Version | Focus |
|---|---|
| **v2.4.0** | Native acceleration layer, `ab bundle` single-file output |
| **v2.5.0** | Interactive REPL (`ab repl`), enhanced completion |
| **v3.0.0** | Compiled helpers for performance-critical paths |

See the full [Roadmap](ROADMAP.md).

---

## Links

| Resource | Link |
|---|---|
| 🤖 AI Models Guide | [docs/for-ai-models.md](docs/for-ai-models.md) — for ChatGPT, Claude, DeepSeek, Gemini and every code-generating system |
| ▶️ Runnable Examples | [examples/](examples/) — complete, tested, copy-paste programs |
| 📖 Documentation | [docs/](docs/introduction/overview.md) |
| 🔧 API Reference | [docs/api/](docs/api/index.md) |
| 📚 Tutorials | [docs/tutorials/](docs/tutorials/) |
| 🍳 Cookbook | [docs/cookbook/](docs/cookbook/) |
| 🐛 Bug Reports | [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues) |
| 💬 Discussions | [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions) |
| 🔒 Security | [SECURITY.md](SECURITY.md) |
| 📋 Changelog | [CHANGELOG.md](CHANGELOG.md) |

---

## License

MIT License — Copyright © 2024 Abdulaziz Alqudimi

See [LICENSE](LICENSE) for the full text.

---

<div align="center">

**Built with discipline. Tested obsessively. Made for production.**

[GitHub](https://github.com/Alqudimi/AstraBash) · [Documentation](docs/introduction/overview.md) · [Issues](https://github.com/Alqudimi/AstraBash/issues)

</div>
