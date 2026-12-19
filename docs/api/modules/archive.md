# archive — Pack, List, Verify and Unpack Archives

The `archive` module builds and restores `tar`, `tar.gz`/`tgz` and `zip` archives with checksum-first safety rails: every archive created by `ab::archive::pack` gets a `sha256` sidecar written next to it, `ab::archive::unpack` verifies that sidecar (when present) and scans the member list **before** extracting a single byte, and archives whose members try to escape the destination are refused outright.

Dependency contract, stated honestly: `tar` is **required** (the manifest declares it — the module refuses to import without it). The `.zip` format needs `zip`/`unzip` only when you actually use it — all tar work never touches them. Hashing uses the first available of `sha256sum`, `shasum -a 256` or `openssl dgst -sha256 -r`, so Linux and macOS are both covered.

```bash
ab::import archive
```

---

## Quick Start

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import archive

# Pack a directory plus a loose file — members keep the paths you pass
ab::archive::pack "backups/site-2026-12-20.tgz" site ab.toml
ls backups/
# → site-2026-12-20.tgz
#   site-2026-12-20.tgz.sha256   (sidecar, sha256sum format)

# Integrity check — quiet on success (rc=0), loud WARN + rc=1 on mismatch
ab::archive::verify "backups/site-2026-12-20.tgz" && echo "verify ok"

# List members, one name per line
ab::archive::list "backups/site-2026-12-20.tgz"

# Restore into a directory (created on demand)
ab::archive::unpack "backups/site-2026-12-20.tgz" "restored"
diff -r site restored/site && echo "round trip identical"
```

Executed output of exactly this script (GNU tar 1.35, AstraBash 2.3.29):

```text
packed rc=0
site-2026-12-20.tgz
site-2026-12-20.tgz.sha256
verify ok
site/
site/index.html
site/assets/
site/assets/app.css
ab.toml
round trip identical
```

---

## `ab::archive::pack ARCHIVE SRC [SRC...]`

Builds ARCHIVE from one or more sources (files and/or directories, mixed freely) and writes the `ARCHIVE.sha256` sidecar on success.

Contract:

- The ARCHIVE extension selects the format: `.tar`, `.tar.gz`, `.tgz` or `.zip` (case-insensitive). Anything else is refused.
- Every SRC must exist — checked **before** anything is created, so a failed pack leaves no artifacts.
- Refuses to overwrite an existing ARCHIVE. This is deliberate: `zip -r` on an existing archive silently **updates** it, leaving stale entries from previous runs behind. Remove the old archive first.
- Auto-creates the parent directory of ARCHIVE.
- Members are stored with the paths **as given**. Packing an absolute path (`/home/me/site`) makes tar strip the leading `/` at creation time (its warning is visible on stderr) and the members keep the rest of that path — pack with relative paths from the parent directory when you want portable member names.
- The sidecar is a standard sha256sum-format line: `<hash>  <archive basename>`.

```bash
# sources: one directory + one file, relative (portable members)
ab::archive::pack "backups/site.tgz" site ab.toml

# same content, uncompressed tar (fast, e.g. for a pipeline's next stage)
ab::archive::pack "staging/site.tar" site

# zip — needs the zip command
ab::archive::pack "dist/site.zip" site
```

Failures (each prints one `[archive] WARN: ...` line on stderr, rc=1):

```text
[archive] WARN: pack: source not found: does-not-exist
[archive] WARN: pack: unsupported archive type (use .tar, .tar.gz, .tgz or .zip): out/site.rar
[archive] WARN: pack: target already exists (remove it first): out/site.tgz
```

---

## `ab::archive::list ARCHIVE`

Prints member names, one per line. rc=1 with a WARN for a missing/unsupported archive; the listing tool's own rc is propagated when it fails on a corrupt archive.

```bash
ab::archive::list "backups/site-2026-12-20.tgz"
```

```text
site/
site/index.html
site/assets/
site/assets/app.css
ab.toml
```

For `.zip` the listing uses `unzip -Z1`; if `unzip` is not installed you get `[archive] WARN: zip format needs the unzip command (not found)` and rc=1.

---

## `ab::archive::verify ARCHIVE`

Re-computes the sha256 of ARCHIVE and compares it against the first field of `ARCHIVE.sha256` (case-insensitive). **Quiet on success** — rc=0, nothing printed. Loud on every failure mode:

```bash
ab::archive::verify "backups/site-2026-12-20.tgz"; echo "rc=$?"    # → rc=0

# a single flipped byte is caught
cp backups/site-2026-12-20.tgz backups/corrupt.tgz
cp backups/site-2026-12-20.tgz.sha256 backups/corrupt.tgz.sha256
printf 'X' >> backups/corrupt.tgz
ab::archive::verify backups/corrupt.tgz; echo "rc=$?"
```

```text
[archive] WARN: verify: checksum mismatch for backups/corrupt.tgz
rc=1
```

A missing sidecar is a hard failure too (the message points at the fix):

```text
[archive] WARN: verify: no sidecar backups/bare.tgz.sha256 (it is written by ab::archive::pack)
```

---

## `ab::archive::unpack ARCHIVE [DEST_DIR]`

Extracts ARCHIVE into DEST_DIR (default: the current directory). Every guard runs **before** the destination directory is created — a refused archive leaves the filesystem untouched.

Guard order:

1. **Path-traversal scan** — any member whose name contains a `..` path component aborts the unpack. This check is ours, not tar's, so it works identically on old or BusyBox tars.
2. **Symlink-target scan** (tar formats) — a symlink member whose target is absolute or contains a `..` component aborts the unpack (write-through-symlink "tar slip" guard).
3. **Sidecar verification** — if `ARCHIVE.sha256` exists it must match; a mismatched archive is never extracted. No sidecar → extraction proceeds (documented and intentional: unpack must work on archives you did not pack).
4. Destination directory is created on demand, then the extractor runs (`tar -xf`/`-xzf` into `-C DEST_DIR`; `unzip -o` into `-d DEST_DIR` — existing files are overwritten, so unpack into a fresh directory when that matters).

```bash
ab::archive::unpack "backups/site-2026-12-20.tgz" "restored"
diff -r site restored/site && echo "round trip identical"
```

```text
round trip identical
```

What a tampered archive looks like at unpack time:

```text
[archive] WARN: verify: checksum mismatch for backups/corrupt.tgz
[archive] WARN: unpack: checksum verification failed against backups/corrupt.tgz.sha256
```

What a traversal attempt looks like (archive crafted to contain `../../pwned.txt`):

```text
[archive] WARN: unpack: refusing member with .. path component: ../../pwned.txt
```

—and no destination directory is created at all.

---

## Checksum Sidecar

`ab::archive::pack` writes `<ARCHIVE>.sha256` next to the archive — a standard sha256sum line, so `sha256sum -c` also accepts it when run from the archive's directory:

```bash
ab::archive::pack "backups/site.tgz" site
cat backups/site.tgz.sha256
```

```text
ddf2d2543d23c24431399723728fe6252cf36df0cb9894fcd03cb5f6fc46d204  site.tgz
```

Rules the module lives by:

- The sidecar references the archive **basename** — keep archive and sidecar in the same directory (moving them together stays valid).
- `verify` and `unpack` treat the sidecar as the source of truth when it exists; `unpack` proceeds without one.
- Deleting the sidecar is how you deliberately opt out of verification.

---

## Security Model

Three independent layers, in the order unpack applies them:

| Layer | Catches | Where it lives |
|---|---|---|
| Member-name scan | `..` path components (classic tar-slip) | this module — version independent |
| Symlink-target scan | symlink members pointing outside (absolute or `..` targets) | this module, tar formats |
| Sidecar checksum | corrupted / substituted archives | this module + any sha256 tool |

Modern GNU tar (verified with 1.35) refuses `..` members and write-through-symlink members on its own — our scans make the refusal explicit, loud and not dependent on the tar implementation on your machine. Scope honesty:

- `.zip` member names get the `..` scan, but zip symlink targets are **not** parsed (Info-ZIP only restores symlinks for archives created with `zip -y`). Treat untrusted `.zip` files as untrusted input.
- A member name like `..\evil` is a literal filename on Linux (backslash is not a separator), so it is allowed.
- Absolute-path members (`/abs/evil.txt`) are not refused: tar strips the leading `/` and extracts them **inside** the destination (verified: nothing lands outside).

---

## Error Handling

Every rejection prints exactly one `[archive] WARN: ...` line on stderr and returns 1 — no aborts under `set -e`, no silent zeros:

| Situation | rc | stderr |
|---|---|---|
| pack without ARCHIVE / SRC | 1 | `pack: ARCHIVE path required` / `pack: at least one SRC path required` |
| pack unsupported extension | 1 | `pack: unsupported archive type (...)` |
| pack missing source | 1 | `pack: source not found: <src>` |
| pack target exists | 1 | `pack: target already exists (remove it first): <archive>` |
| pack tool missing (zip / sha256) | 1 | `pack: zip format needs the zip command (not found)` etc. |
| extractor failure | 1 | `pack: archive creation failed (rc=N)` — partial archive removed |
| list/verify/unpack missing archive | 1 | `<cmd>: archive not found: <archive>` |
| verify without sidecar | 1 | `verify: no sidecar <archive>.sha256 (it is written by ab::archive::pack)` |
| verify mismatch | 1 | `verify: checksum mismatch for <archive>` |
| unpack traversal / symlink member | 1 | `unpack: refusing member with .. path component: <name>` |
| unpack sidecar mismatch | 1 | `unpack: checksum verification failed against <archive>.sha256` |

---

## Complete Example: Checksummed Backup Script

```bash
#!/usr/bin/env bash
# backup.sh — snapshot a directory with verification, refuse surprises
set -euo pipefail
cd "$(dirname "$0")"
source /path/to/astrabash.sh
ab::import archive

SRC="site"
STAMP="$(date +%Y-%m-%d)"
DEST="backups/${STAMP}.tgz"

[[ -d "${SRC}" ]] || { echo "no ${SRC} to back up" >&2; exit 1; }
[[ -e "${DEST}" ]] && { echo "today's backup already exists: ${DEST}" >&2; exit 1; }

ab::archive::pack "${DEST}" "${SRC}"
ab::archive::verify "${DEST}"           # guards against a broken disk write
echo "backup ok: ${DEST}"
```

```text
$ ./backup.sh
backup ok: backups/2026-12-20.tgz
```

Restoring a specific day is two calls, and the sidecar makes a wrong/mismatched download impossible to unpack silently:

```bash
ab::archive::unpack "backups/2026-12-20.tgz" "restore-2026-12-20"
```

---

## See Also

- [file module](file.md) — file and directory operations the archives wrap
- [crypto module](crypto.md) — general-purpose hashing beyond the sha256 sidecar
- [store module](store.md) — key/value persistence when you need state, not archives
- [Arabic twin](archive.ar.md) — الترجمة العربية الكاملة لهذه الصفحة
