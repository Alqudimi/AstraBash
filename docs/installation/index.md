# Installation

Complete guide to installing AstraBash on any supported system.

---

## System Requirements

| Component | Minimum Version | Notes |
|---|---|---|
| Bash | 4.4 | 5.x recommended |
| Zsh | 5.0 | 5.8+ recommended |
| git | Any | For source installation |
| curl | Any | For archive installation |
| shellcheck | 0.8+ | **Development only** — not required for runtime |
| shfmt | 3.7+ | **Development only** |

---

## Method 1: Install from Source (Recommended)

```bash
# Clone the repository
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash

# Run the installer (interactive)
bash install.sh

# Or non-interactive
bash install.sh \
  --prefix ~/.local/share/astrabash \
  --bin-dir ~/.local/bin \
  --yes

# Reload your shell
source ~/.bashrc   # Bash
source ~/.zshrc    # Zsh
```

## Method 2: Install from Release Archive

```bash
VERSION="2.3.0"

# Download
curl -L \
  "https://github.com/Alqudimi/AstraBash/releases/download/v${VERSION}/astrabash-v${VERSION}.tar.gz" \
  -o /tmp/astrabash.tar.gz

# Verify integrity
curl -L \
  "https://github.com/Alqudimi/AstraBash/releases/download/v${VERSION}/astrabash-v${VERSION}.sha256" \
  -o /tmp/astrabash.sha256
sha256sum -c /tmp/astrabash.sha256

# Extract and install
mkdir -p /tmp/astrabash-extract
tar -xzf /tmp/astrabash.tar.gz -C /tmp/astrabash-extract --strip-components=1
bash /tmp/astrabash-extract/install.sh --yes
```

## Method 3: Manual (No Installer)

```bash
git clone https://github.com/Alqudimi/AstraBash.git ~/.local/share/astrabash
bash ~/.local/share/astrabash/bin/ab generate
ln -s ~/.local/share/astrabash/bin/ab ~/.local/bin/ab

# Add to ~/.bashrc or ~/.zshrc:
export AB_ROOT_DIR="${HOME}/.local/share/astrabash"
export AB_BOOT_MODE="fast"
source "${AB_ROOT_DIR}/astrabash.sh"
```

## Method 4: System-Wide Installation

```bash
sudo bash install.sh \
  --prefix /opt/astrabash \
  --bin-dir /usr/local/bin \
  --yes

# Add to /etc/bash.bashrc or /etc/zshrc:
export AB_ROOT_DIR="/opt/astrabash"
export AB_BOOT_MODE="fast"
source "${AB_ROOT_DIR}/astrabash.sh"
```

---

## Installer Options

```
--prefix PATH           Installation root (default: ~/.local/share/astrabash)
--bin-dir PATH          Where to install the `ab` CLI (default: ~/.local/bin)
--no-shell-integration  Don't modify .bashrc/.zshrc
--yes                   Non-interactive — accept all defaults
--dry-run               Show what would be done, don't do it
--uninstall             Remove AstraBash from the system
```

---

## What Gets Installed

```
PREFIX/                           ← AB_ROOT_DIR
  astrabash.sh                    ← main entry point
  runtime/                        ← 14 runtime subsystems
  modules/                        ← 29+ standard library modules
  plugins/                        ← plugin directory
  generated/                      ← autoload.map, manifests.cache
  bin/ab                          ← CLI toolchain
  install.sh                      ← installer (for updates/uninstall)
  CHANGELOG.md                    ← version history

BIN_DIR/
  ab                              ← symlink to PREFIX/bin/ab
```

---

## Verifying the Installation

```bash
# Version check
ab version
# → AstraBash v2.3.0

# Health check
ab doctor

# Module registry
ab::registry::list_modules | wc -w
# → 29 (or more)

# Full test suite (optional — takes ~2 minutes)
cd ~/.local/share/astrabash
make test
```

---

## Updating

```bash
cd ~/.local/share/astrabash
git pull origin main
bash bin/ab generate    # rebuild autoload map after any module changes
```

---

## Uninstalling

```bash
bash ~/.local/share/astrabash/install.sh --uninstall
```

This removes:
- The installation directory (`PREFIX/`)
- The `ab` binary from `BIN_DIR`
- The shell integration block from `~/.bashrc` and `~/.zshrc`

---

## Platform-Specific Notes

### macOS

Bash is shipped at version 3.2 on macOS (due to GPL v3). Install Bash 5.x:

```bash
brew install bash
# Set as your default shell (optional):
echo "$(brew --prefix)/bin/bash" | sudo tee -a /etc/shells
chsh -s "$(brew --prefix)/bin/bash"
```

AstraBash also works with Zsh (the macOS default since Catalina) without changes.

### Alpine Linux / musl

Alpine may need:
```bash
apk add bash git curl
```

### Docker

```dockerfile
FROM ubuntu:22.04
RUN apt-get update && apt-get install -y bash git curl
RUN git clone https://github.com/Alqudimi/AstraBash.git /opt/astrabash && \
    bash /opt/astrabash/install.sh \
      --prefix /opt/astrabash \
      --bin-dir /usr/local/bin \
      --no-shell-integration \
      --yes && \
    bash /opt/astrabash/bin/ab generate
ENV AB_ROOT_DIR=/opt/astrabash AB_BOOT_MODE=fast
```

### Windows (WSL2)

AstraBash runs without modification in WSL2 Ubuntu/Debian environments. The clipboard module auto-detects and uses `clip.exe` for clipboard access.

---

## Troubleshooting Installation

### `ab: command not found`

`~/.local/bin` is not in your PATH. Add it:
```bash
echo 'export PATH="${HOME}/.local/bin:${PATH}"' >> ~/.bashrc
source ~/.bashrc
```

### `source: astrabash.sh: No such file or directory`

`AB_ROOT_DIR` is wrong or the shell integration wasn't added. Check:
```bash
echo "${AB_ROOT_DIR}"
ls "${AB_ROOT_DIR}/astrabash.sh"
```

### Module count is 0

The autoload map wasn't generated. Run:
```bash
bash "${AB_ROOT_DIR}/bin/ab" generate
```
