# API Documentation Accuracy Audit

**العربية | [Arabic section below](#المرجع-العربي-تدقيق-دقة-الوثائق)**

This report is the single source of truth for **how well the API reference
matches the real framework**. A *ghost function* is a function that a doc
page shows in examples or signatures but that **does not exist** anywhere
in the framework — running such an example fails. This audit was created
on 2026-12-14 (AstraBash 2.3.9) because a systematic scan found that a
large fraction of `docs/api/modules/*.md` had been generated from an
imagined template rather than from the code.

هذا التقرير هو المرجع الوحيد لمدى تطابق مرجع الـ API مع الإطار الحقيقي.
*الدالة الشبحية* هي دالة تعرضها صفحة التوثيق في أمثلتها أو تواقيعها لكنها
**غير موجودة** في الإطار إطلاقًا — أي مثال يستدعيها يفشل عند التشغيل.

## Method — الطريقة

The scanner `scripts/audit_docs.sh` (committed with this report) works in
two steps:

1. Source `astrabash.sh` and run `ab::import` for **every published
   module**, then dump all defined functions (`declare -F`). This is the
   ground truth — the same set a user script can actually call.
2. Extract every `ab::…` token from each `docs/api/modules/*.md` page and
   check it against that set. Tokens that belong to the page's own module
   but do not exist are **ghosts**; tokens of *other* modules that do not
   exist are **broken cross-references**.

Run it yourself:

```bash
bash scripts/audit_docs.sh          # full list per page
bash scripts/audit_docs.sh --quiet  # counts only
```

## Fixed on 2026-12-14 — ما أُصلح في هذا التدقيق

Five of the worst pages were **fully rebuilt on the real API** — every
exported function documented, every example executed before publication:

| Page | Real functions | Arabic page |
| --- | --- | --- |
| [`sys.md`](modules/sys.md) | 32 | [`sys.ar.md`](modules/sys.ar.md) |
| [`os.md`](modules/os.md) | 39 | [`os.ar.md`](modules/os.ar.md) |
| [`validate.md`](modules/validate.md) | 35 | [`validate.ar.md`](modules/validate.ar.md) |
| [`str.md`](modules/str.md) | 32 | [`str.ar.md`](modules/str.ar.md) |
| [`time.md`](modules/time.md) | 30 | [`time.ar.md`](modules/time.ar.md) |
| [`schema.md`](modules/schema.md) | 9 | [`schema.ar.md`](modules/schema.ar.md) |
| [`log.md`](modules/log.md) | 18 | [`log.ar.md`](modules/log.ar.md) |
| [`lock.md`](modules/lock.md) | 9 | — |
| [`mutex.md`](modules/mutex.md) | 9 | — |
| [`ansi.md`](modules/ansi.md) | 30 | [`ansi.ar.md`](modules/ansi.ar.md) |
| [`assert.md`](modules/assert.md) | 36 | [`assert.ar.md`](modules/assert.ar.md) |
| [`bench.md`](modules/bench.md) | 9 | [`bench.ar.md`](modules/bench.ar.md) |
| [`cli.md`](modules/cli.md) | 18 | [`cli.ar.md`](modules/cli.ar.md) |
| [`crypto.md`](modules/crypto.md) | 19 | [`crypto.ar.md`](modules/crypto.ar.md) |
| [`clipboard.md`](modules/clipboard.md) | 6 | [`clipboard.ar.md`](modules/clipboard.ar.md) |
| [`color.md`](modules/color.md) | 31 public (+ `_rgb_to_256` internal) | — |

**2026-12-19 (v2.3.26) — color joined the fixed set and the intentional-warning
classification was re-verified live.** `color.md` was rebuilt on the real
31-function API (`scripts/verify_color_doc.sh`: 116 assertions, 0 failures —
byte captures, depth-2 fallback, degradation matrix, verbatim error gates,
theme tables, and a zero-ghost audit of the page itself);
`scripts/execute_doc_examples.sh` now runs 19/19 example scripts, 3 of them
from color.md. The live scanner was re-run and every remaining flag on the
previously rebuilt pages was checked: the ghost names flagged on
ansi/assert/bench/cli/log/schema/str/time/sys/os appear **only in prose
warning boxes and mapping tables** (e.g. ansi.md's "What does NOT exist"
section mapping `clear_line` to `erase_line`), never inside executable
example blocks — so they remain intentional mentions and every example
suite stays fully runnable (19/19 EXEC-OK).

The `schema.md` row was added on 2026-12-14 during the 2.3.10 development run:
the module's code was hardened (field-name gate, literal default values,
`printf -v` writes, `_ab_sch_`-prefixed internals) and the page would
otherwise have documented stale contracts on top of 4 ghost functions
(`define`, `validate_strict`, `extend`, `apply_defaults`). All 9 real
functions documented; all 14 published examples executed; the 4 ghost tokens
the scanner still reports are the intentional warnings in the accuracy note
and FAQ. The Arabic parallel page was created in the same run.

The `log.md` row was added on 2026-12-15 during the 2.3.12 documentation
run — it was the top of the rebuild queue. All 18 real functions documented
(`set_level`, `get_level`, `set_file`, `set_format`, `enable_color`,
`disable_color`, `enable_timestamps`, `disable_timestamps`, `trace`,
`debug`, `info`, `warn`, `error`, `fatal`, `structured`, `audit`, `rotate`,
`flush`) with 56 executed assertions (`scripts/verify_log_doc.sh`, committed
with the docs). The rebuild **found a real bug**: the JSON format emitted
invalid JSON for messages containing backslashes (the `%b` printf
un-escaped the JSON escaping) — fixed in 2.3.12 with 4 regression tests.
The Arabic parallel page `log.ar.md` was created in the same run, and the
patterns page [`log_advanced.md`](modules/log_advanced.md) was rebuilt on
the real API too (it had documented `add_file`, `set_max_size`,
`set_max_files`, `push_context`/`pop_context`, `github_actions`/
`gitlab_ci` formats and six dead `AB_LOG_*` environment variables — none
of which exist). The 8 ghost tokens the scanner still reports on `log.md`
and the 5 on `log_advanced.md` are the intentional warnings in their
accuracy notes and "does NOT exist" tables.

The `ansi.md` and `assert.md` rows were added on 2026-12-16 during the
2.3.20 documentation run — they were entries #1 and #2 of the rebuild
queue. Both pages were rebuilt on the real API with 114 executed
verification assertions (`scripts/verify_ansi_assert_docs.sh`, committed
with the docs, every emitted byte sequence captured with `od -c`), and
all six complete-script examples were executed as published
(`scripts/execute_doc_examples.sh`). ansi.md had documented a fictional
API of 15 names (`color`, `style`, `wrap`, `esc`, `csi`, `raw`, `is_tty`,
`cols`, `rows`, `size`, `cursor_to`, `clear_line`, `clear_screen`,
`clear_to_end_of_line`, `clear_to_start_of_line`); assert.md had
documented 12 (`arr_contains`, `arr_length`, `between`, `exit_code`,
`fail`, `file_not_exists`, `ge`, `le`, `match`, `not_match`, `section`,
`summary`). The rebuild **found a real bug**: `ab::assert::suite_begin`
printed its color constants through printf `%s`, so terminals received
the literal text `\033[1m` instead of real ESC bytes — fixed in 2.3.20
with 8 regression assertions in `tests/modules/test_assert.sh`. The
Arabic parallel pages `ansi.ar.md` and `assert.ar.md` were created in the
same run (Arabic API pages now total 9). The ghost tokens the scanner
still reports on both pages and their Arabic twins are the intentional
warnings in their accuracy notes and "does NOT exist" tables.

The `lock.md` and `mutex.md` rows were added on 2026-12-16 during the
2.3.17 testing run, alongside the lock-protocol code changes in the same
release. Both pages were rebuilt on the real API with 36/36 executed
verification assertions (`scripts/verify_lock_mutex_docs.sh`): lock.md
had documented a ghost `try_acquire` (real API: `ab::lock::try`), ghost
`MAX_TRIES` parameter and default, `is_held` (real: `is_locked`),
`force_release` and `is_stale` (neither exists — stale recovery is
automatic under the claim protocol), plus the pre-protocol rm -rf
recovery description; mutex.md had documented a ghost `acquire_or_fail`,
ghost `AB_MUTEX_POLL_MS`/`AB_MUTEX_STALE_TIMEOUT` variables, a wrong
`AB_MUTEX_DIR` default, and described mutex as a wrapper over lock
(it is an independent implementation sharing the token protocol).
The wiki (`Lock-Subsystem.md`) and the concurrency tutorial carried the
same lock-side ghosts and were corrected in the same run. The scanner
now reports **zero** ghost tokens on both pages.

The `bench.md` and `cli.md` rows were added on 2026-12-17 during the
2.3.22 documentation run — entries #1 and #2 of the rebuild queue. Both
pages were rebuilt on the real API with 102 executed verification
assertions (`scripts/verify_bench_cli_docs.sh`), and all twelve
complete-script examples across the four pages were executed as published
by the extended `scripts/execute_doc_examples.sh` (6 pre-existing + 6 new).
bench.md had documented a fictional API of 9 names (`boot_modes`,
`compare_all`, `export`, `get_stat`, `run_bash`, `start_timer`,
`stop_timer`, `time`, `time_block`); cli.md had documented 15
(`arg`, `arg_get`, `description`, `dispatch`, `example`, `flag`,
`flag_set`, `get`, `get_or_default`, `name`, `option`, `parse_or_exit`,
`rest_args`, `rest_get`, `subcommand`) plus a fabricated "exits with
code 2 on parse error" behavior (the real parser has no error mode —
unknown flags are silently ignored). The verification surfaced real
contract subtleties now documented on both pages: `bench::compare`
takes single-word commands only (a quoted multi-word string silently
benchmarks nothing), `run` with 0 iterations prints the `min=999999999`
sentinel, `baseline`/`assert_faster` messages go to stderr, the cli
parser hard-wires bare `-h`/`-v`/`--help`/`--version` to the built-in
flags before looking at user flags (reserved shorts), options consume
the next token blindly, and `run` dispatches handlers with exactly one
empty-string argument when no positionals exist. The Arabic parallel
pages `bench.ar.md` and `cli.ar.md` were created in the same run
(Arabic API pages now total 11). The ghost tokens the scanner still
reports on both pages are the intentional warnings in their accuracy
notes and "does NOT exist" tables.

The `crypto.md` and `clipboard.md` rows were added on 2026-12-18 during
the 2.3.24 documentation run — crypto.md held 8 ghost functions
(`sha256_file`, `base64url_encode`, `checksum_file`, `verify_file`,
`checksum_dir`, `random_alphanumeric`, `random_int`, `constant_time_eq`)
and never mentioned 6 real ones (`encrypt_aes`, `decrypt_aes`,
`jwt_decode`, `bcrypt_hash`, `bcrypt_verify`, `pbkdf2`); its example
sha256 digest was invented and did not match the real one. clipboard.md
had documented `copy_stdin` (real: `ab::clipboard::copy` with no
argument) and the nonexistent `paste_file`. Both pages were rebuilt on
the real API with 100+ executed assertions (`scripts/verify_crypto_clipboard_docs.sh`)
and 4 new complete-script examples executed as published by
`scripts/execute_doc_examples.sh` (16 total now). The verification
**found three real bugs**, all fixed in 2.3.24 with regression canaries
in `tests/modules/test_crypto.sh` (34 → 47 assertions):
`ab::crypto::pbkdf2` interpolated PASSWORD/SALT/ITERATIONS into the
python source (canary-proven arbitrary-code execution — same class as
the 2.3.23 hmac fix; now env-transported with an iters integer gate),
`bcrypt_hash`/`bcrypt_verify` had the same interpolation class, and
`ab::crypto::decrypt_aes` returned empty output on OpenSSL 3.x because
`openssl base64 -d` without `-A` needs a trailing newline. Both pages
now write their "does NOT exist" warnings **without** the `ab::`
prefix, so the scanner reports zero on them (the intentional-warning
tokens in the older rebuilt pages remain counted). The Arabic parallel
pages `crypto.ar.md` and `clipboard.ar.md` were created in the same run
(Arabic API pages now total 13).

The remaining ghost tokens inside the rebuilt pages are **intentional**:
they are the names listed in each page's accuracy note ("these functions
do NOT exist") so that AI models and humans do not re-invent them.
As of the 2026-12-20 run (v2.3.28) the scanner attributes **115** of its
389 hits to these intentional warnings — 112 across the rebuilt English
pages (ansi 15, assert 12, bench 9, cli 15, log 8, os 8, schema 4,
str 13, sys 4, time 16, validate 8) plus 3 in `uuid.md`'s accuracy
note. The lock/mutex/log_advanced warnings from earlier runs were purged
entirely (2.3.17/2.3.21) and now count zero. The crypto/clipboard pages
write their warnings without the `ab::` prefix (plain function names),
so the scanner reports zero tokens on them.

The 2026-12-20 run (v2.3.28) rebuilt **`config.md`** from scratch on the
real 18-function API (`load`/`load_env`/`load_ini`/`load_kv`/`get`/`set`/
`has`/`unset`/`keys`/`sections`/`count`/`dump`/`export`/`merge`/`clear`/
`write_env`/`write_ini`/`from_env`) — the old page documented 13 ghost
functions and an invented priority system, dot notation, JSON support and
`get KEY [DEFAULT]` semantics, none of which exist. Every example on the
new page was executed first; the page documents the real section-isolation
model, the real error codes (`ERR_CONFIG_MISSING_ARG` / `ERR_CONFIG_NOT_FOUND`),
and the real sharp edge where inline comments truncate space-containing
values at their first space. Verified by `scripts/verify_config_doc.sh`
(76 checks: function existence, executed contracts, ghost absence, EN/AR
twin code-fence parity) and the bootstrap example registered in
`scripts/execute_doc_examples.sh` (EXEC-OK). The Arabic twin
`config.ar.md` was created in the same run (Arabic API pages now total 15).

In addition, unambiguous broken cross-references in the other pages were
replaced with verified real equivalents so their examples run:

| Ghost | Replaced with | Verified? |
| --- | --- | --- |
| `ab::log::success` | `ab::log::info` | yes — executed on 2.3.9 |
| `ab::log::section "X"` | `ab::log::info "── X ──"` | yes — executed on 2.3.9 |
| `ab::validate::integer` | `ab::validate::is_integer` | yes — executed on 2.3.9 |
| `ab::validate::in_list` | `ab::validate::one_of` | yes — executed on 2.3.9 |
| `ab::os::cpu_count` | `ab::os::cpu_cores` | yes — executed on 2.3.9 |
| `ab::os::disk_free` | `ab::sys::disk_free` | yes — executed on 2.3.9 |
| `ab::os::load_average` | `ab::sys::load_avg` | yes — executed on 2.3.9 |
| `ab::sys::sleep` | `ab::time::sleep` | yes — executed on 2.3.9 |
| `ab::uuid::v4` | `ab::crypto::uuid` | yes — executed on 2.3.9 |

`log.md` carried the same fictional API as the pages above — it sat at the
top of the rebuild queue until the 2026-12-15 run rebuilt it (see the Fixed
table above). Its `success`/`section` replacement rows in the mechanical
replacement table are now superseded by the real page.

## Rebuild queue — طابور إعادة البناء

**25 pages remain to be rebuilt on the real API, carrying
274 ghost references** (2026-12-20, v2.3.28: `config.md` joined the fixed
set and gained its Arabic twin `config.ar.md` — the scanner now reports
389 tokens on 37 pages; 115 of those are the
intentional warnings inside the rebuilt pages —
112 across the rebuilt pages plus 3 in uuid.md's
accuracy note; the lock/mutex/log_advanced/crypto/clipboard/config pages
now report zero).
Ordered by how central the
module is; each rebuild follows the same bar as the finished ones:
every real function documented, every example executed first.

| # | Page | Real fns | Ghost refs | Ghost names documented today |
| --- | --- | --- | --- | --- |
| 1 | [`docker.md`](modules/docker.md) | 40 | 12 | `ab::docker::api_version`, `ab::docker::compose_exec`, `ab::docker::copy`, `ab::docker::exec_interactive`, `ab::docker::exists`, `ab::docker::id`, `ab::docker::image_exists`, `ab::docker::ip`, `ab::docker::kill`, `ab::docker::list`, `ab::docker::status`, `ab::docker::system_prune` |
| 2 | [`env.md`](modules/env.md) | 21 | 13 | `ab::env::ci_name`, `ab::env::get_bool`, `ab::env::get_int`, `ab::env::get_list`, `ab::env::is_ci`, `ab::env::is_not_set`, `ab::env::is_set`, `ab::env::keys`, `ab::env::load_file`, `ab::env::namespace`, `ab::env::require_ci`, `ab::env::set_default`, `ab::env::write_file` |
| 3 | [`file.md`](modules/file.md) | 32 | 15 | `ab::file::is_dir`, `ab::file::is_empty`, `ab::file::is_newer`, `ab::file::is_older`, `ab::file::mime`, `ab::file::mkdir`, `ab::file::mktemp`, `ab::file::mktemp_dir`, `ab::file::read_lines`, `ab::file::realpath`, `ab::file::stem`, `ab::file::touch`, `ab::file::truncate`, `ab::file::write_atomic`, `ab::file::write_locked` |
| 4 | [`fmt.md`](modules/fmt.md) | 30 | 15 | `ab::fmt::bin`, `ab::fmt::center`, `ab::fmt::float`, `ab::fmt::fmt`, `ab::fmt::hex`, `ab::fmt::indent`, `ab::fmt::int`, `ab::fmt::interpolate`, `ab::fmt::interpolate_env`, `ab::fmt::ljust`, `ab::fmt::oct`, `ab::fmt::printf`, `ab::fmt::println`, `ab::fmt::rjust`, `ab::fmt::sprintf` |
| 5 | [`format.md`](modules/format.md) | 15 | 5 | `ab::format::bytes_si`, `ab::format::duration_since`, `ab::format::list`, `ab::format::number_sep`, `ab::format::pad_center` |
| 6 | [`git.md`](modules/git.md) | 45 | 10 | `ab::git::add`, `ab::git::changed_files`, `ab::git::count_commits`, `ab::git::diff_staged`, `ab::git::is_branch`, `ab::git::is_tag`, `ab::git::last_commit`, `ab::git::last_tag`, `ab::git::remote_branches`, `ab::git::remote_url` |
| 7 | [`http.md`](modules/http.md) | 19 | 11 | `ab::http::build_url`, `ab::http::download_if_modified`, `ab::http::encode_url`, `ab::http::get_json`, `ab::http::get_silent`, `ab::http::is_ok`, `ab::http::response_header`, `ab::http::set_insecure`, `ab::http::set_max_redirects`, `ab::http::set_proxy`, `ab::http::set_retries` |
| 8 | [`ini.md`](modules/ini.md) | 12 | 7 | `ab::ini::create`, `ab::ini::delete_key`, `ab::ini::delete_section`, `ab::ini::get_section`, `ab::ini::keys`, `ab::ini::load_section`, `ab::ini::sections` |
| 9 | [`math.md`](modules/math.md) | 32 | 25 | `ab::math::average`, `ab::math::bc_calc`, `ab::math::bit_and`, `ab::math::bit_lshift`, `ab::math::bit_not`, `ab::math::bit_or`, `ab::math::bit_rshift`, `ab::math::bit_xor`, `ab::math::ceil_div`, `ab::math::eq`, `ab::math::factors`, `ab::math::ge`, `ab::math::gt`, `ab::math::is_even`, `ab::math::is_negative`, `ab::math::is_odd`, `ab::math::is_positive`, `ab::math::is_prime`, `ab::math::is_zero`, `ab::math::le`, `ab::math::lt`, `ab::math::percent_of`, `ab::math::random_choice`, `ab::math::range`, `ab::math::sign` |
| 10 | [`net.md`](modules/net.md) | 26 | 23 | `ab::net::cidr_to_range`, `ab::net::find_free_port`, `ab::net::if_ip`, `ab::net::if_is_up`, `ab::net::if_mac`, `ab::net::ip_in_cidr`, `ab::net::ip_valid`, `ab::net::is_online`, `ab::net::latency`, `ab::net::local_ip`, `ab::net::mx_records`, `ab::net::port_available`, `ab::net::port_pid`, `ab::net::resolve`, `ab::net::resolve_ipv4`, `ab::net::resolve_ipv6`, `ab::net::reverse_resolve`, `ab::net::scan_ports`, `ab::net::txt_records`, `ab::net::url_decode`, `ab::net::url_encode`, `ab::net::url_parse`, `ab::net::wait_for_host` |
| 11 | [`notify.md`](modules/notify.md) | 8 | 1 | `ab::notify` |
| 12 | [`path.md`](modules/path.md) | 20 | 18 | `ab::path::absolute`, `ab::path::find_up`, `ab::path::glob`, `ab::path::is_dir`, `ab::path::is_file`, `ab::path::is_same`, `ab::path::is_symlink`, `ab::path::parent`, `ab::path::parts`, `ab::path::path_append`, `ab::path::path_dirs`, `ab::path::path_has`, `ab::path::path_prepend`, `ab::path::realpath`, `ab::path::sibling`, `ab::path::stem`, `ab::path::temp_file`, `ab::path::without_extension` |
| 13 | [`pipeline.md`](modules/pipeline.md) | 14 | 9 | `ab::pipeline::add`, `ab::pipeline::compose`, `ab::pipeline::composed`, `ab::pipeline::create`, `ab::pipeline::on_error`, `ab::pipeline::pipe`, `ab::pipeline::run_file`, `ab::pipeline::run_parallel`, `ab::pipeline::set_env` |
| 14 | [`proc.md`](modules/proc.md) | 24 | 25 | `ab::proc::background`, `ab::proc::children_of`, `ab::proc::cmd_of`, `ab::proc::count`, `ab::proc::exists`, `ab::proc::find`, `ab::proc::kill_all`, `ab::proc::mem_bytes`, `ab::proc::monitor`, `ab::proc::name_of`, `ab::proc::nice`, `ab::proc::open_files`, `ab::proc::parent_of`, `ab::proc::pidfile_cleanup`, `ab::proc::pidfile_read`, `ab::proc::pidfile_valid`, `ab::proc::pidfile_write`, `ab::proc::pids_of`, `ab::proc::reload`, `ab::proc::renice`, `ab::proc::terminate`, `ab::proc::threads`, `ab::proc::uptime_secs`, `ab::proc::user_of`, `ab::proc::wait_any` |
| 15 | [`progress.md`](modules/progress.md) | 12 | 12 | `ab::progress::bar_inline`, `ab::progress::finish`, `ab::progress::init`, `ab::progress::multi_init`, `ab::progress::multi_refresh`, `ab::progress::multi_set`, `ab::progress::set`, `ab::progress::set_color`, `ab::progress::step_done`, `ab::progress::step_fail`, `ab::progress::step_start`, `ab::progress::steps_init` |
| 16 | [`prompt.md`](modules/prompt.md) | 9 | 8 | `ab::prompt::ask`, `ab::prompt::ask_required`, `ab::prompt::ask_secret`, `ab::prompt::ask_secret_confirmed`, `ab::prompt::ask_with_validation`, `ab::prompt::menu`, `ab::prompt::select_multiple`, `ab::prompt::yes_or_no` |
| 17 | [`queue.md`](modules/queue.md) | 12 | 4 | `ab::queue::clear`, `ab::queue::create`, `ab::queue::list`, `ab::queue::wait_and_pop` |
| 18 | [`retry.md`](modules/retry.md) | 10 | 4 | `ab::retry::preset_database`, `ab::retry::preset_fast`, `ab::retry::preset_network`, `ab::retry::while` |
| 19 | [`semver.md`](modules/semver.md) | 23 | 7 | `ab::semver::ge`, `ab::semver::le`, `ab::semver::max_satisfying`, `ab::semver::set_build`, `ab::semver::set_prerelease`, `ab::semver::sort_desc`, `ab::semver::strip` |
| 20 | [`spinner.md`](modules/spinner.md) | 11 | 5 | `ab::spinner::set_failure_color`, `ab::spinner::set_interval`, `ab::spinner::set_success_color`, `ab::spinner::start_named`, `ab::spinner::stop_named` |
| 21 | [`table.md`](modules/table.md) | 15 | 5 | `ab::table::print`, `ab::table::set_max_width`, `ab::table::set_width`, `ab::table::to_csv`, `ab::table::to_json` |
| 22 | [`task.md`](modules/task.md) | 27 | 11 | `ab::task::elapsed`, `ab::task::is_complete`, `ab::task::kill`, `ab::task::kill_all`, `ab::task::on_failure`, `ab::task::on_success`, `ab::task::run_sync`, `ab::task::state`, `ab::task::stderr`, `ab::task::tail`, `ab::task::wait_timeout` |
| 23 | [`template.md`](modules/template.md) | 18 | 3 | `ab::template::clear_var`, `ab::template::include_partial`, `ab::template::render_html` |
| 24 | [`ui.md`](modules/ui.md) | 36 | 14 | `ab::ui::alert_error`, `ab::ui::alert_info`, `ab::ui::alert_success`, `ab::ui::alert_warning`, `ab::ui::checklist`, `ab::ui::checklist_done`, `ab::ui::columns`, `ab::ui::info_box`, `ab::ui::section`, `ab::ui::stat`, `ab::ui::status_fail`, `ab::ui::status_ok`, `ab::ui::status_pending`, `ab::ui::status_warn` |
| 25 | [`url.md`](modules/url.md) | 15 | 12 | `ab::url::add_param`, `ab::url::add_params`, `ab::url::encode_path`, `ab::url::host`, `ab::url::is_https`, `ab::url::path`, `ab::url::port`, `ab::url::query`, `ab::url::query_param`, `ab::url::remove_param`, `ab::url::scheme`, `ab::url::valid` |

> The ghost-name column is the inventory of what must **disappear** from
> each page. The real-function set for each module comes from its
> `modules/<name>/manifest.sh` — treat the manifest, not the old page, as
> the specification when rebuilding.

## Verified-clean pages — صفحات نظيفة مُتحقق منها

| Page | Real fns | Rebuilt on |
| --- | --- | --- |
| [`arr.md`](modules/arr.md) | 32 | 2026-12-14 |
| [`json.md`](modules/json.md) | 18 | 2026-12-13 |
| [`dotenv.md`](modules/dotenv.md) | 12 | 2026-12-13 |
| [`watch.md`](modules/watch.md) | 11 | 2026-12-13 |
| [`lock.md`](modules/lock.md) | 9 | 2026-12-16 |
| [`mutex.md`](modules/mutex.md) | 9 | 2026-12-16 |
| [`uuid.md`](modules/uuid.md) | 0 (no uuid module — page documents ab::crypto::uuid) | 2026-12-11 |
| [`crypto.md`](modules/crypto.md) | 19 | 2026-12-18 |
| [`clipboard.md`](modules/clipboard.md) | 6 | 2026-12-18 |

`uuid.md` deserves a note: there is **no** uuid module in the framework;
the page correctly documents `ab::crypto::uuid` and
`ab::validate::is_uuid` and warns about the non-existent
`ab::uuid::v4` family.

---

## المرجع العربي — تدقيق دقة الوثائق

هذا التقرير هو مصدر الحقيقة الوحيد لمدى **تطابق مرجع الـ API مع الإطار
الحقيقي**. *الدالة الشبحية* هي دالة تعرضها صفحة التوثيق لكنها غير موجودة
في الإطار — وأي مثال ينادي بها يفشل. أُنشئ هذا التدقيق في 2026-12-14
(‏AstraBash 2.3.9) بعد أن كشف المسح المنهجي أن جزءًا كبيرًا من صفحات
`docs/api/modules/*.md` وُلّدت من قالب متخيّل لا من الكود.

الماسح `scripts/audit_docs.sh` المرفق بهذا التقرير يستورد كل الوحدات
المنشورة ثم يقارن كل رمز `ab::…` في كل صفحة ضد الدوال المعرفة فعليًا.

في تشغيلة 2026-12-14: أُعيد بناء خمس صفحات بالكامل على الـ API الحقيقي
(‏sys وos وvalidate وstr وtime — كل دالة موثقة وكل مثال منفَّذ قبل النشر،
مع ترجمة عربية موازية لكل منها بصيغة `.ar.md`)، وأُصلحت الإشارات
المشتركة المكسورة غير الملتبسة (الجدول أعلاه). وفي تشغيلة 2026-12-16
(‏2.3.17): أُعيد بناء `lock.md` و`mutex.md` على الـ API الحقيقي مع تنفيذ
كل مثال (36/36) وتصحيح الأشباح نفسها في الـ wiki والبرنامج التعليمي
للتزامن. وفي تشغيلة 2026-12-16 (‏2.3.20): أُعيد بناء `ansi.md` و`assert.md`
(الإدخالان 1 و2 من الطابور) مع 114 تأكيد تنفيذ وأمثلة كاملة منفَّذة كما
نُشرت، وكشف التحقق عيبًا حقيقيًا في `ab::assert::suite_begin` أُصلح،
مع الصفحتين العربيتين `ansi.ar.md` و`assert.ar.md`. وفي تشغيلة
2026-12-17 (‏2.3.22): أُعيد بناء `bench.md` و`cli.md` (الإدخالان 1 و2 من
الطابور) مع 102 تأكيد تنفيذ (`scripts/verify_bench_cli_docs.sh`) وتنفيذ
الأمثلة الكاملة الاثني عشر كما نُشرت، مع الصفحتين العربيتين `bench.ar.md`
و`cli.ar.md`. وفي تشغيلة 2026-12-18 (‏2.3.24): أُعيد بناء `crypto.md`
(ثماني دوال شبحية محذوفة وست دوال حقيقية مضافة توثيقًا) و`clipboard.md`
(شبحيتا `copy_stdin` و`paste_file` محذوفتان) مع أكثر من 100 تأكيد تنفيذ
(`scripts/verify_crypto_clipboard_docs.sh`) و4 أمثلة كاملة منفَّذة،
والتحقق كشف **ثلاثة عيوب حقيقية** أُصلحت في 2.3.24: حقن مصدر بايثون في
`pbkdf2` و`bcrypt_hash`/`bcrypt_verify` (مثبت بالكاناري — نفس فئة إصلاح
hmac 2.3.23) و`decrypt_aes` الذي كان يعيد مخرجًا فارغًا على OpenSSL 3.x —
مع الصفحتين العربيتين `crypto.ar.md` و`clipboard.ar.md` — الصفحات
العربية الكاملة الآن **13**. تبقى **27 صفحة** في
طابور إعادة البناء تحمل **287 إشارة شبحية حقيقية** من أصل 429 إشارة
يجريها الماسح (115 منها تحذيرات مقصودة داخل الصفحات المُعاد بناؤها؛
صفحتا crypto/clipboard يكتبان تحذيراتهما دون بادئة `ab::` فتقول الماسح
صفرًا عنهما) —
الجدول الإنجليزي أعلاه هو الجرد الكامل.

