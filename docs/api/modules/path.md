# path — Path Manipulation

The `path` module provides cross-platform path manipulation, joining, normalization, and resolution utilities.

```bash
ab::import path
```

---

## Components

### `ab::path::basename PATH [SUFFIX]`

Print the filename component.

```bash
ab::path::basename /home/user/docs/report.pdf        # → report.pdf
ab::path::basename /home/user/docs/report.pdf .pdf   # → report
```

### `ab::path::dirname PATH`

Print the directory component.

```bash
ab::path::dirname /home/user/docs/report.pdf   # → /home/user/docs
ab::path::dirname /home/user/                  # → /home/user
```

### `ab::path::extension PATH`

Print file extension (without dot).

```bash
ab::path::extension /path/to/archive.tar.gz   # → gz
ab::path::extension /path/to/file.sh          # → sh
ab::path::extension /path/to/noext            # → (empty)
```

### `ab::path::stem PATH`

Print filename without extension.

```bash
ab::path::stem /path/to/report.pdf   # → report
ab::path::stem /path/to/data.csv     # → data
```

### `ab::path::parts PATH`

Print each path component on a separate line.

```bash
ab::path::parts /home/user/docs/file.txt
# → home
#   user
#   docs
#   file.txt
```

---

## Joining & Normalization

### `ab::path::join COMPONENT [COMPONENT...]`

Join path components safely (handles redundant slashes, `.`, `..`).

```bash
ab::path::join /home/user docs report.pdf   # → /home/user/docs/report.pdf
ab::path::join /var/log/  ../run            # → /var/run
ab::path::join "" "relative" "path"         # → relative/path
```

### `ab::path::normalize PATH`

Normalize: collapse `//`, resolve `.` and `..`.

```bash
ab::path::normalize /home/user/../user/./docs   # → /home/user/docs
ab::path::normalize //etc//nginx//              # → /etc/nginx
```

### `ab::path::absolute PATH [BASE]`

Return absolute path. Uses BASE (default: `$PWD`) for relative paths.

```bash
ab::path::absolute ./scripts/deploy.sh         # → /current/dir/scripts/deploy.sh
ab::path::absolute ../lib /home/user/project   # → /home/user/lib
```

### `ab::path::relative PATH BASE`

Return PATH relative to BASE.

```bash
ab::path::relative /home/user/docs/file.txt /home/user   # → docs/file.txt
ab::path::relative /etc/nginx /var/www                    # → ../../etc/nginx
```

### `ab::path::realpath PATH`

Resolve all symlinks and return the canonical absolute path.

```bash
ab::path::realpath /usr/bin/python   # → /usr/bin/python3.11 (follows symlinks)
```

---

## Testing

### `ab::path::is_absolute PATH`

Exit 0 if path starts with `/`.

```bash
ab::path::is_absolute "/etc/nginx"    # → exit 0
ab::path::is_absolute "relative/path" # → exit 1
```

### `ab::path::is_relative PATH`

Exit 0 if path does NOT start with `/`.

### `ab::path::exists PATH`

Exit 0 if path exists (file or directory).

```bash
ab::path::exists /etc/hosts && echo "file found"
```

### `ab::path::is_file PATH`

Exit 0 if path exists and is a regular file.

### `ab::path::is_dir PATH`

Exit 0 if path exists and is a directory.

### `ab::path::is_symlink PATH`

Exit 0 if path is a symbolic link.

### `ab::path::is_same PATH1 PATH2`

Exit 0 if both paths resolve to the same file (even via symlinks).

```bash
ab::path::is_same /usr/bin/python /usr/bin/python3
```

---

## Path Manipulation

### `ab::path::with_extension PATH EXT`

Change the file extension.

```bash
ab::path::with_extension /path/to/data.csv  ".json"   # → /path/to/data.json
ab::path::with_extension /path/to/file.sh   ""        # → /path/to/file
```

### `ab::path::without_extension PATH`

Remove the extension.

```bash
ab::path::without_extension /path/to/archive.tar.gz   # → /path/to/archive.tar
```

### `ab::path::sibling PATH NAME`

Get a sibling path (same directory, different name).

```bash
ab::path::sibling /etc/nginx/nginx.conf  "sites-enabled"
# → /etc/nginx/sites-enabled
```

### `ab::path::parent PATH [N]`

Get the Nth parent directory.

```bash
ab::path::parent /home/user/docs/file.txt      # → /home/user/docs
ab::path::parent /home/user/docs/file.txt 2    # → /home/user
ab::path::parent /home/user/docs/file.txt 3    # → /home
```

---

## Temp Paths

### `ab::path::temp_file [PREFIX] [SUFFIX]`

Generate a unique temp file path in the system temp directory.

```bash
TMPFILE="$(ab::path::temp_file "myapp" ".json")"
```

### `ab::path::temp_dir [PREFIX]`

Generate a unique temp directory path.

```bash
TMPDIR="$(ab::path::temp_dir "workdir")"
mkdir -p "${TMPDIR}"
```

---

## Glob & Find

### `ab::path::glob PATTERN`

Expand a glob pattern to matching paths (one per line).

```bash
ab::path::glob "*.sh"
ab::path::glob "/etc/**/*.conf"
```

### `ab::path::find_up FILENAME [START_DIR]`

Walk up directory tree to find a file.

```bash
# Find the nearest package.json going up from current dir
PKG="$(ab::path::find_up package.json)"
CONFIG="$(ab::path::find_up ".astrabash.conf" "${HOME}")"
```

---

## PATH Entries

### `ab::path::path_dirs`

Print each directory in `$PATH` (one per line).

```bash
ab::path::path_dirs
```

### `ab::path::path_has DIR`

Exit 0 if directory is in `$PATH`.

```bash
ab::path::path_has "$HOME/.local/bin" || \
  export PATH="$HOME/.local/bin:$PATH"
```

### `ab::path::path_prepend DIR`

Add directory to the beginning of PATH.

```bash
ab::path::path_prepend "$HOME/.local/bin"
```

### `ab::path::path_append DIR`

Add directory to the end of PATH.

---

## Production Example: Build Tool

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import path log file

# Find project root (walk up to find Makefile)
PROJECT_ROOT="$(ab::path::find_up Makefile)"
ab::log::info "Project root: ${PROJECT_ROOT}"

SOURCE_DIR="$(ab::path::join "${PROJECT_ROOT}" src)"
BUILD_DIR="$(ab::path::join "${PROJECT_ROOT}" build)"
DIST_DIR="$(ab::path::join "${PROJECT_ROOT}" dist)"

# Process all .sh files
while IFS= read -r source_file; do
  rel="$(ab::path::relative "${source_file}" "${SOURCE_DIR}")"
  dest="$(ab::path::join "${BUILD_DIR}" "${rel}")"
  dest_dir="$(ab::path::dirname "${dest}")"

  ab::file::mkdir "${dest_dir}" --parents
  ab::file::copy "${source_file}" "${dest}"

  ab::log::info "Built: ${rel}"
done < <(ab::path::glob "${SOURCE_DIR}/**/*.sh")

ab::log::success "Build complete → ${BUILD_DIR}"
```

---

## See Also

- [file module](file.md) — file I/O operations
- [sys module](sys.md) — `script_dir`, `script_path`
