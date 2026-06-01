# Configuration Reference

Complete reference for all AstraBash configuration options.

---

## Configuration Hierarchy

AstraBash configuration is applied in this order (later overrides earlier):

```
1. Compiled defaults (built into the framework)
2. /etc/astrabash/astrabash.conf     ← system-wide
3. ~/.config/astrabash/config.sh     ← per-user
4. ./.astrabash.conf                 ← per-project
5. Environment variables (AB_* and _AB_*)
6. Per-call arguments
```

---

## Project Configuration File

Create `.astrabash.conf` in your project root:

```bash
# .astrabash.conf — AstraBash project configuration

# ── Boot ────────────────────────────────────────────────────────────────────
AB_BOOT_MODE=ultra            # ultra|fast|scan|preload|minimal
AB_DEBUG=0                    # 1 to enable debug output
AB_STRICT_MODE=1              # 1 to enforce set -euo pipefail

# ── Logging ─────────────────────────────────────────────────────────────────
AB_LOG_LEVEL=info             # trace|debug|info|warn|error|fatal
AB_LOG_FORMAT=pretty          # pretty|json|plain
AB_LOG_TIMESTAMPS=0           # 1 to add timestamps
AB_LOG_CALLER=0               # 1 to add file:line info
AB_LOG_NO_COLOR=0             # 1 to disable ANSI colors (or set NO_COLOR)

# ── Modules ─────────────────────────────────────────────────────────────────
AB_MODULES_EXTRA=/opt/myapp/ab-modules   # extra module directories

# ── Plugins ─────────────────────────────────────────────────────────────────
AB_PLUGINS_ENABLED=1
AB_PLUGIN_AUDIT_LOGGER_ENABLED=1
AB_PLUGIN_PERF_MONITOR_ENABLED=0

# ── Locks ────────────────────────────────────────────────────────────────────
AB_LOCK_DIR=/tmp/myapp.locks
AB_LOCK_DEFAULT_TIMEOUT=30

# ── Caching ──────────────────────────────────────────────────────────────────
AB_CACHE_DIR=/tmp/myapp.cache
AB_CACHE_TTL=3600

# ── HTTP ─────────────────────────────────────────────────────────────────────
AB_HTTP_TIMEOUT=30
AB_HTTP_RETRIES=3
```

---

## Configuration Validation

```bash
source astrabash.sh
ab doctor  # runs all configuration health checks
# → Checking boot mode... OK (ultra)
# → Checking lock directory... OK (/tmp/myapp.locks writable)
# → Checking cache directory... WARN (/tmp/myapp.cache not found — will create)
# → Checking log level... OK (info)
# → All checks passed
```

---

## Profiles

Create named profiles in `~/.config/astrabash/profiles/`:

```bash
# ~/.config/astrabash/profiles/ci.sh
AB_BOOT_MODE=ultra
AB_LOG_FORMAT=plain
AB_LOG_TIMESTAMPS=1
AB_LOG_NO_COLOR=1
AB_HTTP_TIMEOUT=60

# ~/.config/astrabash/profiles/dev.sh
AB_BOOT_MODE=scan         # always re-scan in dev (see new modules)
AB_LOG_LEVEL=debug
AB_LOG_CALLER=1

# Activate a profile
AB_PROFILE=ci source astrabash.sh
# OR
source astrabash.sh --profile ci
```

---

## Module-Specific Configuration

Each module respects its own environment variables:

```bash
# Logging module
AB_LOG_LEVEL=debug
AB_LOG_FILE=/var/log/myapp.log   # also write to file

# HTTP module
AB_HTTP_TIMEOUT=60
AB_HTTP_PROXY=http://proxy.internal:8080
AB_HTTP_NO_PROXY=localhost,127.0.0.1,.internal

# Lock module
AB_LOCK_DIR=/var/run/myapp/locks
AB_LOCK_DEFAULT_TIMEOUT=120

# Task module
AB_TASK_MAX_JOBS=8

# Cache module
AB_CACHE_DIR=/tmp/myapp-cache
AB_CACHE_TTL=1800   # 30 minutes

# Profiler
AB_PROFILER_ENABLED=1
AB_PROFILER_MIN_MS=5   # only report checkpoints >5ms
```

---

## See Also

- [Environment Variables Reference](../docs/reference/environment-variables.md) — all variables
- [Performance Guide](Performance-Tuning.md) — performance-related config
- [Security Guide](Security-Guide.md) — security-related configuration
