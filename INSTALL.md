# Installing AstraBash

Complete installation guide for all platforms and deployment scenarios.

---

## Requirements

| Requirement | Minimum | Recommended |
|---|---|---|
| Bash | 4.4 | 5.1+ |
| Zsh | 5.0 | 5.8+ |
| OS | Linux, macOS | Ubuntu 22.04 / macOS 13+ |
| Tools | `curl` or `git` | Both |

Check your Bash version:
```bash
bash --version
# GNU bash, version 5.2.15 ...
```

---

## Installation Methods

### Method 1 — One-Line Install (Recommended)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)
```

This installs to `~/.local/share/astrabash` and symlinks `ab` to `~/.local/bin/ab`.

### Method 2 — Clone and Install

```bash
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
bash install.sh
```

### Method 3 — From Release Archive

```bash
# Download latest release
curl -LO https://github.com/Alqudimi/AstraBash/releases/latest/download/astrabash-v2.3.0.tar.gz

# Verify checksum
curl -LO https://github.com/Alqudimi/AstraBash/releases/latest/download/astrabash-v2.3.0.sha256
sha256sum -c astrabash-v2.3.0.sha256

# Extract and install
tar -xzf astrabash-v2.3.0.tar.gz
bash astrabash-v2.3.0/install.sh
```

### Method 4 — Silent/CI Install

```bash
bash install.sh --yes
# No prompts — assumes yes to everything
```

---

## Installer Options

```
Usage: bash install.sh [OPTIONS]

Options:
  --prefix  DIR        Install to DIR (default: ~/.local/share/astrabash)
  --bin-dir DIR        Symlink 'ab' CLI to DIR (default: ~/.local/bin)
  --shell   bash|zsh   Shell RC to configure (default: auto-detect)
  --no-shell-integration   Skip editing .bashrc/.zshrc
  --no-bin             Skip symlinking the ab CLI
  --uninstall          Remove a previous installation
  --yes / -y           Non-interactive mode
  --dry-run            Print all actions without executing
  --help / -h          Show this help
```

### Examples

```bash
# Standard user install
bash install.sh

# Custom install directory
bash install.sh --prefix /opt/astrabash --bin-dir /usr/local/bin

# Install without touching shell config
bash install.sh --no-shell-integration

# System-wide install (requires sudo)
sudo bash install.sh \
  --prefix /opt/astrabash \
  --bin-dir /usr/local/bin \
  --no-shell-integration \
  --yes

# Dry run — see what would happen
bash install.sh --dry-run --yes

# Zsh users explicitly
bash install.sh --shell zsh
```

---

## What the Installer Does

The installer runs these steps in order:

1. **Pre-flight checks** — validates source tree, Bash/Zsh version compatibility
2. **Copies files** to `--prefix`:
   ```
   $PREFIX/
     astrabash.sh
     runtime/
     modules/
     plugins/
     generated/
     bin/
   ```
3. **Generates autoload map** — runs `bash bin/ab generate` for fast-boot support
4. **Symlinks CLI** — `$BIN_DIR/ab → $PREFIX/bin/ab`
5. **Shell integration** — appends to `.bashrc` or `.zshrc`:
   ```bash
   # AstraBash shell integration — added by install.sh
   export AB_ROOT_DIR="~/.local/share/astrabash"
   export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"
   export AB_PLUGINS_ENABLED="${AB_PLUGINS_ENABLED:-1}"
   if [[ -f "${AB_ROOT_DIR}/astrabash.sh" && $- == *i* ]]; then
     source "${AB_ROOT_DIR}/astrabash.sh"
   fi
   # end AstraBash
   ```
   The `$- == *i*` guard ensures AstraBash only loads in interactive shells.
6. **Verifies installation** — runs a live boot test and checks module registry

---

## Post-Install Verification

Open a new terminal, then:

```bash
# Check CLI is accessible
ab version
# → AstraBash 2.3.0

# Run health check
ab doctor
# → All checks passed

# Check module registry
ab::registry::list_modules
# → arr, assert, cli, color, crypto, docker, env, file, fmt, ...

# Count modules (expect ≥ 20)
ab::registry::list_modules | wc -w
```

---

## PATH Configuration

If `ab: command not found` after install:

```bash
# Add to your shell RC
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

Or install the CLI to a directory already in `$PATH`:

```bash
bash install.sh --bin-dir /usr/local/bin
```

---

## System-Wide Installation

For shared systems where multiple users need AstraBash:

```bash
# Install to system path
sudo bash install.sh \
  --prefix /opt/astrabash \
  --bin-dir /usr/local/bin \
  --no-shell-integration \
  --yes

# Each user then sources manually
echo 'source /opt/astrabash/astrabash.sh' >> ~/.bashrc
```

---

## Docker Installation

```dockerfile
FROM ubuntu:22.04

RUN apt-get update && apt-get install -y bash curl git

RUN git clone https://github.com/Alqudimi/AstraBash.git /opt/astrabash-src && \
    bash /opt/astrabash-src/install.sh \
      --prefix /opt/astrabash \
      --bin-dir /usr/local/bin \
      --no-shell-integration \
      --yes

ENV AB_ROOT_DIR=/opt/astrabash
ENV AB_BOOT_MODE=fast
ENV AB_PLUGINS_ENABLED=0
```

---

## Using in Scripts Without Install

You can use AstraBash directly from the source without installing:

```bash
#!/usr/bin/env bash
# Source directly from the repo
AB_ROOT_DIR="/path/to/AstraBash"
source "${AB_ROOT_DIR}/astrabash.sh"

ab::import log
ab::log::info "Running without install"
```

---

## Uninstalling

```bash
bash install.sh --uninstall

# Or with custom prefix:
bash install.sh --uninstall --prefix ~/.local/share/astrabash
```

The uninstaller removes:
- The `$BIN_DIR/ab` symlink
- The shell integration block from `.bashrc`/`.zshrc`
- The `$PREFIX` directory (asks for confirmation)

---

## Updating

```bash
# Pull latest changes
cd AstraBash  # or your clone directory
git pull

# Reinstall
bash install.sh --yes

# Regenerate autoload map
bash bin/ab generate
```

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `ab: command not found` | `~/.local/bin` not in PATH | `export PATH="$HOME/.local/bin:$PATH"` |
| `source astrabash.sh` fails silently | Zsh version < 5.0 | Upgrade Zsh: `zsh --version` |
| Module registry shows < 20 modules | Autoload map missing or stale | `AB_ROOT_DIR=$PREFIX bash $PREFIX/bin/ab generate` |
| Shell integration block appears twice | Reinstalled without uninstalling | Run `--uninstall` first, then reinstall |
| `AB_ROOT_DIR` not set in scripts | Shell integration only applies to interactive shells | Set `AB_ROOT_DIR` explicitly in scripts |
| Permission denied on `/usr/local/bin` | System dir needs sudo | Use `sudo bash install.sh --bin-dir /usr/local/bin` |

See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for the complete diagnostics guide.

---

## Platform Notes

### macOS
- Bash on macOS ships as 3.2 (system bash). Install Bash 5 via Homebrew: `brew install bash`
- Use `/usr/local/bin/bash` or `/opt/homebrew/bin/bash` in shebangs
- `sha256sum` may not be available — use `shasum -a 256` instead

### Alpine Linux / musl
- Requires `bash` package: `apk add bash`
- `mktemp` behavior may differ — test lock subsystem separately

### NixOS / Replit
- Tools installed to `~/.nix-profile/bin` — ensure this is in PATH
- Boot times are higher due to subshell spawn cost (~2.4s vs <50ms on bare metal)

---

*Next: [Getting Started Guide](GETTING_STARTED.md)*
