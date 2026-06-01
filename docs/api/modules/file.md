# file — File Operations

The `file` module provides safe, cross-platform file I/O operations with atomic writes, lock-protected access, path manipulation, and comprehensive metadata queries.

```bash
ab::import file
```

---

## Reading

### `ab::file::read PATH`

Read and print the entire file.

```bash
content="$(ab::file::read /etc/hostname)"
```

### `ab::file::read_lines PATH`

Print each line of a file (newline-terminated).

```bash
while IFS= read -r line; do
  ab::log::info "Line: ${line}"
done < <(ab::file::read_lines /etc/hosts)
```

### `ab::file::head PATH [N]`

Print first N lines (default: 10).

```bash
ab::file::head /var/log/app.log 20
```

### `ab::file::tail PATH [N]`

Print last N lines (default: 10).

```bash
ab::file::tail /var/log/app.log 50
```

### `ab::file::grep PATH PATTERN`

Print lines matching PATTERN (ERE).

```bash
ab::file::grep /var/log/syslog "ERROR|WARN"
```

---

## Writing

### `ab::file::write PATH CONTENT`

Write content to a file, creating parent directories if needed.

```bash
ab::file::write /tmp/output.txt "Hello, world!"
```

### `ab::file::append PATH CONTENT`

Append content to a file.

```bash
ab::file::append /var/log/deploy.log "[$(date)] Deploy started"
```

### `ab::file::write_atomic PATH CONTENT`

Write via a temporary file + rename — prevents partial writes.

```bash
ab::file::write_atomic /etc/myapp/config.json "${JSON_CONTENT}"
```

> **Always use `write_atomic` for config files** — a crash mid-write cannot corrupt the file.

### `ab::file::write_locked PATH CONTENT [TIMEOUT]`

Write with an AstraBash mutex — safe for concurrent writers.

```bash
ab::file::write_locked /shared/status.txt "updated" 5
```

---

## Testing

### `ab::file::exists PATH`

Exit 0 if file exists.

```bash
ab::file::exists /etc/hosts && echo "found"
```

### `ab::file::is_dir PATH`

Exit 0 if path is a directory.

```bash
ab::file::is_dir /etc && echo "is a directory"
```

### `ab::file::is_readable PATH`

Exit 0 if file is readable.

### `ab::file::is_writable PATH`

Exit 0 if file is writable.

### `ab::file::is_executable PATH`

Exit 0 if file is executable.

### `ab::file::is_empty PATH`

Exit 0 if file exists and has zero bytes.

```bash
ab::file::is_empty /tmp/results.txt && ab::log::warn "No results"
```

### `ab::file::is_newer PATH1 PATH2`

Exit 0 if PATH1 is newer (more recently modified) than PATH2.

### `ab::file::is_older PATH1 PATH2`

Exit 0 if PATH1 is older than PATH2.

---

## Metadata

### `ab::file::size PATH`

Print file size in bytes.

```bash
size="$(ab::file::size /var/log/app.log)"
ab::log::info "Log size: $(ab::format::bytes "${size}")"
```

### `ab::file::mtime PATH`

Print modification time as Unix timestamp.

```bash
mtime="$(ab::file::mtime /etc/config)"
```

### `ab::file::lines PATH`

Print the line count.

```bash
count="$(ab::file::lines data.csv)"
ab::log::info "${count} records to process"
```

### `ab::file::checksum PATH [ALGORITHM]`

Print checksum. Algorithm: `sha256` (default), `md5`, `sha1`.

```bash
checksum="$(ab::file::checksum /tmp/archive.tar.gz sha256)"
```

### `ab::file::mime PATH`

Print MIME type.

```bash
mime="$(ab::file::mime /path/to/file)"
```

---

## Path Operations

### `ab::file::basename PATH [SUFFIX]`

Print filename component.

```bash
ab::file::basename /path/to/script.sh .sh   # → "script"
ab::file::basename /path/to/data.csv        # → "data.csv"
```

### `ab::file::dirname PATH`

Print directory component.

```bash
dir="$(ab::file::dirname /path/to/script.sh)"   # → "/path/to"
```

### `ab::file::extension PATH`

Print file extension without the dot.

```bash
ab::file::extension archive.tar.gz   # → "gz"
```

### `ab::file::stem PATH`

Print filename without extension.

```bash
ab::file::stem /path/to/data.csv   # → "data"
```

### `ab::file::realpath PATH`

Resolve symlinks and return the absolute path.

```bash
real="$(ab::file::realpath ./relative/path)"
```

---

## Manipulation

### `ab::file::copy SRC DEST [--recursive]`

Copy file or directory.

```bash
ab::file::copy /etc/app/config.yml /backup/config.yml
ab::file::copy /var/www /backup/www --recursive
```

### `ab::file::move SRC DEST`

Move/rename a file.

```bash
ab::file::move /tmp/output.tmp /tmp/output.txt
```

### `ab::file::delete PATH [--recursive]`

Delete a file or directory.

```bash
ab::file::delete /tmp/output.txt
ab::file::delete /tmp/work_dir --recursive
```

### `ab::file::mkdir PATH [--parents]`

Create a directory.

```bash
ab::file::mkdir /tmp/work/subdir --parents
```

### `ab::file::touch PATH`

Create file if it doesn't exist, update mtime if it does.

```bash
ab::file::touch /tmp/flag_file
```

### `ab::file::truncate PATH`

Truncate file to zero bytes.

```bash
ab::file::truncate /var/log/debug.log
```

---

## Temp Files

### `ab::file::mktemp [SUFFIX]`

Create a temporary file and print its path.

```bash
tmpfile="$(ab::file::mktemp .json)"
# ... write to tmpfile ...
ab::file::delete "${tmpfile}"
```

### `ab::file::mktemp_dir`

Create a temporary directory and print its path.

```bash
tmpdir="$(ab::file::mktemp_dir)"
# ... work in tmpdir ...
ab::file::delete "${tmpdir}" --recursive
```

---

## Find & Glob

### `ab::file::find PATH [OPTIONS]`

Find files matching criteria.

```bash
# All .sh files modified in the last 24h
ab::file::find /etc -name "*.conf" -mtime -1

# All files larger than 100MB
ab::file::find /var -size "+100M" -type f
```

### `ab::file::glob PATTERN`

Print files matching a glob pattern.

```bash
ab::file::glob "*.log"
ab::file::glob "/etc/**/*.conf"
```

---

## Watch

### `ab::file::watch PATH CALLBACK [INTERVAL_SECS]`

Call CALLBACK when PATH is modified. Poll every INTERVAL_SECS (default: 1).

```bash
on_config_change() {
  ab::log::info "Config changed — reloading"
  reload_config
}

ab::file::watch /etc/app/config.yml on_config_change
```

---

## Full Example

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import file log format

CONFIG="/etc/myapp/settings.json"

# Validate file
ab::file::exists "${CONFIG}" || ab::log::fatal "Config not found: ${CONFIG}"
ab::file::is_readable "${CONFIG}" || ab::log::fatal "Config not readable"

size="$(ab::file::size "${CONFIG}")"
mtime="$(ab::file::mtime "${CONFIG}")"

ab::log::info "Config: ${CONFIG}"
ab::log::info "Size: $(ab::format::bytes "${size}")"

# Atomic update
NEW_CONFIG='{"version": 2, "debug": false}'
ab::file::write_atomic "${CONFIG}" "${NEW_CONFIG}"

ab::log::success "Config updated"
```

---

## See Also

- [path module](path.md) — path manipulation utilities
- [store module](../index.md#store) — persistent key-value storage
- [lock subsystem](../index.md#lock) — concurrency-safe file operations
