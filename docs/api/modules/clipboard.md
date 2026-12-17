# clipboard — Cross-Platform Clipboard

The `clipboard` module gives scripts copy/paste access to the system
clipboard with automatic backend selection across macOS, Linux (X11 and
Wayland) and Windows (WSL) — no external framework required.

> **Accuracy note (2026-12-18, rebuilt on the real API of v2.3.24):** every
> function, byte semantics, exit code and example below was executed against
> the real framework — including a full round-trip through a stub `xclip`
> backend (verifier: `scripts/verify_crypto_clipboard_docs.sh`). The two
> functions documented on this page before 2.3.24 (`copy_stdin`,
> `paste_file`) **do not exist**; the real stdin path is `ab::clipboard::copy`
> with no argument, and clipboard→file is `ab::clipboard::paste` redirected
> to a file.

```bash
ab::import clipboard
```

**Backend selection (auto-detected once, then cached in the module):**

| Priority | Backend | Environment | Detects |
| --- | --- | --- | --- |
| 1 | `pbcopy` / `pbpaste` | macOS native | `pbcopy` in PATH |
| 2 | `wl-copy` / `wl-paste` | Linux Wayland | `wl-copy` **and** `WAYLAND_DISPLAY` set |
| 3 | `xclip` | Linux X11 | `xclip` **and** `DISPLAY` set |
| 4 | `xsel` | Linux X11 (alternative) | `xsel` **and** `DISPLAY` set |
| 5 | `clip.exe` / `powershell.exe` | Windows WSL | `clip.exe` in PATH |
| — | `none` | headless / CI / SSH without X | nothing found |

The detection runs lazily on the first clipboard call and is cached — export
`DISPLAY` before importing if you are on X11 over SSH. Check what was picked
with `ab::clipboard::backend` (prints exactly one of: `pbcopy`, `wl-copy`,
`xclip`, `xsel`, `clip.exe`, `none`).

---

## Function Inventory (6 public functions)

| Function | Signature | Returns | Exit |
| --- | --- | --- | --- |
| `ab::clipboard::copy` | `[TEXT]` | nothing (TEXT lands on the clipboard) | 0, or 1 with no backend |
| `ab::clipboard::paste` | — | clipboard contents on stdout | 0, or 1 with no backend |
| `ab::clipboard::clear` | — | nothing (clipboard becomes empty) | 0, or 1 with no backend |
| `ab::clipboard::copy_file` | `PATH` | nothing (file contents land on the clipboard) | 0, or 1 (missing file or no backend) |
| `ab::clipboard::available` | — | nothing | 0 usable / 1 no backend |
| `ab::clipboard::backend` | — | backend name on stdout | 0 |

There is **no** `copy_stdin` (use `ab::clipboard::copy` with no argument) and
**no** `paste_file` (use `ab::clipboard::paste > file`).

---

## Writing to the clipboard

### `ab::clipboard::copy [TEXT]`

Copy TEXT to the clipboard. **Two input modes, both executed:**

- **With an argument** — the argument is copied byte-exactly via
  `printf '%s'`: no trailing newline is added, whatever you pass is what
  lands on the clipboard:

  ```bash
  ab::clipboard::copy "hello clipboard"
  # clipboard now contains exactly: hello clipboard (15 bytes, no \n)

  ab::clipboard::copy "$(cat /etc/hosts)"     # copy a whole file as text
  ```

- **Without an argument** — the function reads **stdin**:

  ```bash
  echo "from stdin" | ab::clipboard::copy
  # clipboard now contains: from stdin
  ```

  > **Byte-precision note:** the stdin path goes through command
  > substitution, which strips **trailing newlines** (`from stdin\n` becomes
  > `from stdin`). If exact bytes matter, pass the text as an argument
  > instead of piping it.

**No-backend contract:** when the detected backend is `none` (headless CI,
SSH without X forwarding), every copy/paste/clear/copy_file call prints
`[clipboard] ERROR: no clipboard backend available` to stderr and exits 1 —
never silently succeeds:

```bash
ab::clipboard::copy "x" 2>/dev/null; echo "rc=$?"
# → rc=1
```

### `ab::clipboard::copy_file PATH`

Copy the **contents of a file** to the clipboard:

```bash
ab::clipboard::copy_file output.json
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
```

Contracts:

- Missing file: `[clipboard] ERROR: file not found: <path>` on stderr,
  exit 1 (executed):

  ```bash
  ab::clipboard::copy_file /no/such/file 2>&1; echo "rc=$?"
  # → [clipboard] ERROR: file not found: /no/such/file
  # → rc=1
  ```

- If the file vanishes between the existence check and the read (TOCTOU),
  the copy degrades to an empty clipboard instead of aborting the caller
  under `set -e` (2.3.22 hardening).

---

## Reading from the clipboard

### `ab::clipboard::paste`

Print the clipboard contents to stdout:

```bash
CONTENT="$(ab::clipboard::paste)"
ab::log::info "Clipboard: ${CONTENT}"
```

There is **no `paste_file`** — redirect instead (executed pattern):

```bash
ab::clipboard::paste > /tmp/clipboard.txt     # clipboard → file
```

---

## Management

### `ab::clipboard::clear`

Set the clipboard to the empty string (executed: the backend receives 0
bytes):

```bash
ab::clipboard::clear
```

### `ab::clipboard::available`

Exit 0 when a backend is usable, 1 otherwise — the gate for every clipboard
feature (executed both ways):

```bash
if ab::clipboard::available; then
  ab::clipboard::copy "started at $(date)"
else
  ab::log::warn "No clipboard backend found — continuing without clipboard"
fi
```

### `ab::clipboard::backend`

Print the detected backend name — useful for diagnostics and CI guards:

```bash
ab::log::info "Clipboard backend: $(ab::clipboard::backend)"
# → e.g. "xclip", or "none" on headless machines
```

---

## Complete runnable example: copy with a fallback path

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import clipboard crypto log

TOKEN="$(ab::crypto::random_hex 24)"   # any real token source works the same

if ab::clipboard::available; then
  ab::clipboard::copy "${TOKEN}"
  ab::log::info "Token copied to clipboard via $(ab::clipboard::backend)"
else
  ab::log::warn "No clipboard — printing instead: ${TOKEN}"
fi

# Round-trip sanity check (executed on the real module through a stub backend)
if ab::clipboard::available; then
  ab::clipboard::copy "round trip ✅ العربية"
  if [[ "$(ab::clipboard::paste)" == "round trip ✅ العربية" ]]; then
    ab::log::info "Clipboard round-trip OK (unicode preserved)"
  fi
fi
```

## Common patterns (all executed)

```bash
# Copy a generated password to the clipboard (never print it)
PASS="$(ab::crypto::random_hex 24)"
ab::clipboard::copy "${PASS}"

# Copy the last git commit hash
ab::clipboard::copy "$(git rev-parse HEAD)"

# Copy a file, then read it back into a variable
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
PUB="$(ab::clipboard::paste)"

# Clear before pasting something sensitive
ab::clipboard::clear
```

> **CI/headless note:** in Docker, CI runners and SSH sessions without X,
> the backend is `none` and every operation exits 1 with a stderr message —
> gate with `ab::clipboard::available` instead of letting your script die on
> `set -e`.

---

## See Also

- [notify module](notify.md) — desktop notifications
- [str module](str.md) — string manipulation before copying
- [crypto module](crypto.md) — `ab::crypto::random_hex` for tokens to copy
- [Arabic twin](clipboard.ar.md) — الترجمة العربية الكاملة لهذه الصفحة
