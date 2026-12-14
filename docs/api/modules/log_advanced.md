# log — Advanced Logging Patterns

This page supplements the [log API reference](log.md) with advanced
patterns for structured logging, log rotation, log aggregation, and CI/CD
integration. Every pattern uses only the **real** `log` API (18 functions)
and every example was executed before publication (AstraBash 2.3.12).

> **Accuracy note (2026-12-15).** Earlier versions of this page invented
> several interfaces that do not exist anywhere in the framework:
> `ab::log::add_file`, `ab::log::set_max_size`, `ab::log::set_max_files`,
> `ab::log::push_context` / `ab::log::pop_context`, the formats
> `github_actions` / `gitlab_ci`, and the environment variables
> `AB_LOG_FORMAT`, `AB_LOG_STDERR`, `AB_LOG_TIMESTAMPS`,
> `AB_LOG_TIMESTAMP_FORMAT`, `AB_LOG_LEVEL`, `AB_LOG_FILE`. The module
> reads **no** environment variables; all configuration goes through the
> `ab::log::set_format` / `ab::log::set_level` / `ab::log::set_file`
> functions (see [log.md](log.md) and the
> [accuracy audit](../accuracy-audit.md)).

---

## Structured Logging

### JSON output mode

Configure the format with `ab::log::set_format` — **after** importing the
module (there is no `AB_LOG_FORMAT` environment variable):

```bash
ab::import log

ab::log::set_format json
ab::log::info "Server started"
# → {"ts":"2026-12-14T19:13:43","level":"INFO","msg":"Server started"}
```

### Key-value fields

Append structured fields with `ab::log::structured LEVEL MESSAGE k=v …`
(or simply pass extra words to any level function — the message is
`"$*"`-joined):

```bash
ab::log::disable_timestamps
ab::log::info "Request processed" duration_ms=45 user_id=42 status=200
# → INFO Request processed duration_ms=45 user_id=42 status=200

ab::log::structured INFO "Request done" duration_ms=45
# (json format) → {"ts":"2026-12-14T19:13:43","level":"INFO","msg":"Request done duration_ms=45"}
ab::log::enable_timestamps
```

Note the fields are appended to `msg` as plain text — the module does not
parse them into JSON keys. Keep messages single-line when a parser
consumes the output.

---

## Context tagging

There is no `push_context`/`pop_context` stack. The module has **one**
settable global prefix — compose it yourself:

```bash
_AB_LOG_PREFIX="[deployment] "
ab::log::info "Starting"
# → 2026-12-14T19:13:43 INFO [deployment] Starting

_AB_LOG_PREFIX="[deployment][api-gateway] "
ab::log::info "Configured"
# → 2026-12-14T19:13:43 INFO [deployment][api-gateway] Configured

_AB_LOG_PREFIX=""    # remove the tag
```

---

## Log levels reference

Five levels, lowest to highest — there is **no `success` level**:

```
DEBUG (0) < INFO (1) < WARN (2) < ERROR (3) < FATAL (4)
```

```bash
ab::log::set_level debug     # show everything
ab::log::set_level info      # hide DEBUG (the default)
ab::log::set_level warn      # only WARN, ERROR, FATAL
ab::log::set_level error     # only ERROR and FATAL

LEVEL="$(ab::log::get_level)"   # current level name, e.g. ERROR

# Temporarily silence everything (FATAL still exits 1 — use with care!)
ab::log::set_level fatal
run_noisy_command
ab::log::set_level info    # restore
```

---

## Output targets

`ab::log::set_file` configures **one** log file (there is no
`ab::log::add_file` and no per-file level). Every emitted record goes to
its normal stream *and* to the file in plain text:

```bash
# stdout (DEBUG/INFO) + stderr (WARN/ERROR/FATAL) + one plain-text file
ab::log::set_file "/var/log/deploy.log"
ab::log::info "Deploy started"     # → stdout AND /var/log/deploy.log
ab::log::warn "Disk usage at 78%"  # → stderr AND /var/log/deploy.log

# Disable file output
ab::log::set_file ""
```

Want two destinations with different content? Do it with shell
redirection — the streams are already split by level:

```bash
bash ./myapp.sh 2>>/var/log/errors.log >>/var/log/info.log
```

---

## Log rotation

One function, size-based — there is no `set_max_size`/`set_max_files`:

```bash
ab::log::set_file "/var/log/app.log"

# Rotate when the file reaches 10 MB (the default):
ab::log::rotate
# → 2026-12-14T19:09:26 INFO Log rotated: /var/log/app.log.20261214190926.bak

# Or any size you want (bytes):
ab::log::rotate 1048576    # 1 MB
```

The rotated file is renamed to `<file>.<YYYYMMDDHHMMSS>.bak`; call
`ab::log::rotate` before writes (e.g., at the top of a loop) to keep the
file bounded. Housekeeping of old `.bak` files is yours:

```bash
ls -1t /var/log/app.log.*.bak | tail -n +6 | xargs -r rm --   # keep newest 5
```

---

## Timestamps

On by default (`%Y-%m-%dT%H:%M:%S`, local time). Toggle only — there is
no custom-format variable:

```bash
ab::log::disable_timestamps
ab::log::info "no timestamp"    # → INFO no timestamp
ab::log::enable_timestamps
ab::log::info "with timestamp"  # → 2026-12-14T19:12:04 INFO with timestamp
```

---

## CI integration

`ab::log::set_format` understands exactly three values: `text`,
`json`, `structured` — anything else behaves as `text`. There are no
`github_actions` / `gitlab_ci` formats. Detect the CI platform yourself
and pick a real format:

```bash
ab::import log

case "${CI:-}" in
  true)  ab::log::set_format json ;;    # GitHub Actions / GitLab CI: one JSON per line
  *)     ab::log::set_format text ;;
esac

ab::log::info "Build started"
# (on CI) → {"ts":"2026-12-14T19:13:43","level":"INFO","msg":"Build started"}
```

GitHub Actions annotation syntax (`::error::…`) you can emit yourself with
plain `printf` — it does not belong to the log module.

---

## Silencing and capturing in tests

```bash
ab::import log

# 1. Silence: set the level to FATAL (records below FATAL are filtered)
ab::log::set_level fatal
ab::log::info "silenced"          # → nothing, exit code unaffected

# 2. Capture: point the file output at a temp path and assert on it
ab::log::set_level info
ab::log::set_file "/tmp/test-output.log"
run_function_under_test
grep -q "expected message" /tmp/test-output.log && _t_ok "log message correct"
```

Both patterns are used by the framework's own test suites
(`tests/modules/test_log.sh`).

---

## Thread-safe logging

Log *records* are single `printf` calls, but multi-line callers or concurrent
`set_file` writers can interleave. For hard ordering, serialize writes
through the runtime lock (the `ab::lock::with` / `ab::lock::acquire`
functions are always available
— `lock` is a runtime subsystem, **not** a module: do not `ab::import lock`):

```bash
ab::import log
log_safe() {
  ab::lock::with "log-write" ab::log::info "$@"
}

# In parallel tasks — writes are mutex-protected
ab::task::run_async bash -c '
  for i in {1..10}; do
    log_safe "Task 1: step $i"
  done
'
```

Verified: `ab::lock::with "test-lock" ab::log::info "from lock::with"`
prints `2026-12-14T19:13:30 INFO from lock::with` (exit code 0).

---

## See Also

- [log API reference](log.md) — the 18 real functions
- [color module](color.md) — custom colors
- [astrabash(7)](https://github.com/Alqudimi/AstraBash#readme) — concepts
  and the runtime lock subsystem
