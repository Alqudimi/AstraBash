# Frequently Asked Questions

## General

### What is AstraBash?

AstraBash is a modular runtime framework for Bash and Zsh. It adds software-engineering discipline to shell scripting: modules, namespaces, dependency management, async execution, concurrency primitives, and a plugin system — without replacing the shell.

### Is AstraBash production-ready?

Yes. Version 2.3.0 includes 29+ modules, 14 runtime subsystems, a 1517-assertion test suite, and is designed for production use. The runtime itself uses `set -euo pipefail` everywhere and follows all the defensive patterns it teaches.

### Does AstraBash slow down my scripts?

AstraBash adds startup overhead (~5ms in `ultra` mode to ~200ms in `preload` mode on bare metal). For scripts that run for more than a second, this overhead is negligible. For very short utility scripts (< 100ms), use `minimal` boot mode and import only what you need.

### Does it work with Zsh?

Yes. The compat layer (`runtime/compat.sh`) abstracts all Bash/Zsh differences. Any code using the compat layer works identically on Bash 4.4+ and Zsh 5.0+.

---

## Installation

### Where does AstraBash install to?

Default: `~/.local/share/astrabash/`

The `ab` binary goes to `~/.local/bin/ab`.

### Can I install system-wide?

Yes:
```bash
sudo bash install.sh \
  --prefix /opt/astrabash \
  --bin-dir /usr/local/bin \
  --yes
```

### Can I use it without installation (source from repo)?

Yes:
```bash
git clone https://github.com/Alqudimi/AstraBash.git
AB_ROOT_DIR="$(pwd)/AstraBash" source AstraBash/astrabash.sh
```

---

## Modules

### How do I know what modules are available?

```bash
ab::registry::list_modules   # all module IDs
ab list                      # with descriptions
```

### Can I create my own modules?

Yes! See the [Module Development Guide](../docs/module-system/creating-modules.md). Your custom modules live in `modules/` alongside the built-in ones.

### What if I need a module that doesn't exist?

1. Check if an existing module covers the use case
2. [Request a new module](https://github.com/Alqudimi/AstraBash/issues/new?template=new_module.md)
3. Build it yourself and submit a PR
4. Create it as a plugin if it needs boot-time initialization

---

## Async Tasks

### Why can't I use `$(ab::task::run_async ...)`?

`$()` creates a subshell. When a subshell has background jobs, it waits for them before returning. This means your 60-second background task becomes a 60-second blocking call. Use the direct call pattern instead:

```bash
ab::task::run_async sleep 60
TID="${_AB_TASK_LAST_ID}"
```

### What's the maximum number of concurrent tasks?

There's no hard limit for `run_async`. The `run_parallel` function defaults to 4 concurrent jobs (`AB_TASK_MAX_JOBS`). Set this higher if your work is I/O-bound:

```bash
export AB_TASK_MAX_JOBS=16
```

### Do tasks survive process exit?

No. When the parent process exits, background jobs receive SIGTERM (unless `disown`'d). Even with `disown`, the task state files in `/tmp` are cleaned up on process exit via the EXIT trap. For long-running background work, use a proper process manager (systemd, supervisord).

---

## Locks

### Why use file-based locks instead of `flock`?

`flock` (a Linux utility) is not available on macOS and some minimal Linux distributions. AstraBash's `mkdir(2)`-based locks work everywhere — they use a POSIX atomic operation available on all Unix filesystems.

### Are AstraBash locks NFS-safe?

`mkdir(2)` atomicity on NFS depends on the NFS version and server. For NFS-mounted lock directories, use NFSv4 (which provides proper `mkdir` atomicity) or `flock` with a local file instead.

---

## Testing

### Do I need BATS or any external test framework?

No. AstraBash includes its own lightweight test infrastructure (`tests/runner.sh` + helper functions). No external tools required beyond Bash.

### Why is `AB_PLUGINS_ENABLED=0` required in tests?

Plugins activate at boot and may have side effects (subscribing to events, modifying state, making network calls) that interfere with unit tests. Disabling plugins ensures test isolation.

---

## Contribution

### How do I contribute?

See [CONTRIBUTING.md](../CONTRIBUTING.md). Short version:
1. Fork the repo
2. Create a branch
3. Make your change + add tests
4. Run `make qa` (all 4 stages must pass)
5. Open a PR

### How long does PR review take?

Typically 5–7 business days. AstraBash is maintained by one person — please be patient.
