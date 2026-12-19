# API Reference

Complete reference for all AstraBash public APIs. All functions follow the `ab::<module>::<verb>` naming convention.

---

## Runtime API

| Function | Description |
|---|---|
| `ab::import <module>...` | Import one or more modules |
| `ab::require <module>` | Import module; fatal error if missing |
| `ab::loaded <module>` | Test if module is loaded (exit 0=yes) |
| `ab::version` | Print runtime version |
| `ab::info` | Print runtime information |
| `ab::doctor` | Run health checks |

---

## Module APIs

| Module | Link |
|---|---|
| `archive` | [Archive pack/unpack/verify](#archive) |
| `arr` | [Array operations](#arr) |
| `assert` | [Test assertions](#assert) |
| `cli` | [CLI argument parser](#cli) |
| `clipboard` | [Clipboard access](#clipboard) |
| `color` | [Terminal colors](#color) |
| `crypto` | [Cryptographic functions](#crypto) |
| `docker` | [Docker operations](#docker) |
| `env` | [Environment variables](#env) |
| `file` | [File operations](#file) |
| `fmt` | [Terminal formatting](#fmt) |
| `format` | [Human-readable formats](#format) |
| `git` | [Git operations](#git) |
| `http` | [HTTP client](#http) |
| `json` | [JSON handling](#json) |
| `log` | [Structured logging](#log) |
| `math` | [Integer arithmetic](#math) |
| `mutex` | [Named mutexes](#mutex) |
| `notify` | [Desktop notifications](#notify) |
| `os` | [OS detection](#os) |
| `path` | [Path manipulation](#path) |
| `proc` | [Process management](#proc) |
| `retry` | [Retry with backoff](#retry) |
| `store` | [Key-value store](#store) |
| `str` | [String operations](#str) |
| `sys` | [System information](#sys) |
| `task` | [Async task engine](#task) |
| `template` | [Template rendering](#template) |
| `time` | [Time and date](#time) |
| `units` | [Unit conversions](#units) |

---

## arr

Array operations — push, pop, iterate, map, filter, sort.

```bash
ab::import arr
```

### `ab::arr::push ARRAY_NAME VALUE...`

Append one or more values to an array.

**Parameters:**
- `ARRAY_NAME` — name of the array variable (not its value)
- `VALUE...` — one or more values to append

**Example:**
```bash
ab::arr::push my_list "apple" "banana" "cherry"
```

### `ab::arr::pop ARRAY_NAME`

Remove and print the last element.

```bash
ab::arr::push my_list "a" "b" "c"
ab::arr::pop my_list    # prints "c", removes it
```

### `ab::arr::get ARRAY_NAME INDEX`

Get element by index (0-based).

```bash
ab::arr::get my_list 0    # → "apple"
ab::arr::get my_list -1   # → last element
```

### `ab::arr::length ARRAY_NAME`

Print the number of elements.

```bash
ab::arr::length my_list   # → 3
```

### `ab::arr::each ARRAY_NAME CALLBACK`

Call `CALLBACK ELEMENT` for each element.

```bash
ab::arr::each my_list printf '%s\n'
ab::arr::each my_list ab::log::info
```

### `ab::arr::map ARRAY_NAME FUNCTION`

Apply function to each element, print results.

```bash
ab::arr::map my_list ab::str::upper   # → APPLE BANANA CHERRY
```

### `ab::arr::filter ARRAY_NAME CONDITION`

Print elements matching condition.

```bash
ab::arr::filter my_list "[[ \${#item} -gt 5 ]]"
```

### `ab::arr::contains ARRAY_NAME VALUE`

Test if array contains value. Exit 0 if yes.

```bash
ab::arr::contains my_list "banana" && echo "found"
```

### `ab::arr::index_of ARRAY_NAME VALUE`

Print 0-based index of first match, or -1 if not found.

```bash
ab::arr::index_of my_list "banana"   # → 1
```

### `ab::arr::sort ARRAY_NAME`

Sort array in-place (lexicographic).

```bash
ab::arr::sort my_list
```

### `ab::arr::reverse ARRAY_NAME`

Reverse array in-place.

```bash
ab::arr::reverse my_list
```

### `ab::arr::unique ARRAY_NAME`

Remove duplicate elements, preserve order.

```bash
ab::arr::unique my_list
```

### `ab::arr::join ARRAY_NAME SEPARATOR`

Print all elements joined by separator.

```bash
ab::arr::join my_list ","   # → apple,banana,cherry
```

### `ab::arr::slice ARRAY_NAME START [END]`

Print a subarray.

```bash
ab::arr::slice my_list 1 2   # → banana cherry
```

---

## log

Structured logging with configurable levels and output.

```bash
ab::import log
```

**Environment variables:**
- `AB_LOG_LEVEL` — minimum level to output (default: `info`)
- `AB_LOG_FILE` — write to this file in addition to stdout
- `AB_LOG_NO_COLOR` — disable ANSI colors when set to `1`
- `AB_LOG_TIMESTAMPS` — prepend timestamps when set to `1`

### `ab::log::debug MESSAGE`
### `ab::log::info MESSAGE`
### `ab::log::success MESSAGE`
### `ab::log::warn MESSAGE`
### `ab::log::error MESSAGE`

Print a message at the given level. All output goes to stderr.

```bash
ab::log::info    "Starting deployment"
ab::log::success "Deployed successfully"
ab::log::warn    "Config file missing — using defaults"
ab::log::error   "Connection refused"
```

### `ab::log::fatal MESSAGE [EXIT_CODE]`

Print error message and exit. Default exit code: 1.

```bash
ab::log::fatal "Cannot proceed without credentials" 2
```

### `ab::log::section TITLE`

Print a visual section separator.

```bash
ab::log::section "Database Migration"
# ══════════════════ Database Migration ══════════════════
```

### `ab::log::set_level LEVEL`

Change the minimum log level at runtime.

```bash
ab::log::set_level debug   # show all messages
ab::log::set_level warn    # only warn, error, fatal
```

---

## str

String manipulation functions.

```bash
ab::import str
```

### `ab::str::trim STRING`

Remove leading and trailing whitespace.

```bash
ab::str::trim "  hello world  "   # → "hello world"
```

### `ab::str::upper STRING`
### `ab::str::lower STRING`

Convert case. Cross-shell compatible.

```bash
ab::str::upper "hello"   # → "HELLO"
ab::str::lower "HELLO"   # → "hello"
```

### `ab::str::length STRING`

Print character count.

```bash
ab::str::length "hello"   # → 5
```

### `ab::str::contains STRING SUBSTRING`

Exit 0 if STRING contains SUBSTRING.

```bash
ab::str::contains "hello world" "world"   # → exit 0
```

### `ab::str::starts_with STRING PREFIX`
### `ab::str::ends_with STRING SUFFIX`

Exit 0 if string starts/ends with the given value.

```bash
ab::str::starts_with "foobar" "foo"   # → exit 0
ab::str::ends_with   "foobar" "bar"   # → exit 0
```

### `ab::str::replace STRING SEARCH REPLACEMENT`

Replace first occurrence of SEARCH with REPLACEMENT.

```bash
ab::str::replace "hello world" "world" "earth"   # → "hello earth"
```

### `ab::str::replace_all STRING SEARCH REPLACEMENT`

Replace all occurrences.

```bash
ab::str::replace_all "aabbcc" "b" "X"   # → "aaXXcc"
```

### `ab::str::split STRING DELIMITER`

Split string and print each part on a separate line.

```bash
ab::str::split "a,b,c" ","
# a
# b
# c
```

### `ab::str::repeat STRING COUNT`

Repeat STRING COUNT times.

```bash
ab::str::repeat "ab" 3   # → "ababab"
```

### `ab::str::pad_left STRING WIDTH [CHAR]`
### `ab::str::pad_right STRING WIDTH [CHAR]`

Pad to WIDTH using CHAR (default: space).

```bash
ab::str::pad_left  "42" 5 "0"   # → "00042"
ab::str::pad_right "hi" 10      # → "hi        "
```

### `ab::str::strip_ansi STRING`

Remove ANSI escape sequences.

```bash
ab::str::strip_ansi "\033[32mhello\033[0m"   # → "hello"
```

---

## task

Async task engine. The most complex module — read carefully.

```bash
ab::import task
```

> ⚠️ **Critical:** Never use `$(ab::task::run_async ...)`. Always call directly and read `_AB_TASK_LAST_ID`.

### `ab::task::run_async [OPTIONS] CMD [ARGS...]`

Start a background task. Task ID stored in `_AB_TASK_LAST_ID`.

**Options:**
- `--label LABEL` — human-readable name for the task
- `--done FUNCTION` — callback on success: `FUNCTION task_id`
- `--fail FUNCTION` — callback on failure: `FUNCTION task_id`

```bash
ab::task::run_async sleep 5
TID="${_AB_TASK_LAST_ID}"   # MUST use this, not $()

# With callbacks
on_done() { ab::log::success "Task $1 done"; }
on_fail() { ab::log::error "Task $1 failed"; }

ab::task::run_async --label "fetch-data" --done on_done --fail on_fail \
  curl -s https://api.example.com
TID="${_AB_TASK_LAST_ID}"
```

### `ab::task::wait TASK_ID`

Block until task finishes. Returns task exit code.

```bash
ab::task::wait "${TID}"
echo "Exit code: $?"
```

### `ab::task::is_running TASK_ID`
### `ab::task::is_done TASK_ID`
### `ab::task::is_failed TASK_ID`

Check task state. Exit 0 = condition is true.

```bash
ab::task::is_running "${TID}" && echo "still going..."
ab::task::is_done    "${TID}" && echo "finished"
ab::task::is_failed  "${TID}" && echo "failed"
```

### `ab::task::status TASK_ID`

Print status string: `running`, `done`, `failed`, or `cancelled`.

```bash
ab::task::status "${TID}"   # → "running"
```

### `ab::task::output TASK_ID`
### `ab::task::exit_code TASK_ID`

Get captured stdout and exit code.

```bash
output="$(ab::task::output "${TID}")"
rc="$(ab::task::exit_code "${TID}")"
```

### `ab::task::run_parallel [--jobs N] CMD...`

Run multiple commands with up to N concurrent jobs (default: 4).

```bash
ab::task::run_parallel --jobs 3 \
  "process file1.csv" \
  "process file2.csv" \
  "process file3.csv"
```

### `ab::task::run_pool N FUNCTION`

Process stdin lines with N worker functions.

```bash
printf 'a\nb\nc\nd\n' | ab::task::run_pool 2 process_line
```

### `ab::task::cancel TASK_ID`

Send SIGTERM then SIGKILL to the task.

### `ab::task::cancel_all`

Cancel all running tasks.

### `ab::task::cleanup`

Clear state for all completed tasks.

### `ab::task::set_max_jobs N`

Set the default concurrency limit.

---

## store

Key-value store with optional TTL persistence.

```bash
ab::import store
```

### `ab::store::set KEY VALUE [TTL_SECONDS]`

Store a value. If TTL is given, the key auto-expires.

```bash
ab::store::set "config"  "production"
ab::store::set "token"   "abc123"  3600   # expires in 1 hour
```

### `ab::store::get KEY`

Retrieve a value. Prints empty string if not found or expired.

```bash
val="$(ab::store::get "config")"
```

### `ab::store::has KEY`

Exit 0 if key exists and is not expired.

```bash
ab::store::has "token" && echo "token present"
```

### `ab::store::delete KEY`

Remove a key.

```bash
ab::store::delete "token"
```

### `ab::store::list`

Print all non-expired keys.

```bash
ab::store::list
```

### `ab::store::dump`

Print all key=value pairs.

```bash
ab::store::dump
```

### `ab::store::flush`

Delete all stored keys.

---

## math

Integer arithmetic functions.

```bash
ab::import math
```

### `ab::math::add NUM...`
### `ab::math::sub NUM1 NUM2`
### `ab::math::mul NUM...`
### `ab::math::div NUM1 NUM2`
### `ab::math::mod NUM1 NUM2`

Basic arithmetic. Division is integer (truncated toward zero).

```bash
ab::math::add  10 20 30   # → 60
ab::math::sub  100 25     # → 75
ab::math::mul  7 8        # → 56
ab::math::div  100 4      # → 25
ab::math::mod  17 5       # → 2
```

### `ab::math::max NUM...`
### `ab::math::min NUM...`

Find maximum or minimum from a list.

```bash
ab::math::max 3 7 2 9 1   # → 9
ab::math::min 3 7 2 9 1   # → 1
```

### `ab::math::abs NUM`

Absolute value.

```bash
ab::math::abs -42   # → 42
```

### `ab::math::clamp VALUE MIN MAX`

Clamp a value to the range [MIN, MAX].

```bash
ab::math::clamp 15 0 10   # → 10
ab::math::clamp -5 0 10   # → 0
ab::math::clamp 5  0 10   # → 5
```

### `ab::math::pow BASE EXPONENT`

Integer exponentiation.

```bash
ab::math::pow 2 10   # → 1024
```

### `ab::math::is_even NUM`
### `ab::math::is_odd NUM`

Exit 0 if condition is true.

```bash
ab::math::is_even 4   # → exit 0
ab::math::is_odd  7   # → exit 0
```

---

## format

Human-readable formatting for common data types.

```bash
ab::import format
```

### `ab::format::bytes BYTES`

Format a byte count with appropriate unit.

```bash
ab::format::bytes 1024          # → 1.0 KB
ab::format::bytes 1048576       # → 1.0 MB
ab::format::bytes 1073741824    # → 1.0 GB
```

### `ab::format::duration_s SECONDS`
### `ab::format::duration_ms MILLISECONDS`

Format a duration.

```bash
ab::format::duration_s 3661    # → 1h 1m 1s
ab::format::duration_ms 5432   # → 5.4s
```

### `ab::format::number NUM`

Format with thousands separators.

```bash
ab::format::number 1234567   # → 1,234,567
```

### `ab::format::percent VALUE TOTAL`

Format as percentage.

```bash
ab::format::percent 75 100   # → 75.0%
ab::format::percent 1  3     # → 33.3%
```

### `ab::format::truncate STRING MAXLEN [SUFFIX]`

Truncate to MAXLEN characters. Default suffix: `…`.

```bash
ab::format::truncate "hello world" 8      # → "hello w…"
ab::format::truncate "hello world" 8 "."  # → "hello w."
```

### `ab::format::pad_left STRING WIDTH [CHAR]`
### `ab::format::pad_right STRING WIDTH [CHAR]`
### `ab::format::pad_center STRING WIDTH [CHAR]`

Padding functions.

```bash
ab::format::pad_left   "42" 8 "0"   # → "00000042"
ab::format::pad_center "hi" 10      # → "    hi    "
```

### `ab::format::table HEADERS... -- ROW...`

Render an ASCII box table.

```bash
ab::format::table "Name" "Age" "City" -- \
  "Alice" "30" "New York" \
  "Bob"   "25" "London"
```

### `ab::format::banner TEXT`
### `ab::format::hr [CHAR] [WIDTH]`

Visual elements.

```bash
ab::format::banner "Deployment Complete"
ab::format::hr "─" 60
```

---

## lock (Runtime Subsystem)

File-based mutex using atomic `mkdir(2)`. Available without `ab::import` — it's a runtime subsystem.

### `ab::lock::acquire NAME [TIMEOUT_SECS] [POLL_SECS]`

Acquire a named lock. Returns 0 on success, 1 on timeout.

Default: wait forever, poll every 0.1s.

```bash
ab::lock::acquire "database" 10   # wait up to 10 seconds
```

### `ab::lock::release NAME`

Release a held lock. Must be called by the holder.

### `ab::lock::is_locked NAME`

Exit 0 if lock is currently held.

### `ab::lock::owner NAME`

Print the PID of the current holder.

### `ab::lock::with NAME CMD [ARGS...]`
### `ab::lock::with_timeout TIMEOUT_S NAME CMD [ARGS...]`

RAII-style: run command holding the lock; auto-release on exit.

```bash
ab::lock::with "resource" bash -c 'echo "work"; sleep 2'
```

### `ab::lock::cleanup`

Release all locks held by the current process.

### `ab::lock::list`

Print all active locks: `name pid timestamp`.

---

## mutex

Named mutex module (higher-level than `lock`). Requires `ab::import mutex`.

```bash
ab::import mutex
```

### `ab::mutex::acquire NAME [TIMEOUT_SECS]`
### `ab::mutex::release NAME`
### `ab::mutex::try_acquire NAME`

Like `lock::acquire/release`, but through the module layer.

### `ab::mutex::with NAME CMD [ARGS...]`

RAII-style execution.

### `ab::mutex::is_held NAME`
### `ab::mutex::owner NAME`
### `ab::mutex::list`
### `ab::mutex::release_all`

List all mutexes and release all held by current process.

---

## http

HTTP client with automatic backend selection.

```bash
ab::import http
```

Backends tried in order: `curl`, `wget`.

### `ab::http::get URL [HEADERS...]`

HTTP GET. Prints response body.

```bash
ab::http::get "https://api.example.com/data"
ab::http::get "https://api.example.com/data" "Authorization: Bearer ${TOKEN}"
```

### `ab::http::post URL BODY [HEADERS...]`

HTTP POST.

```bash
ab::http::post "https://api.example.com/data" '{"key":"value"}' \
  "Content-Type: application/json"
```

### `ab::http::put URL BODY [HEADERS...]`
### `ab::http::delete URL [HEADERS...]`

HTTP PUT and DELETE.

### `ab::http::download URL OUTPUT_FILE`

Download a file.

```bash
ab::http::download "https://example.com/file.tar.gz" "/tmp/file.tar.gz"
```

### `ab::http::status_code URL`

Print HTTP status code.

```bash
code="$(ab::http::status_code "https://example.com")"
[[ "${code}" == "200" ]] && echo "OK"
```

---

## notify

Desktop notifications.

```bash
ab::import notify
```

### `ab::notify::send TITLE [BODY] [URGENCY]`

Send a desktop notification.

```bash
ab::notify::send "Deployment" "Completed successfully" "normal"
```

### `ab::notify::info TITLE [BODY]`
### `ab::notify::success TITLE [BODY]`
### `ab::notify::warn TITLE [BODY]`
### `ab::notify::error TITLE [BODY]`

Level-tagged notifications.

```bash
ab::notify::success "Build complete" "All tests passed"
ab::notify::error   "Build failed"   "See logs for details"
```

### `ab::notify::available`

Exit 0 if a notification backend is available.

### `ab::notify::backend`

Print the active backend name.

---

## clipboard

Clipboard access.

```bash
ab::import clipboard
```

Backends: `pbcopy/pbpaste` (macOS), `wl-copy/wl-paste` (Wayland), `xclip` (X11), `xsel` (X11), `clip.exe` (WSL).

### `ab::clipboard::copy TEXT`

Copy text to clipboard.

```bash
ab::clipboard::copy "Hello, clipboard!"
```

### `ab::clipboard::paste`

Print clipboard content.

```bash
content="$(ab::clipboard::paste)"
```

### `ab::clipboard::copy_file FILEPATH`

Copy file content to clipboard.

```bash
ab::clipboard::copy_file "/path/to/script.sh"
```

### `ab::clipboard::clear`

Clear the clipboard.

### `ab::clipboard::available`

Exit 0 if a clipboard backend is available.

### `ab::clipboard::backend`

Print the active backend name.

---

## units

Human-friendly unit conversions — bytes, durations, temperatures. Pure shell, integer math, no external tools. Full reference: [units.md](modules/units.md).

```bash
ab::import units
```

### `ab::units::to_human BYTES [FORMAT]`

Format a byte count as a compact human string (`iec` 1024-based by default, `si` 1000-based).

```bash
ab::units::to_human 1536        # → 1.5 KiB
ab::units::to_human 1500 si     # → 1.5 KB
```

### `ab::units::parse_human STRING`

Parse a human byte size back to whole bytes.

```bash
ab::units::parse_human "1.5 KiB"   # → 1536
```

### `ab::units::convert_bytes VALUE FROM TO`

Convert between any two byte units (SI and IEC mixed).

```bash
ab::units::convert_bytes 1 GiB MB   # → 1073.742
```

### `ab::units::to_duration SECONDS`

Render seconds as a compact duration, zero components omitted.

```bash
ab::units::to_duration 3661   # → 1h 1m 1s
```

### `ab::units::parse_duration STRING`

Parse a duration back to total seconds (compact or spaced forms).

```bash
ab::units::parse_duration "1h 1m 1s"   # → 3661
```

### `ab::units::temp_convert VALUE FROM TO`

Convert temperatures between C, F and K (case-insensitive, negative and decimal values allowed).

```bash
ab::units::temp_convert 37 C F   # → 98.6
```

---

## archive

Pack, list, verify and unpack `tar` / `tar.gz` / `tgz` / `zip` archives with sha256 sidecar checksums and path-traversal guards. Full reference: [archive.md](modules/archive.md).

```bash
ab::import archive
```

### `ab::archive::pack ARCHIVE SRC [SRC...]`

Build the archive and write an `ARCHIVE.sha256` sidecar (sha256sum format). Refuses to overwrite; members keep the paths you pass.

### `ab::archive::list ARCHIVE`

Print member names, one per line.

### `ab::archive::verify ARCHIVE`

Re-hash the archive and compare the sidecar — quiet rc=0, loud WARN + rc=1 on mismatch or missing sidecar.

### `ab::archive::unpack ARCHIVE [DEST_DIR]`

Extract after three guards: `..` member scan, escaping-symlink scan, sidecar check (when present). Destination auto-created only once all guards passed.

```bash
ab::archive::pack "backups/site.tgz" site ab.toml
ab::archive::unpack "backups/site.tgz" "restored"
```
