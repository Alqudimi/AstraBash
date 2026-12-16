# cli — CLI Framework

**العربية | [Arabic](cli.ar.md)**

The `cli` module is a declarative builder for bash command-line tools:
register commands, boolean flags and value options, parse `"$@"`, read the
results, and dispatch to handler functions — with automatic `--help`,
`--version` output and a bash-completion generator. Zero external tools;
works on bash 4+, bash 5 and zsh.

```bash
ab::import cli
```

> **Accuracy note (2026-12-17, AstraBash 2.3.22).** This page documents the
> **real** `cli` API — all **18** exported functions, every example executed
> before publication (`scripts/verify_bench_cli_docs.sh`). The previous
> version of this page documented a fictional API (`ab::cli::name`,
> `ab::cli::version`-as-setter, `ab::cli::description`, `ab::cli::usage`
> "override", `ab::cli::flag`/`ab::cli::option`/`ab::cli::arg` with
> `"--long|-s"` spec strings, `ab::cli::flag_set`, `ab::cli::get`,
> `ab::cli::get_or_default`, `ab::cli::arg_get`, `ab::cli::rest_args`,
> `ab::cli::rest_get`, `ab::cli::subcommand`, `ab::cli::dispatch`,
> `ab::cli::parse_or_exit`, `ab::cli::example`) — none of those exist, and
> the parser never "exits with code 2 on parse error" (there are no parse
> errors: unknown flags are silently ignored). See
> ["What does NOT exist"](#what-does-not-exist) and the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page — three contracts to internalize first.**
> (1) `ab::cli::init NAME VERSION DESC` sets app metadata **and** registers
> the built-in `help`/`version` flags — the shorts `-h` and `-v` are
> **reserved** and hard-wired to them. (2) `parse` has no error mode: it
> silently ignores unknown flags and never exits — validation is your job.
> (3) `run` dispatches by calling your handler function with **every
> positional argument** (exactly one empty-string argument when there are
> none); flags/options are read inside the handler with `get_flag`/
> `get_option` after `parse` has filled them.

---

## Quick start

A complete, copy-paste-runnable tool with a subcommand:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # adjust to your checkout
ab::import cli

cmd_greet() {                        # handler: receives the positionals
  local who="${1:-world}"
  local word
  word="$(ab::cli::get_option greeting)"
  [[ -z "${word}" ]] && word="Hello"
  if ab::cli::has_flag color; then
    printf '%s, %s!\n' "${word}" "${who}"
  else
    printf '%s, %s.\n' "${word}" "${who}"
  fi
}

cmd_version() { ab::cli::version; }  # built-in metadata, printed by the handler

ab::cli::init "hello" "1.2.0" "Greets people"
ab::cli::add_flag   "color"    -c  --color    "Add enthusiasm"
ab::cli::add_option "greeting" ""  --greeting "" "Custom greeting word"
ab::cli::add_command "greet"   cmd_greet    "Greet someone"
ab::cli::add_command "version" cmd_version  "Print the tool version"

ab::cli::parse --color --greeting Hi greet AstraBash
ab::cli::run
# → Hi, AstraBash!        (handler saw positional "AstraBash", option --greeting Hi)
```

The same tool answering `--version` (built-in flag, no handler needed) and
`--help`:

```bash
ab::cli::parse --version; ab::cli::run
# hello v1.2.0
ab::cli::parse --help; ab::cli::run
#
# hello — Greets people
#
# Usage: hello [command] [flags] [options]
#
# Commands:
#   greet                  Greet someone
#   version                Print the tool version
#
# Flags:
#   -h     --help                Show help and exit
#   -c     --color               Add enthusiasm
#   -v     --version             Show version and exit
#
# Options:
#        --greeting            Custom greeting word (default: )
```

---

## Core API

### App setup — `ab::cli::init NAME [VERSION] [DESCRIPTION]`

Stores app metadata and registers two built-in boolean flags:

| Flag | Short | Long | Effect on `run` |
|---|---|---|---|
| `help` | `-h` | `--help` | prints the help screen, returns 0 |
| `version` | `-v` | `--version` | prints `NAME vVERSION`, returns 0 |

```bash
ab::cli::init "deploy" "2.1.0" "Deploys applications"
```

> **`-h` and `-v` are reserved.** The parser hard-codes a bare `-h`/`--help`
> to `help` and a bare `-v`/`--version` to `version` **before** it looks at
> your registered flags — a user flag registered with short `-v` can never
> be turned on by a bare `-v` (its long form still works). The framework's
> own tests pick `-V` for user "verbose" flags; you should too.

### Registration

| Function | Signature | Notes |
|---|---|---|
| `ab::cli::add_command` | `NAME HANDLER [DESCRIPTION]` | HANDLER is a function name; first matching token in `parse` becomes the subcommand |
| `ab::cli::add_flag` | `NAME [SHORT] [LONG] [DESCRIPTION]` | boolean, starts at `0`, set to `1` when present |
| `ab::cli::add_option` | `NAME [SHORT] [LONG] [DEFAULT] [DESCRIPTION]` | takes a value; starts at DEFAULT |
| `ab::cli::add_arg` | `NAME DESCRIPTION [REQUIRED]` | **no-op** — positionals are captured automatically; kept so scripts calling it don't break |

```bash
ab::cli::add_command "status" cmd_status "Check deployment status"
ab::cli::add_flag   "verbose" -V --verbose "Enable verbose output"
ab::cli::add_option "output"  -o --output  "" "Output file path"
ab::cli::add_arg    "ENVIRONMENT" "Target environment"    # harmless, no effect
```

### Parsing — `ab::cli::parse [ARGS…]`

Parses the arguments into module state. Semantics, all verified:

1. **Resets first.** Every `parse` call restores all flags to `0` and all
   options to their defaults — safe to call repeatedly.
2. **Built-ins first.** `-h`/`--help` set the `help` flag; `-v`/`--version`
   set the `version` flag (hard-coded, see the reserved-shorts note).
3. **Long options** accept both forms: `--output out.txt` (consumes the next
   token) and `--output=out.txt`.
4. **Options consume blindly.** `--output --verbose` sets
   `output="--verbose"` and leaves `verbose` at `0` — the next token is
   taken as the value even if it looks like another flag.
5. **Short clusters** are processed character by character through the
   generic flag lookup: `-cv` turns on every registered flag whose short
   matches a character. A bare `-h`/`-v` is hard-wired to the built-ins
   (rule 2), but **inside a cluster** those characters go through the same
   generic lookup as your flags — so a `-v` character may match your
   `-v`-shorted flag *or* the built-in `version`, depending on internal
   ordering. Avoid `-h`/`-v` shorts entirely (golden rule 1).
6. **Unknown flags are silently ignored** — there is no parse error and no
   exit code 2.
7. **First non-flag token matching a registered command** becomes the
   subcommand (`get_command`); every other non-flag token is a positional.

```bash
ab::cli::add_flag "verbose" -V --verbose "V"
ab::cli::add_option "output" -o --output "" "O"
ab::cli::parse --verbose --output=result.txt extra.txt
ab::cli::get_flag verbose     # → 1
ab::cli::get_option output    # → result.txt
ab::cli::get_arg 0            # → extra.txt

ab::cli::parse --output --verbose   # blind consumption:
ab::cli::get_option output    # → --verbose
ab::cli::get_flag verbose     # → 0

ab::cli::parse --no-such-flag xyz   # unknown flag ignored:
ab::cli::get_arg 0            # → xyz
```

### Accessors

| Function | Returns |
|---|---|
| `ab::cli::get_flag NAME` | flag value: `0` or `1` (empty if NAME unregistered) |
| `ab::cli::has_flag NAME` | rc 0 only when the flag's value is `1` |
| `ab::cli::get_option NAME` | option value (its default if not given on the command line) |
| `ab::cli::get_arg [INDEX]` | positional at INDEX (default `0`); empty string when missing |
| `ab::cli::get_command` | the parsed subcommand name (`""` when none) |

```bash
ab::cli::parse --verbose greet world
ab::cli::get_command           # → greet
ab::cli::get_arg               # → world        (index 0 is the default)
ab::cli::get_arg 1             # → (empty)
ab::cli::has_flag verbose && echo "verbose on"
ab::cli::has_flag help || echo "no --help"
```

### Dispatch — `ab::cli::run`

The runner, in exact priority order:

1. `help` flag set → `ab::cli::help`, rc 0
2. `version` flag set → `ab::cli::version`, rc 0
3. no subcommand parsed → `ab::cli::help`, rc 0
4. otherwise → call the registered handler with **all positionals**:

```bash
handler() { echo "argc=$# args=[$*]"; }
ab::cli::add_command "go" handler "g"
ab::cli::parse go; ab::cli::run        # → argc=1 args=[]      (one empty arg!)
ab::cli::parse go a b; ab::cli::run    # → argc=2 args=[a b]

ab::cli::parse --help; ab::cli::run    # → help screen, rc 0
ab::cli::parse --version; ab::cli::run # → tool v1.0.0
ab::cli::parse; ab::cli::run           # → help screen, rc 0 (no subcommand)
```

> The **one empty argument** when no positionals exist comes from the
> `"${_AB_CLI_POSITIONAL[@]:-}"` expansion. Write handlers that tolerate an
> empty first argument (`local who="${1:-world}"`), or check
> `ab::cli::get_command` yourself before calling `run`.

### Help, usage, version, errors

```bash
ab::cli::init "deploy" "2.1.0" "Deploys applications"
ab::cli::add_flag "verbose" -v --verbose "Enable verbose output"
ab::cli::add_option "output" -o --output "" "Output file"
status_cmd() { echo "status!"; }
ab::cli::add_command "status" status_cmd "Check deployment status"
ab::cli::add_command "push"  status_cmd "Push artifacts"
ab::cli::help
```

Output (exact format):

```

deploy — Deploys applications

Usage: deploy [command] [flags] [options]

Commands:
  push                  Push artifacts
  status                Check deployment status

Flags:
  -h     --help                Show help and exit
  -v     --verbose             Enable verbose output
  -v     --version             Show version and exit

Options:
  -o     --output              Output file (default: )

```

Commands, Flags and Options sections appear only when non-empty; entries
are sorted by name; the `-v` column shows the registered short (both the
user flag and the built-in version flag claim `-v` here — another reason
not to reuse it).

```bash
ab::cli::usage      # → Usage: deploy [command] [flags]
                    #   Run "deploy --help" for details.
ab::cli::version    # → deploy v2.1.0

ab::cli::error "something broke"        # stderr: Error: something broke
                                        #         Run "deploy --help" for usage.
echo "rc=$?"        # → rc=1
```

### Bash completion — `ab::cli::complete` / `ab::cli::complete_install`

`complete` filters the registered command names by the prefix
`${COMP_WORDS[COMP_CWORD]}` and fills `COMPREPLY` (always rc 0 — safe under
`set -e` even with no match). With an empty prefix every registered command
matches, in the internal map order (not sorted). `complete_install` prints
the four-line snippet that wires it into bash:

```bash
ab::cli::complete_install
# complete -F _ab_cli_deploy deploy
# _ab_cli_deploy() {
#   ab::cli::complete
# }

# Live use inside the completion function:
COMP_WORDS=(dep st); COMP_CWORD=1; ab::cli::complete
echo "${COMPREPLY[*]}"    # → status   (prefix-filtered)
```

Evaluate the snippet (usually from `~/.bashrc`):
`eval "$(mytool_complete_install 2>/dev/null)"` — or just paste the four
lines, replacing the function name.

---

## Complete runnable example — a multi-command tool

```bash
#!/usr/bin/env bash
# deploy.sh — run with: bash deploy.sh --env production push app.tar
set -euo pipefail
source /path/to/astrabash.sh
ab::import cli

do_push() {
  local artifact="${1:-}"
  local env
  env="$(ab::cli::get_option env)"
  if ab::cli::has_flag dry-run; then
    echo "[dry-run] would push ${artifact} to ${env}"
  else
    echo "pushing ${artifact} to ${env}"
  fi
}

do_status() {
  if ab::cli::has_flag verbose; then
    echo "verbose status report"
  else
    echo "status: ok"
  fi
}

ab::cli::init "deploy" "2.1.0" "Deploys applications"
ab::cli::add_flag   "dry-run" "" --dry-run "Show what would happen"
ab::cli::add_flag   "verbose" "" --verbose "More output"
ab::cli::add_option "env"     "" --env "" "Target environment"
ab::cli::add_command "push"   do_push   "Push an artifact"
ab::cli::add_command "status" do_status "Check status"

ab::cli::parse --env production --dry-run push app.tar
ab::cli::run
# → [dry-run] would push app.tar to production
```

## Complete runnable example — testing your CLI contract

```bash
#!/usr/bin/env bash
# test_deploy_cli.sh — parse/run pairs are cheap to test in-process
set -euo pipefail
source /path/to/astrabash.sh
ab::import cli assert

# (register the same commands as deploy.sh above — or source it)
ab::cli::init "deploy" "2.1.0" "test harness"
do_push() { echo "push:${1:-}:$(ab::cli::get_option env)"; }
ab::cli::add_command "push" do_push "p"
ab::cli::add_option "env" "" --env "" "Target environment"

ab::assert::suite_begin "deploy CLI"

ab::cli::parse --env prod push pkg.tar
out="$(ab::cli::run)"
ab::assert::output_contains "push passes env and artifact" "push:pkg.tar:prod" echo "${out}"

ab::cli::parse --help
ab::assert::true "help exits 0" ab::cli::run

ab::cli::parse
ab::assert::true "no subcommand prints help, rc 0" ab::cli::run

ab::assert::suite_end
ab::assert::report
```

---

## Golden rules

1. **Never register shorts `-h` or `-v`.** They are reserved for the
   built-ins and a bare `-v` will always set `version`, never your flag.
   Use `-V`, `-H`, or long-only flags (`"" --verbose`).
2. **Options consume the next token blindly.** `--env --dry-run` sets
   `env="--dry-run"`; there is no "missing value" error. Validate the value
   inside your handler.
3. **`parse` never fails.** Unknown flags are ignored and unknown leading
   tokens become positionals — if you need strict validation, check
   `get_command` and the positionals yourself after parsing.
4. **Handlers get one empty argument when no positionals exist** — write
   `"${1:-default}"`-style handlers, or guard before `run`.
5. **Call `parse` once before reading state** — every `parse` resets flags
   and options, so `parse → get_flag → parse` sequences lie to you.
6. **`run` is not re-entrant per subcommand.** It dispatches the *first*
   parsed subcommand with all positionals; nested subcommand parsing inside
   a handler means calling `ab::cli::init`-style setup fresh in that
   handler (advanced pattern — prefer flat command sets).

---

## What does NOT exist

These names appear in older examples and AI-generated snippets. They are
**not part of the framework** — calling any of them fails. The verified
replacement is in parentheses:

| Ghost | Reality |
|---|---|
| `ab::cli::name "tool"` | `ab::cli::init "tool" "1.0.0" "desc"` (single call sets name/version/description) |
| `ab::cli::version "1.0.0"` as setter | pass the version to `ab::cli::init`; `ab::cli::version` *prints* it |
| `ab::cli::description "text"` | third argument of `ab::cli::init` |
| `ab::cli::usage "STRING"` as setter | `ab::cli::usage` takes no arguments and *prints* the usage line |
| `ab::cli::flag "--verbose\|-v" "desc"` | `ab::cli::add_flag verbose -v --verbose "desc"` (name, short, long, desc — no `\|` spec strings) |
| `ab::cli::option "--out\|-o" "desc" "META"` | `ab::cli::add_option out -o --out "default" "desc"` |
| `ab::cli::arg "NAME" "desc" "required"` | `ab::cli::add_arg` is a no-op — positionals are captured automatically into `get_arg N` |
| `ab::cli::rest_args` / `ab::cli::rest_get` | all trailing positionals are already in `_AB_CLI_POSITIONAL` — read them with `ab::cli::get_arg 1`, `get_arg 2`, … |
| `ab::cli::flag_set "--verbose"` | `ab::cli::has_flag verbose` (register by **name**, query by name, no dashes) |
| `ab::cli::get "--output"` | `ab::cli::get_option output` |
| `ab::cli::get_or_default SPEC DEFAULT` | `v="$(ab::cli::get_option output)"; v="${v:-default}"` — but note `get_option` already returns the registered default |
| `ab::cli::arg_get "NAME"` | `ab::cli::get_arg 0` (positional by index, not by declared name) |
| `ab::cli::subcommand NAME DESC HANDLER` | `ab::cli::add_command NAME HANDLER DESC` |
| `ab::cli::dispatch` | `ab::cli::run` |
| `ab::cli::parse_or_exit` | does not exist — `parse` never exits; validate after parsing |
| `ab::cli::example "cmd line"` | no examples section — put usage examples in your own help text or README |

See the [accuracy audit](../accuracy-audit.md) for the methodology.

---

## See Also

- [assert module](assert.md) — test your CLI contract with the same framework
- [log module](log.md) — structured logging for your tool's output
- [for-ai-models guide](../../for-ai-models.md) — how AI models should write AstraBash CLIs
- [API Reference Index](../index.md)
