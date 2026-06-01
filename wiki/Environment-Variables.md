# Environment Variables

Quick reference. See full docs: [docs/reference/environment-variables.md](../docs/reference/environment-variables.md)

## Core Runtime

| Variable | Default | Notes |
|---|---|---|
| `AB_VERSION` | `2.3.0` | Read-only after boot |
| `AB_ROOT_DIR` | Auto-detected | Set explicitly in scripts |
| `AB_SHELL` | `bash` or `zsh` | Read-only after boot |
| `AB_BOOT_MODE` | `fast` | Set before `source astrabash.sh` |
| `AB_PLUGINS_ENABLED` | `1` | `0` in tests/CI |
| `AB_PLUGIN_<NAME>_ENABLED` | `1` | Per-plugin disable |

## Logging

| Variable | Default | Notes |
|---|---|---|
| `AB_LOG_LEVEL` | `info` | `debug\|info\|warn\|error\|fatal` |
| `AB_LOG_FILE` | (none) | Path to log file |
| `AB_LOG_NO_COLOR` | `0` | `1` = disable ANSI colors |
| `AB_LOG_TIMESTAMPS` | `0` | `1` = prepend ISO timestamps |

## Locks and Mutexes

| Variable | Default | Notes |
|---|---|---|
| `AB_LOCK_DIR` | `/tmp/astrabash.locks` | **Must be `export`ed** |
| `AB_LOCK_POLL` | `0.1` | Poll interval in seconds |
| `AB_MUTEX_DIR` | `/tmp/astrabash.mutex` | **Must be `export`ed** |

## Tasks

| Variable | Default | Notes |
|---|---|---|
| `_AB_TASK_LAST_ID` | (set by `run_async`) | Read after `ab::task::run_async` |
| `AB_TASK_MAX_JOBS` | `4` | Default concurrency for `run_parallel` |

## Profiler

| Variable | Default | Notes |
|---|---|---|
| `AB_PROFILER_ENABLED` | `0` | `1` = enable boot profiler |

## Persistence

| Variable | Default | Notes |
|---|---|---|
| `AB_STORE_DIR` | `~/.local/share/astrabash/store` | Key-value store directory |
| `AB_CACHE_L2_DIR` | `~/.cache/astrabash` | L2 filesystem cache directory |

## Common CI Configuration

```bash
#!/usr/bin/env bash
set -euo pipefail

export AB_ROOT_DIR="/opt/astrabash"
export AB_BOOT_MODE="fast"          # or "ultra" for max speed
export AB_PLUGINS_ENABLED="0"       # always in CI
export AB_LOG_NO_COLOR="1"          # clean CI logs
export AB_LOG_TIMESTAMPS="1"        # useful for log analysis

source "${AB_ROOT_DIR}/astrabash.sh"
```
