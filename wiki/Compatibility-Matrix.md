# Compatibility Matrix

AstraBash compatibility across shells, operating systems, and tool versions.

---

## Shell Compatibility

| Shell | Minimum | Recommended | Status |
|---|---|---|---|
| Bash | 4.4 | 5.2+ | ✅ Fully supported |
| Zsh | 5.0 | 5.8+ | ✅ Fully supported |
| sh / dash | — | — | ❌ Not supported |
| ksh | — | — | ❌ Not tested |
| fish | — | — | ❌ Not supported |

### Bash Version Notes

| Version | Notes |
|---|---|
| 5.2+ | Full support. `${var//pat/repl}` backreference fix applied automatically |
| 5.1 | Full support. Recommended for new installations |
| 5.0 | Full support |
| 4.4 | Minimum. Some `nameref` features unavailable; compat layer handles this |
| 4.3 | Not supported — missing `mapfile -d` and some arithmetic fixes |
| < 4.3 | Not supported |

Check your version:
```bash
bash --version
# GNU bash, version 5.2.15(1)-release
```

### Zsh Version Notes

| Version | Notes |
|---|---|
| 5.8+ | Full support. Recommended |
| 5.4–5.7 | Full support |
| 5.0–5.3 | Full support with minor performance differences |
| < 5.0 | Not supported |

Check your version:
```bash
zsh --version
# zsh 5.9 (x86_64-pc-linux-gnu)
```

---

## Operating System Compatibility

| OS | Version | Status | Notes |
|---|---|---|---|
| Ubuntu | 20.04+ | ✅ Fully supported | CI-tested |
| Ubuntu | 18.04 | ✅ Supported | Bash 4.4 only |
| Debian | 11+ (bullseye) | ✅ Fully supported | |
| Debian | 10 (buster) | ✅ Supported | |
| Fedora | 36+ | ✅ Fully supported | |
| RHEL / CentOS | 8+ | ✅ Supported | |
| RHEL | 7 | ⚠️ Partial | Bash 4.2 — upgrade needed |
| Arch Linux | Rolling | ✅ Fully supported | |
| Alpine Linux | 3.14+ | ✅ Supported | Install bash first |
| NixOS | Any | ✅ Fully supported | Replit environment |
| macOS | 13+ (Ventura) | ✅ Fully supported | Use Homebrew bash |
| macOS | 12 (Monterey) | ✅ Supported | |
| macOS | 11 (Big Sur) | ✅ Supported | Default bash is 3.2! Install brew bash |
| macOS | < 11 | ⚠️ Unsupported | Too old |
| Windows (WSL2) | Ubuntu 20.04+ | ✅ Fully supported | |
| Windows (WSL1) | Any | ⚠️ Partial | `mkdir` atomicity differs |
| Windows (Git Bash) | Any | ⚠️ Partial | Not tested |
| FreeBSD | 12+ | ⚠️ Partial | Install bash via pkg |

### macOS Special Notes

macOS ships with Bash 3.2 (which is not supported). You must install Bash 5+ via Homebrew:

```bash
brew install bash
# Add to /etc/shells and set as default:
echo "$(brew --prefix)/bin/bash" | sudo tee -a /etc/shells
chsh -s "$(brew --prefix)/bin/bash"
```

Or use Zsh (default on macOS Catalina+) — AstraBash supports Zsh fully.

### Alpine Linux Notes

Alpine uses `busybox sh` by default. Install bash:

```bash
apk add bash
```

### Windows (WSL2) Notes

WSL2 is fully supported. WSL1 has limitations with atomic `mkdir` — if you use the lock subsystem on WSL1, test carefully.

---

## Tool Dependencies

### Core (Always Available)

AstraBash requires only:
- `bash` 4.4+ or `zsh` 5.0+
- `mkdir`, `rm`, `cat`, `printf` — POSIX utilities (always available)
- `/dev/urandom` — entropy source (always available on Linux/macOS)

No other external tools are required for core functionality.

### Optional (Auto-detected)

Modules degrade gracefully when optional tools are absent:

| Tool | Module | Without It |
|---|---|---|
| `jq` | `json` | Falls back to pure-shell JSON |
| `curl` | `http` | Falls back to `wget` |
| `wget` | `http` | Falls back to `curl` |
| `sha256sum` / `shasum` | `crypto` | Falls back to `cksum` or `md5sum` |
| `notify-send` | `notify` | Falls back to `osascript` (macOS), `kdialog`, or no-op |
| `pbcopy/pbpaste` | `clipboard` | Falls back to `xclip`, `xsel`, `wl-copy`, or `clip.exe` |
| `uuidgen` | `uuid` | Falls back to `/dev/urandom` |
| `shellcheck` | dev tools | Not needed at runtime |
| `shfmt` | dev tools | Not needed at runtime |

### Checking Capabilities at Runtime

```bash
source astrabash.sh

# Check what was detected
echo "JSON backend: ${AB_CAP_JSON}"     # jq or shell
echo "HTTP backend: ${AB_CAP_HTTP}"     # curl, wget, or none
echo "Hash backend: ${AB_CAP_HASH}"     # sha256sum, shasum, or none
echo "Notify backend: ${AB_CAP_NOTIFY}" # notify-send, osascript, etc.

# Or use capability API
ab::capability::require json || ab::log::warn "jq not installed"
ab::capability::has http    && ab::log::info "HTTP available: ${AB_CAP_HTTP}"
```

---

## AstraBash Feature Availability by Shell

| Feature | Bash 4.4 | Bash 5+ | Zsh 5+ |
|---|---|---|---|
| Associative arrays | ✅ | ✅ | ✅ (via compat) |
| `declare -n` (nameref) | ✅ | ✅ | ⚠️ (compat workaround) |
| `${var^^}` uppercase | ✅ | ✅ | ✅ (via compat) |
| `${var,,}` lowercase | ✅ | ✅ | ✅ (via compat) |
| `EPOCHREALTIME` | ✅ 5.0+ | ✅ | ✅ 5.4+ |
| Process substitution `<()` | ✅ | ✅ | ✅ |
| `mapfile`/`readarray` | ✅ | ✅ | ✅ (via compat) |
| `local -n` (local nameref) | ✅ 4.3+ | ✅ | ⚠️ |
| `command_not_found_handle` | ✅ | ✅ | ✅ (`command_not_found_handler`) |
| `{1..N}` brace expansion | ✅ | ✅ | ✅ |
| `(())` arithmetic | ✅ | ✅ | ✅ |

---

## CI/CD Platform Compatibility

| Platform | Status | Notes |
|---|---|---|
| GitHub Actions | ✅ Fully supported | `ubuntu-latest`, `macos-latest` |
| GitLab CI | ✅ Fully supported | |
| CircleCI | ✅ Fully supported | |
| Jenkins | ✅ Fully supported | |
| Travis CI | ✅ Supported | |
| Bitbucket Pipelines | ✅ Supported | |
| Azure DevOps | ✅ Supported | |
| Drone CI | ✅ Supported | |
| AWS CodeBuild | ✅ Supported | |
| Google Cloud Build | ✅ Supported | |

### GitHub Actions Example

```yaml
- name: Setup AstraBash
  run: bash install.sh --yes

- name: Run with AstraBash
  run: |
    source ~/.local/share/astrabash/astrabash.sh
    ab::import log str
    ab::log::info "Running in CI: ${{ github.run_id }}"
```

---

## Container Compatibility

| Container Image | Status | Notes |
|---|---|---|
| `ubuntu:22.04` | ✅ | Recommended |
| `ubuntu:20.04` | ✅ | |
| `debian:bullseye` | ✅ | |
| `alpine:3.18` | ✅ | `apk add bash` required |
| `fedora:38` | ✅ | |
| `centos:stream9` | ✅ | |
| `amazonlinux:2023` | ✅ | |
| `node:lts` | ✅ | |
| `python:3.11` | ✅ | |
| `golang:1.21` | ✅ | |

---

## Reporting Compatibility Issues

Found a platform or shell version that doesn't work?

1. Check [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues) — it may already be known
2. Run the test suite: `make test`
3. Run health check: `make test-health`
4. Open an issue with: OS, shell version, `AB_BOOT_MODE`, failing test output

Use the bug report template and include `bash version` + `uname -a` output.
