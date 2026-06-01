# cli — CLI Argument Parser

The `cli` module provides a declarative command-line argument parser with subcommands, flags, options, and automatic `--help` generation.

```bash
ab::import cli
```

---

## Overview

```bash
source astrabash.sh
ab::import cli

# Define your CLI
ab::cli::name "mytool"
ab::cli::version "1.0.0"
ab::cli::description "A tool that does useful things"

ab::cli::flag   "--verbose|-v" "Enable verbose output"
ab::cli::option "--output|-o"  "Output file path"     "FILE"
ab::cli::arg    "INPUT_FILE"   "Path to input file"

# Parse
ab::cli::parse "$@"

# Use results
if ab::cli::flag_set "--verbose"; then
  AB_LOG_LEVEL=debug
fi

OUTPUT="$(ab::cli::get "--output")"
INPUT="$(ab::cli::arg_get "INPUT_FILE")"
```

---

## Setup Functions

### `ab::cli::name NAME`

Set the program name (shown in help).

```bash
ab::cli::name "deploy"
```

### `ab::cli::version VERSION`

Set the version string.

```bash
ab::cli::version "2.1.0"
```

### `ab::cli::description TEXT`

Set the program description for help output.

```bash
ab::cli::description "Deploys applications to production environments"
```

### `ab::cli::usage USAGE_STRING`

Override the default usage line.

```bash
ab::cli::usage "[OPTIONS] <environment> [<service>...]"
```

---

## Defining Arguments

### `ab::cli::flag SPEC DESCRIPTION`

Define a boolean flag. `SPEC` may include long and short form separated by `|`.

```bash
ab::cli::flag "--verbose|-v"  "Enable verbose output"
ab::cli::flag "--dry-run"     "Show what would happen without executing"
ab::cli::flag "--force|-f"    "Skip confirmation prompts"
```

### `ab::cli::option SPEC DESCRIPTION [METAVAR]`

Define an option that takes a value.

```bash
ab::cli::option "--output|-o"     "Output file"       "FILE"
ab::cli::option "--timeout|-t"    "Timeout in seconds" "SECS"
ab::cli::option "--config|-c"     "Config file path"   "PATH"
```

### `ab::cli::arg NAME DESCRIPTION [REQUIRED]`

Define a positional argument.

```bash
ab::cli::arg "ENVIRONMENT" "Target environment (dev/staging/prod)" "required"
ab::cli::arg "SERVICE"     "Service name (optional)"
```

### `ab::cli::rest_args NAME DESCRIPTION`

Capture remaining positional arguments as an array.

```bash
ab::cli::rest_args "FILES" "Input files to process"
```

---

## Subcommands

### `ab::cli::subcommand NAME DESCRIPTION HANDLER_FUNCTION`

Define a subcommand.

```bash
# Handler functions
cmd_deploy() {
  ab::cli::name "deploy"
  ab::cli::option "--env" "Target environment" "ENV"
  ab::cli::parse "$@"
  ENV="$(ab::cli::get "--env")"
  ab::log::info "Deploying to ${ENV}..."
}

cmd_status() {
  ab::cli::parse "$@"
  ab::log::info "Checking status..."
}

# Register subcommands
ab::cli::subcommand "deploy" "Deploy to an environment" cmd_deploy
ab::cli::subcommand "status" "Check deployment status"  cmd_status

# Dispatch
ab::cli::parse "$@"
ab::cli::dispatch
```

---

## Parsing

### `ab::cli::parse [ARGS...]`

Parse the provided arguments. Call with `"$@"` in scripts.

```bash
ab::cli::parse "$@"
```

On parse error, prints a human-readable message and exits with code 2.

### `ab::cli::parse_or_exit [ARGS...]`

Like `parse` but exits with usage on any parse error.

---

## Accessing Parsed Values

### `ab::cli::flag_set SPEC`

Exit 0 if the flag was provided.

```bash
ab::cli::flag_set "--verbose" && AB_LOG_LEVEL=debug
ab::cli::flag_set "--dry-run" && DRY_RUN=1
```

### `ab::cli::get SPEC`

Print the value of a parsed option. Empty string if not provided.

```bash
OUTPUT="$(ab::cli::get "--output")"
TIMEOUT="$(ab::cli::get "--timeout")"
TIMEOUT="${TIMEOUT:-30}"   # apply default
```

### `ab::cli::get_or_default SPEC DEFAULT`

Print the value of an option, or DEFAULT if not provided.

```bash
TIMEOUT="$(ab::cli::get_or_default "--timeout" "30")"
```

### `ab::cli::arg_get NAME`

Get the value of a positional argument.

```bash
ENV="$(ab::cli::arg_get "ENVIRONMENT")"
```

### `ab::cli::rest_get NAME`

Get all values for a rest-args definition (newline-separated).

```bash
while IFS= read -r file; do
  process_file "${file}"
done < <(ab::cli::rest_get "FILES")
```

---

## Help Generation

### `ab::cli::help`

Print the auto-generated help text and exit 0.

**Example output:**

```
deploy v2.1.0 — Deploys applications to production environments

Usage: deploy [OPTIONS] <ENVIRONMENT> [<SERVICE>]

Options:
  -v, --verbose        Enable verbose output
  -f, --force          Skip confirmation prompts
  -o, --output FILE    Output file
  -t, --timeout SECS   Timeout in seconds  [default: 30]
      --help           Show this help
      --version        Show version

Arguments:
  ENVIRONMENT   Target environment (dev/staging/prod)  [required]
  SERVICE       Service name (optional)

Examples:
  deploy --verbose production api
  deploy --dry-run staging
```

### `ab::cli::example USAGE_EXAMPLE`

Add an example to the help output.

```bash
ab::cli::example "deploy --verbose production api"
ab::cli::example "deploy --dry-run staging"
```

---

## Complete Example

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import cli log

ab::cli::name        "backup"
ab::cli::version     "1.0.0"
ab::cli::description "Create and manage backups"

ab::cli::flag   "--verbose|-v"    "Verbose output"
ab::cli::flag   "--compress|-z"   "Compress with gzip"
ab::cli::option "--output|-o"     "Output directory"  "DIR"
ab::cli::option "--max-age|-m"    "Delete backups older than N days" "DAYS"
ab::cli::arg    "SOURCE"          "Directory to backup" "required"

ab::cli::example "backup /var/www --output /backups --compress"
ab::cli::example "backup /data --max-age 30"

ab::cli::parse "$@"

SOURCE="$(ab::cli::arg_get "SOURCE")"
OUTPUT="$(ab::cli::get_or_default "--output" "/tmp/backups")"
COMPRESS="$(ab::cli::flag_set "--compress" && echo "1" || echo "0")"

ab::cli::flag_set "--verbose" && ab::log::set_level debug

ab::log::info "Backing up ${SOURCE} → ${OUTPUT}"

if [[ "${COMPRESS}" == "1" ]]; then
  tar -czf "${OUTPUT}/backup-$(date +%Y%m%d).tar.gz" "${SOURCE}"
else
  cp -r "${SOURCE}" "${OUTPUT}/backup-$(date +%Y%m%d)"
fi

ab::log::success "Backup complete"
```

---

## See Also

- [API Reference Index](../index.md)
- [Cookbook: CLI Tools](../../docs/examples/cli-tools.md)
