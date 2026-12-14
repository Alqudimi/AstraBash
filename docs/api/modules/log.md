# log — Structured Logging

**العربية | [Arabic](log.ar.md)**

The `log` module is the framework's logging system: five severity levels with
fast numeric filtering, three output formats (`text`, `json`, `structured`),
file output with rotation, an audit trail that bypasses level filtering, and
a call-chain `trace`. Everything is pure bash builtins — the hot path has
zero subprocesses, so logging inside tight loops is safe.

```bash
ab::import log
```

> **Accuracy note (2026-12-15, AstraBash 2.3.12).** This page documents the
> **real** `log` API — all **18** exported functions, every example executed
> before publication (`scripts/verify_log_doc.sh`, 56 assertions). The
> previous version of this page documented a fictional API
> (`ab::log::success`, `ab::log::section`, `ab::log::step`,
> `ab::log::field`, `ab::log::push_context`, `ab::log::pop_context`,
> `ab::log::is_debug`, `ab::log::at_level`) **and** two environment
> variables that are read by nothing (`AB_LOG_LEVEL`, `AB_LOG_FILE`).
> None of those exist — see ["What does NOT exist"](#what-does-not-exist)
> and the [accuracy audit](../accuracy-audit.md).

> **How to read this page.** `debug`/`info` write to **stdout**;
> `warn`/`error`/`fatal` write to **stderr**. Messages below the current
> level are filtered before any output — nothing is printed and the file
> receives nothing either. Every level function takes the message as
> positional arguments joined with spaces (`"$*"`) — always quote the
> message. Colors are applied automatically on a TTY and suppressed when
> the output is piped; timestamps are on by default.

---

## Quick start

A complete, copy-paste-runnable script:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh              # adjust to your installation path
ab::import log

ab::log::set_level INFO                    # hide DEBUG chatter
ab::log::set_file "/tmp/myapp.log"         # plain-text file output
ab::log::info "Service starting"           # → stdout + file
ab::log::warn "Disk usage at 78%"          # → stderr + file
ab::log::error "Connection refused"        # → stderr + file
ab::log::structured INFO "Backup done" bytes=34359738368 duration=41s
ab::log::audit "config_changed key=timeout"
```

Executed on 2.3.12 (streams merged for display; the boot banner and the
plugin lifecycle lines that `source astrabash.sh` prints on stderr are
omitted here — timestamps are the executing machine's local time):

```
2026-12-14T19:08:34 INFO Service starting
2026-12-14T19:08:34 WARN Disk usage at 78%
2026-12-14T19:08:34 ERROR Connection refused
2026-12-14T19:08:34 INFO Backup done bytes=34359738368 duration=41s
AUDIT 2026-12-14T19:08:34 user=z config_changed key=timeout
```

(`warn`/`error` went to stderr — when you redirect only stdout they appear
out of order or not at all; that is by design so aggregators can split
streams. `user=z` is the executing user's name — on your machine it is
your username.)

---

## Levels and filtering

Five levels, checked with a numeric gate before any work is done:

| Level | Numeric | Prints when current level is … | Stream |
|---|---|---|---|
| `DEBUG` | 0 | `DEBUG` | stdout |
| `INFO` | 1 | `DEBUG`, `INFO` | stdout |
| `WARN` | 2 | `DEBUG`, `INFO`, `WARN` | stderr |
| `ERROR` | 3 | `DEBUG`, `INFO`, `WARN`, `ERROR` | stderr |
| `FATAL` | 4 | always | stderr |

### `ab::log::set_level LEVEL`

Set the minimum level that will be emitted. Accepts any case
(`debug` and `DEBUG` both work). An unknown level prints a warning on
stderr and leaves the current level unchanged.

```bash
ab::log::set_level DEBUG   # show everything
ab::log::set_level warn    # lowercase accepted
ab::log::set_level bogus   # → stderr: [log] WARN: invalid log level: bogus
                           # (level stays WARN)
```

### `ab::log::get_level`

Print the current level name (`DEBUG` … `FATAL`) — useful for assertions
and diagnostics.

```bash
ab::log::set_level WARN
echo "$(ab::log::get_level)"   # → WARN
```

> **There is no `AB_LOG_LEVEL` environment variable.** The module reads no
> environment variables at all; configure it exclusively through
> `ab::log::set_level` after import. (Older docs claimed
> `export AB_LOG_LEVEL=debug` works — it does not; verified 2026-12-15.)

---

## Printing messages

### `ab::log::debug MESSAGE…` / `ab::log::info MESSAGE…`

stdout messages. `debug` additionally returns immediately (without any
output work) unless the level is `DEBUG`.

```bash
ab::log::set_level DEBUG
ab::log::debug "connecting to ${DB_HOST}:${DB_PORT}"   # shown
ab::log::set_level INFO
ab::log::debug "hidden now"                            # filtered, prints nothing
```

### `ab::log::warn MESSAGE…` / `ab::log::error MESSAGE…`

stderr messages — the caller's stdout stays clean for pipelines.

```bash
ab::log::warn "Disk usage at 78%"    # stderr
ab::log::error "Connection refused"  # stderr
```

### `ab::log::fatal MESSAGE…`

Emit a `FATAL` record on stderr, then **exit the shell with code 1**. It
kills the calling script — that is the contract, mirroring `die`/`exit 1`.
If `AB_RUNTIME_DEBUG=1` is exported, a stack trace (up to 20 frames) is
printed before exiting.

```bash
ab::log::fatal "Cannot continue: no write access"   # prints FATAL line, exit 1
```

```bash
# demonstrated in a child script:
$ bash -c 'source astrabash.sh; ab::import log;
           ab::log::info "before"; ab::log::fatal "cannot continue"'
2026-12-14T19:09:07 INFO before
2026-12-14T19:09:07 FATAL cannot continue          # exit code: 1
```

### `ab::log::trace MESSAGE…`

A DEBUG-level record that prepends the **function call chain** — the chain
of callers built from bash `FUNCNAME`. Silent unless the level is `DEBUG`.

```bash
my_func() { ab::log::trace "inside"; }
ab::log::set_level DEBUG
my_func
# → 2026-12-14T19:12:04 DEBUG TRACE → my_func → main: inside
ab::log::set_level INFO
my_func
# → (nothing)
```

The chain is the caller list built from bash `FUNCNAME`: the immediate
function, its caller, and so on up to `main` (the script's global scope,
shown when the script runs as a file). At the top level of a script the
chain is just `TRACE → main: <args>`.

---

## Output formats

Three formats, selected with `ab::log::set_format`. The format applies to
every emitted record (but not to `audit` — see below).

### `ab::log::set_format FORMAT`

`text` (default) | `json` | `structured`. Anything else behaves as `text`.

### text (default)

```
<TIMESTAMP> <LEVEL> <PREFIX><MESSAGE>
```

Example without color in a pipe:

```
2026-12-15T03:00:00 INFO Backup complete
```

On a TTY the level (and timestamp) are ANSI-colored per level — DEBUG gray,
INFO white, WARN yellow, ERROR red, FATAL bold red. `ab::log::enable_color`
forces color even when piped; `ab::log::disable_color` forces it off.

### json

Single line, for log aggregators:

```bash
ab::log::set_format json
ab::log::info "Backup complete"
# → {"ts":"2026-12-14T19:09:26","level":"INFO","msg":"Backup complete"}
```

The `ts` key is always present — an empty string when timestamps are
disabled. Backslashes and double quotes in the message are escaped
(`\` → `\\`, `"` → `\"`), and the emitter no longer re-interprets them
(fixed in 2.3.12 — messages containing `\` used to emit invalid JSON):

```bash
ab::log::info 'path=C:\Users temp'
# → {"ts":"2026-12-14T19:09:26","level":"INFO","msg":"path=C:\\Users temp"}
```

The line is real JSON — verified by round-tripping it through a parser.
Caveat: the escaper handles backslashes and quotes, not newlines — keep
log messages single-line if a parser will consume them.

### structured

`key=value` style for grep-first pipelines:

```bash
ab::log::set_format structured
ab::log::info "Backup complete"
# → ts=2026-12-14T19:09:26 level=INFO msg="Backup complete"
```

---

## Structured fields

### `ab::log::structured LEVEL MESSAGE [KEY=VALUE…]`

A level function that appends caller-supplied `key=value` fields to the
message. Fields are plain text appended as-is (no validation, no quoting)
— they are data, not parsed separately by the module.

```bash
ab::log::set_format text
ab::log::structured INFO "Backup done" bytes=34359738368 duration=41s
# → 2026-12-14T19:09:26 INFO Backup done bytes=34359738368 duration=41s

ab::log::set_format structured
ab::log::structured INFO "Backup done" bytes=1024
# → ts=2026-12-14T19:09:26 level=INFO msg="Backup done bytes=1024"
```

---

## File output

### `ab::log::set_file PATH`

Send every emitted record (INFO and above by current level, plus file-bound
`AUDIT` lines) to `PATH` **in plain text — no ANSI codes** — while keeping
the normal stdout/stderr behavior. The parent directory is created if
missing. Call with an empty string to disable file output.

```bash
ab::log::set_file "/var/log/myapp/deploy.log"   # dir auto-created
ab::log::info "Deploy started"                  # → stdout AND file
ab::log::warn "Disk usage at 78%"               # → stderr AND file
ab::log::debug "not emitted"                    # → below level: nothing anywhere
ab::log::set_file ""                            # disable file logging
```

Each file line has the same shape as the text format without colors:
`<ts> <LEVEL> <PREFIX><MESSAGE>`.

### `ab::log::rotate [MAX_BYTES]`

Rotate the current log file when it has grown to `MAX_BYTES`
(default `10485760` = 10 MB). The file is renamed to
`<file>.<YYYYMMDDHHMMSS>.bak` and an `INFO` record announces the rotation.
Under the limit, or with no file configured, it is a silent no-op.

```bash
dd if=/dev/zero of=/tmp/rot/app.log bs=1 count=2000 2>/dev/null
ab::log::set_file "/tmp/rot/app.log"
ab::log::rotate 1000
# → 2026-12-14T19:09:26 INFO Log rotated: /tmp/rot/app.log.20261214190926.bak
ab::log::rotate 10485760
# → (nothing — the new file is far below the limit)
```

### `ab::log::flush`

A deliberate no-op that returns 0 — shell writes are synchronous, so there
is nothing to flush. It exists so scripts written against buffered loggers
can call it unconditionally.

---

## Audit trail

### `ab::log::audit MESSAGE`

A compliance record that **bypasses level filtering entirely**: always
printed to stdout (regardless of the current level) and appended to the log
file if one is set. The record shape is `AUDIT <ts> user=<username> <msg>`
(the `user` falls back to `unknown` if `id -un` fails). Note it always uses
the plain `AUDIT` shape even when the format is `json`.

```bash
ab::log::set_level FATAL          # suppress everything else
ab::log::audit "config_changed key=timeout"
# → AUDIT 2026-12-14T19:08:34 user=z config_changed key=timeout
```

---

## Toggles

### `ab::log::enable_color` / `ab::log::disable_color`

Color is auto-detected at import time: enabled on a TTY, disabled when
stdout is a pipe or file. These two override it in either direction —
`enable_color` forces ANSI codes even when piped; `disable_color` forces
plain text even on a TTY.

```bash
ab::log::disable_color                 # always plain
ab::log::enable_color                  # always colored (ANSI escapes even in $(…))
```

### `ab::log::enable_timestamps` / `ab::log::disable_timestamps`

Timestamps (local time, `%Y-%m-%dT%H:%M:%S`) are on by default in every
format. Disable them for cleaner test output.

```bash
ab::log::disable_timestamps
ab::log::info "no timestamp"    # → INFO no timestamp
ab::log::enable_timestamps
ab::log::info "with timestamp"  # → 2026-12-14T19:12:04 INFO with timestamp
```

---

## Message prefix

The module exposes one settable global: **`_AB_LOG_PREFIX`**. Set it after
import and every emitted record (and every file line) is prefixed with it
— useful to tag processes or environments.

```bash
_AB_LOG_PREFIX="[deploy] "
ab::log::info "starting"    # → 2026-12-14T19:09:26 INFO [deploy] starting
```

---

## Production example

A complete, copy-paste-runnable pipeline script using only verified API:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh              # adjust to your installation path
ab::import log time

ab::log::set_level INFO                    # hide DEBUG chatter
ab::log::set_file "/tmp/deploy-$(date +%Y%m%d).log"
ab::log::rotate 10485760                   # rotate if the file reached 10 MB

ab::time::timer_start "deploy"

STEPS=("lint" "test" "build" "push" "deploy")
for step in "${STEPS[@]}"; do
  ab::log::info "▶ ${step}"
  ab::log::structured INFO "${step} completed" step="${step}"
done

MS="$(ab::time::timer_stop "deploy")"
ab::log::info "All steps passed in ${MS}ms"
ab::log::audit "deploy completed steps=5"
```

Executed on 2.3.12 (exit code 0; boot banner omitted, timestamps local):

```
2026-12-14T19:09:07 INFO ▶ lint
2026-12-14T19:09:07 INFO lint completed step=lint
2026-12-14T19:09:07 INFO ▶ test
2026-12-14T19:09:07 INFO test completed step=test
2026-12-14T19:09:07 INFO ▶ build
2026-12-14T19:09:07 INFO build completed step=build
2026-12-14T19:09:07 INFO ▶ push
2026-12-14T19:09:07 INFO push completed step=push
2026-12-14T19:09:07 INFO ▶ deploy
2026-12-14T19:09:07 INFO deploy completed step=deploy
2026-12-14T19:09:07 INFO All steps passed in 4ms
AUDIT 2026-12-14T19:09:07 user=z deploy completed steps=5
```

The file `/tmp/deploy-<date>.log` receives the same lines in plain text,
including the `AUDIT` line.

---

## What does NOT exist

These names appear in older examples and AI-generated snippets. They are
**not part of the framework** — calling any of them fails. The verified
equivalents are in parentheses:

| Ghost | Reality |
|---|---|
| `ab::log::success MSG` | `ab::log::info MSG` (no success level exists) |
| `ab::log::section TITLE` | `ab::log::info "── TITLE ──"` (print a header yourself) |
| `ab::log::step N TOTAL MSG` | `ab::log::info "[${N}/${TOTAL}] ${MSG}"` |
| `ab::log::field KEY VALUE` | `ab::log::structured INFO MSG "${KEY}=${VALUE}"` |
| `ab::log::push_context` / `ab::log::pop_context` | `_AB_LOG_PREFIX="[ctx] "` (single global prefix) |
| `ab::log::is_debug` | `[[ "$(ab::log::get_level)" == "DEBUG" ]]` |
| `ab::log::at_level LEVEL` | `ab::log::get_level` + your own comparison |
| `export AB_LOG_LEVEL=…` | `ab::log::set_level …` (no env var is read) |
| `export AB_LOG_FILE=…` | `ab::log::set_file …` (no env var is read) |
| `export AB_LOG_NO_COLOR=1` | `ab::log::disable_color` (no env var is read) |

See the [accuracy audit](../accuracy-audit.md) for the methodology.

---

## See Also

- [color module](color.md) — raw ANSI color functions
- [ansi module](ansi.md) — terminal escape sequences
- [progress module](progress.md) — progress bars
- [time module](time.md) — `timer_start`/`timer_elapsed`/`timer_stop` used
  in the production example
