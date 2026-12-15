# Module API Reference

Quick reference for all standard AstraBash module APIs. For complete documentation, see [docs/api/index.md](../docs/api/index.md).

## Import Syntax

```bash
ab::import <module>         # single module
ab::import log str math     # multiple at once
ab::require <module>        # fatal if not found
ab::loaded <module>         # exit 0 if already loaded
```

---

## arr — Array Operations

```bash
ab::import arr

ab::arr::push  ARRAY VALUE...     # append values
ab::arr::pop   ARRAY              # remove + print last
ab::arr::get   ARRAY INDEX        # get by index (0-based, -1=last)
ab::arr::length ARRAY             # element count
ab::arr::each  ARRAY CALLBACK     # foreach
ab::arr::map   ARRAY FUNCTION     # transform all elements
ab::arr::filter ARRAY CONDITION   # keep matching elements
ab::arr::contains ARRAY VALUE     # exit 0 if found
ab::arr::index_of ARRAY VALUE     # print index (-1 if missing)
ab::arr::sort  ARRAY              # sort in-place
ab::arr::reverse ARRAY            # reverse in-place
ab::arr::unique ARRAY             # deduplicate (preserve order)
ab::arr::join  ARRAY SEPARATOR    # join with separator
ab::arr::slice ARRAY START [END]  # subarray
```

## log — Structured Logging

```bash
ab::import log

# Config: AB_LOG_LEVEL, AB_LOG_FILE, AB_LOG_NO_COLOR, AB_LOG_TIMESTAMPS

ab::log::debug   MESSAGE          # lowest level
ab::log::info    MESSAGE          # general information
ab::log::success MESSAGE          # operation succeeded
ab::log::warn    MESSAGE          # warning
ab::log::error   MESSAGE          # non-fatal error
ab::log::fatal   MESSAGE [CODE]   # error + exit (default code: 1)
ab::log::section TITLE            # visual section separator
ab::log::set_level LEVEL          # change level at runtime
```

## str — String Manipulation

```bash
ab::import str

ab::str::trim        STRING                  # strip whitespace
ab::str::upper       STRING                  # uppercase (cross-shell)
ab::str::lower       STRING                  # lowercase (cross-shell)
ab::str::length      STRING                  # character count
ab::str::contains    STRING SUBSTRING        # exit 0 if found
ab::str::starts_with STRING PREFIX           # exit 0 if starts with
ab::str::ends_with   STRING SUFFIX           # exit 0 if ends with
ab::str::replace     STRING SEARCH REPL      # first occurrence
ab::str::replace_all STRING SEARCH REPL      # all occurrences
ab::str::split       STRING DELIM            # print parts on separate lines
ab::str::repeat      STRING COUNT            # repeat N times
ab::str::pad_left    STRING WIDTH [CHAR]     # left-pad
ab::str::pad_right   STRING WIDTH [CHAR]     # right-pad
ab::str::strip_ansi  STRING                  # remove ANSI escapes
```

## math — Integer Arithmetic

```bash
ab::import math

ab::math::add    NUM...           # sum all arguments
ab::math::sub    NUM1 NUM2        # subtraction
ab::math::mul    NUM...           # product
ab::math::div    NUM1 NUM2        # integer division
ab::math::mod    NUM1 NUM2        # modulo
ab::math::max    NUM...           # maximum
ab::math::min    NUM...           # minimum
ab::math::abs    NUM              # absolute value
ab::math::clamp  VALUE MIN MAX    # clamp to [min, max]
ab::math::pow    BASE EXP         # integer exponentiation
ab::math::is_even NUM             # exit 0 if even
ab::math::is_odd  NUM             # exit 0 if odd
```

## task — Async Tasks

```bash
ab::import task

# ⚠️ CRITICAL: ALWAYS direct call + _AB_TASK_LAST_ID, NEVER $()
ab::task::run_async [--label L] [--done F] [--fail F] CMD [ARGS...]
TID="${_AB_TASK_LAST_ID}"

ab::task::wait       TID          # block until done; return exit code
ab::task::is_running TID          # exit 0 if running
ab::task::is_done    TID          # exit 0 if completed successfully
ab::task::is_failed  TID          # exit 0 if failed
ab::task::status     TID          # print: running|done|failed|cancelled
ab::task::output     TID          # print captured stdout
ab::task::exit_code  TID          # print exit code
ab::task::cancel     TID          # SIGTERM + SIGKILL
ab::task::cancel_all              # cancel all running tasks
ab::task::cleanup                 # remove state for completed tasks
ab::task::run_parallel [--jobs N] CMD...   # bounded parallel
ab::task::run_pool N FUNCTION     # worker pool (stdin as input)
ab::task::set_max_jobs N          # set default concurrency
```

## store — Key-Value Persistence

```bash
ab::import store

# Config: AB_STORE_DIR (default: ~/.local/share/astrabash/store)

ab::store::set     KEY VALUE [TTL_SECS]  # store (optional TTL)
ab::store::get     KEY                    # retrieve (empty if missing/expired)
ab::store::has     KEY                    # exit 0 if present and not expired
ab::store::delete  KEY                    # remove
ab::store::list                           # print all non-expired keys
ab::store::dump                           # print all key=value pairs
ab::store::flush                          # delete all keys
```

## format — Human-Readable Output

```bash
ab::import format

ab::format::bytes      BYTES           # "1.5 MB"
ab::format::duration_s SECONDS         # "1h 5m 30s"
ab::format::duration_ms MILLISECONDS   # "5.4s"
ab::format::number     NUM             # "1,234,567"
ab::format::percent    VALUE TOTAL     # "75.0%"
ab::format::truncate   STRING MAX [S]  # "hello w…"
ab::format::pad_left   STRING W [C]    # pad left
ab::format::pad_right  STRING W [C]    # pad right
ab::format::pad_center STRING W [C]    # center
ab::format::table      HEADERS -- ROW...  # ASCII box table
ab::format::banner     TEXT            # visual banner
ab::format::hr         [CHAR] [WIDTH]  # horizontal rule
```

## http — HTTP Client

```bash
ab::import http

# Backends: curl, wget (auto-selected)

ab::http::get         URL [HEADERS...]         # GET
ab::http::post        URL BODY [HEADERS...]    # POST
ab::http::put         URL BODY [HEADERS...]    # PUT
ab::http::delete      URL [HEADERS...]         # DELETE
ab::http::download    URL FILE                 # download to file
ab::http::status_code URL                      # print HTTP status
```

## mutex — Named Mutexes

```bash
ab::import mutex

# Config: export AB_MUTEX_DIR (for cross-process use)

ab::mutex::acquire    NAME [TIMEOUT_SECS]   # acquire (blocking)
ab::mutex::release    NAME                  # release
ab::mutex::try_acquire NAME                 # non-blocking attempt
ab::mutex::with       NAME CMD [ARGS...]    # RAII-style
ab::mutex::is_held    NAME                  # exit 0 if held
ab::mutex::owner      NAME                  # print holder PID
ab::mutex::list                             # list all mutexes
ab::mutex::release_all                      # release all (current process)
```

## notify — Desktop Notifications

```bash
ab::import notify

# Backends: notify-send (Linux), osascript (macOS), kdialog (KDE)

ab::notify::send     TITLE [BODY] [URGENCY]  # generic
ab::notify::info     TITLE [BODY]            # informational
ab::notify::success  TITLE [BODY]            # success
ab::notify::warn     TITLE [BODY]            # warning
ab::notify::error    TITLE [BODY]            # error
ab::notify::available                        # exit 0 if backend available
ab::notify::backend                          # print backend name
```

## clipboard — Clipboard Access

```bash
ab::import clipboard

# Backends: pbcopy/pbpaste (macOS), wl-copy/wl-paste (Wayland),
#           xclip / xsel (X11), clip.exe (WSL)

ab::clipboard::copy       TEXT      # copy text
ab::clipboard::paste                 # print clipboard content
ab::clipboard::copy_file  FILEPATH  # copy file contents
ab::clipboard::clear                 # clear clipboard
ab::clipboard::available             # exit 0 if backend available
ab::clipboard::backend               # print backend name
```

## Lock Subsystem (no import needed)

```bash
# Available without ab::import — always loaded as runtime subsystem
# Config: export AB_LOCK_DIR (MUST be exported for cross-process use)

ab::lock::acquire    NAME [TIMEOUT] [POLL]  # blocking acquire
ab::lock::release    NAME                   # release
ab::lock::is_locked  NAME                   # exit 0 if locked
ab::lock::owner      NAME                   # print holder PID
ab::lock::with       NAME CMD [ARGS...]     # RAII-style
ab::lock::with_timeout TIMEOUT NAME CMD [ARGS...]  # RAII with timeout
ab::lock::cleanup                           # release all (current process)
ab::lock::list                              # name pid timestamp
```

---

## See Also

- [docs/api/index.md](../docs/api/index.md) — complete API with examples
- [Runtime API Reference](Runtime-API-Reference) — registry, events, cache, context, compat
- [Environment Variables](Environment-Variables) — all configuration
- [Exit Codes](../docs/reference/exit-codes.md) — return values from all functions
