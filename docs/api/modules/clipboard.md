# clipboard — Cross-Platform Clipboard

The `clipboard` module provides clipboard read/write operations with automatic backend selection across Linux, macOS, and Windows (WSL).

```bash
ab::import clipboard
```

**Backend selection (auto-detected):**
1. `pbcopy`/`pbpaste` (macOS native)
2. `wl-copy`/`wl-paste` (Wayland/Linux)
3. `xclip` (X11/Linux)
4. `xsel` (X11/Linux alternative)
5. `clip.exe` / `powershell` (Windows/WSL)

---

## Writing

### `ab::clipboard::copy TEXT`

Copy TEXT to the clipboard.

```bash
ab::clipboard::copy "Hello, World!"
ab::clipboard::copy "$(cat /etc/hosts)"
```

### `ab::clipboard::copy_file FILE`

Copy the contents of FILE to the clipboard.

```bash
ab::clipboard::copy_file "output.json"
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
```

### `ab::clipboard::copy_stdin`

Copy from stdin.

```bash
ab::format::json_str "complex value" | ab::clipboard::copy_stdin
echo "text" | ab::clipboard::copy_stdin
```

---

## Reading

### `ab::clipboard::paste`

Print clipboard contents to stdout.

```bash
CONTENT="$(ab::clipboard::paste)"
ab::log::info "Clipboard: ${CONTENT}"
```

### `ab::clipboard::paste_file FILE`

Write clipboard contents to FILE.

```bash
ab::clipboard::paste_file /tmp/clipboard.txt
```

---

## Management

### `ab::clipboard::clear`

Clear the clipboard (set to empty string).

```bash
ab::clipboard::clear
```

### `ab::clipboard::available`

Exit 0 if a clipboard backend is available.

```bash
ab::clipboard::available || ab::log::warn "No clipboard backend found"
```

### `ab::clipboard::backend`

Print the detected backend name.

```bash
ab::log::info "Clipboard: $(ab::clipboard::backend)"
# → pbcopy, wl-copy, xclip, xsel, clip.exe, or none
```

---

## Common Patterns

### Copy Command Output to Clipboard

```bash
# Copy IP address to clipboard
hostname -I | tr -d ' ' | ab::clipboard::copy_stdin
ab::log::success "IP address copied to clipboard"

# Copy SSH public key
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
ab::log::success "SSH public key copied to clipboard"

# Copy last git commit hash
ab::clipboard::copy "$(git rev-parse HEAD)"
ab::log::success "Git SHA copied to clipboard"
```

### Clipboard in Scripts

```bash
# Generate and copy a password
PASS="$(openssl rand -base64 16)"
ab::clipboard::copy "${PASS}"
ab::log::success "Password generated and copied (not shown)"

# Or show and copy
TOKEN="$(generate_api_token)"
ab::log::info "Token: ${TOKEN}"
ab::clipboard::copy "${TOKEN}"
ab::log::info "Token also copied to clipboard"
```

---

## See Also

- [notify module](notify.md) — desktop notifications
- [str module](str.md) — string manipulation before copying
