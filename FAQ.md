# Frequently Asked Questions

---

## General

**Q: What is AstraBash?**

AstraBash is a modular runtime framework for Bash and Zsh. It provides a module system, namespace conventions, async task execution, file-based locking, a key-value store, and a plugin ecosystem — transforming shell scripting from a fragile art into disciplined software engineering.

---

**Q: Why not just use Python or Go instead of shell?**

Sometimes Python or Go is the right choice. AstraBash is for when you *need* shell — integrating with existing shell pipelines, system administration scripts, DevOps tooling, CI/CD, or environments where only Bash is available. AstraBash makes those shell scripts maintainable, testable, and modular rather than encouraging you to avoid shell entirely.

---

**Q: Does it work with Zsh?**

Yes. AstraBash supports Bash 4.4+ and Zsh 5.0+. The `runtime/compat.sh` layer abstracts all shell differences. You can run the same script unmodified under both shells.

---

**Q: What version of Bash do I need?**

Bash 4.4 minimum. Bash 5.1+ is recommended for best compatibility. macOS ships with Bash 3.2 — install a modern Bash via Homebrew: `brew install bash`.

---

**Q: Is AstraBash production-ready?**

Yes. The framework includes:
- 1517+ test assertions across 40+ test files
- A 162-assertion health check gate
- Static analysis with shellcheck and shfmt
- File-based mutex using kernel-level atomic operations
- Cross-process state management for async tasks
- Stale-lock recovery with automatic dead-process detection

---

**Q: What is the performance overhead?**

On bare metal Linux, fast boot is < 50ms and minimal boot is < 10ms. A cached module import takes < 1ms. On cloud/containerized environments (NixOS, Replit), subshell spawn overhead (~50ms/spawn) dominates — not AstraBash itself.

---

## Installation

**Q: After install, `ab` says command not found.**

Your `~/.local/bin` is not in `$PATH`. Fix:
```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

---

**Q: Can I use AstraBash without installing?**

Yes:
```bash
source /path/to/AstraBash/astrabash.sh
ab::import log
ab::log::info "Works without install"
```

Set `AB_ROOT_DIR` to the AstraBash directory before sourcing if auto-detection fails.

---

**Q: How do I update AstraBash?**

```bash
cd /path/to/AstraBash
git pull
bash install.sh --yes
bash bin/ab generate   # regenerate autoload map
```

---

**Q: How do I uninstall?**

```bash
bash install.sh --uninstall
```

---

## Module System

**Q: Is importing a module more than once safe?**

Yes. Every module guards itself with an idempotency check:
```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
```

Importing the same module 100 times is equivalent to importing it once.

---

**Q: How do I find all available modules?**

```bash
ab::registry::list_modules       # lists all module IDs
ab info                          # shows full runtime info including all modules
```

Or browse the [Module API Reference](docs/api/modules.md).

---

**Q: Can I create my own module?**

Yes. See [Creating Modules](docs/module-system/creating-modules.md) for the complete guide. The short version:

```
modules/mymodule/
  mymodule.sh       ← implementation
  manifest.sh       ← metadata + exports
```

Then `bash bin/ab generate` to register it.

---

**Q: How does lazy loading work?**

In `fast` boot mode, AstraBash reads `generated/autoload.map` — a pre-built index of every function to its module file. When you call `ab::import task`, the kernel installs thin stub functions. The actual `task.sh` is only sourced when you call a task function for the first time.

---

**Q: What happens if `generated/autoload.map` is missing?**

The runtime silently falls back to `scan` mode, which re-scans all manifests. There is no crash — just a slightly slower boot.

---

## Async Tasks

**Q: Why shouldn't I use `$()` with `run_async`?**

Bash's `$()` creates a subshell that inherits all background jobs and **waits for them to finish** before returning. So `TID="$(ab::task::run_async sleep 60)"` blocks for 60 seconds — the task isn't async at all.

Always use:
```bash
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"
```

---

**Q: How do I get the output of a completed task?**

```bash
ab::task::run_async curl -s https://api.example.com
TID="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID}"
output="$(ab::task::output "${TID}")"
```

---

**Q: Can I run tasks in parallel?**

Yes, two ways:

```bash
# Explicit parallel (up to N concurrent)
ab::task::run_parallel --jobs 4 "cmd1" "cmd2" "cmd3" "cmd4"

# Multiple run_async calls
ab::task::run_async process "file1"; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async process "file2"; T2="${_AB_TASK_LAST_ID}"
ab::task::wait "${T1}"; ab::task::wait "${T2}"
```

---

**Q: How do I cancel a running task?**

```bash
ab::task::cancel "${TID}"    # SIGTERM then SIGKILL
ab::task::cancel_all          # cancel all running tasks
```

---

## Locking

**Q: Why use `mkdir` for locking instead of `flock`?**

`flock` requires a file descriptor and behaves differently across platforms (Linux vs macOS vs BSDs). Atomic `mkdir(2)` is a POSIX primitive — either it succeeds (lock acquired) or fails with EEXIST (lock held). It works identically everywhere, requires no file descriptors, and the lock directory contains metadata (PID, timestamp) for diagnostics.

---

**Q: What happens if a process crashes while holding a lock?**

AstraBash detects the dead process automatically. The next `acquire` call checks if the recorded PID is still alive. If the process is dead, the stale lock directory is removed and the lock is acquired cleanly.

---

**Q: Can locks work across different processes / subshells?**

Yes, but `AB_LOCK_DIR` must be `export`ed so all subprocesses share the same path:

```bash
export AB_LOCK_DIR="/tmp/my-app.locks"
ab::lock::acquire "resource"
```

---

## Performance

**Q: How do I make my script boot faster?**

1. Use `AB_BOOT_MODE=minimal` and import only what you need
2. Ensure `generated/autoload.map` exists and is current (`bash bin/ab generate`)
3. Import all modules at the top (one pass, not scattered across the script)
4. Avoid repeated subshell spawns in loops

---

**Q: How do I profile where time is being spent?**

```bash
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep -A 20 '\[profiler\]'
```

Or use the CLI:
```bash
ab profile my-script.sh
```

---

**Q: The tests take a long time on my machine. Is that normal?**

On containerized environments (Replit, GitHub Actions free tier), each subshell spawn takes ~50ms. With 40+ test files each spawning several subshells, the full suite can take 2–3 minutes. On physical hardware it typically completes in under 30 seconds.

Use `make test-runtime` or `make test-integration` to run subsets when iterating.

---

## Plugins

**Q: What's the difference between a module and a plugin?**

| | Module | Plugin |
|---|---|---|
| **Purpose** | Feature library (string ops, math, etc.) | Runtime extension (hooks, integrations) |
| **Load time** | On demand via `ab::import` | Automatically at boot |
| **Location** | `modules/<name>/` | `plugins/<name>/` |
| **Control** | `AB_BOOT_MODE` | `AB_PLUGINS_ENABLED` |

---

**Q: How do I disable plugins in tests?**

```bash
AB_PLUGINS_ENABLED=0 source astrabash.sh
```

Always do this in test files to prevent plugin interference.

---

**Q: Can I disable a single plugin without disabling all plugins?**

```bash
AB_PLUGIN_MYPLUGIN_ENABLED=0 source astrabash.sh
```

---

## Contributing

**Q: How do I report a bug?**

Open a [GitHub Issue](https://github.com/Alqudimi/AstraBash/issues/new?template=bug_report.md). Include:
- AstraBash version (`ab version`)
- Shell version (`bash --version` or `zsh --version`)
- Minimal reproduction case
- Expected vs actual behavior

---

**Q: How do I request a new feature?**

Open a [GitHub Discussion](https://github.com/Alqudimi/AstraBash/discussions) or a [Feature Request Issue](https://github.com/Alqudimi/AstraBash/issues/new?template=feature_request.md).

---

**Q: How do I contribute a new module?**

1. Read [Creating Modules](docs/module-system/creating-modules.md)
2. Follow the [Naming Conventions](docs/reference/naming-conventions.md)
3. Write tests in `tests/modules/test_<name>.sh`
4. Run `make qa` — all 4 stages must pass
5. Submit a pull request using the [PR template](.github/PULL_REQUEST_TEMPLATE.md)

---

*Still have a question? Open a [GitHub Discussion](https://github.com/Alqudimi/AstraBash/discussions).*
