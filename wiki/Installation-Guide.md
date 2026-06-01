# Installation Guide

## System Requirements

| Requirement | Minimum | Recommended |
|---|---|---|
| Bash | 4.4 | 5.x |
| Zsh | 5.0 | 5.8+ |
| git | any | any |
| shellcheck | — | 0.8+ (development) |
| shfmt | — | 3.7+ (development) |

## Installing from Source

```bash
# Clone the repository
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash

# Run the installer
bash install.sh

# Or with custom options
bash install.sh \
  --prefix ~/.local/share/astrabash \
  --bin-dir ~/.local/bin \
  --yes
```

## Installing from Release Archive

```bash
# Download the latest release
VERSION="2.3.0"
curl -L "https://github.com/Alqudimi/AstraBash/releases/download/v${VERSION}/astrabash-v${VERSION}.tar.gz" \
  -o /tmp/astrabash.tar.gz

# Verify integrity
curl -L "https://github.com/Alqudimi/AstraBash/releases/download/v${VERSION}/astrabash-v${VERSION}.sha256" \
  -o /tmp/astrabash.sha256
sha256sum -c /tmp/astrabash.sha256

# Extract and install
tar -xzf /tmp/astrabash.tar.gz -C /tmp/
bash /tmp/astrabash-v${VERSION}/install.sh --yes
```

## Installer Options

```
--prefix PATH           Installation root (default: ~/.local/share/astrabash)
--bin-dir PATH          Binary directory for `ab` command (default: ~/.local/bin)
--no-shell-integration  Skip .bashrc/.zshrc modification
--yes                   Non-interactive (accept all defaults)
--dry-run               Show what would be done without doing it
--uninstall             Remove AstraBash
```

## Shell Integration

The installer adds to your `~/.bashrc` or `~/.zshrc`:

```bash
# AstraBash runtime
export AB_ROOT_DIR="${HOME}/.local/share/astrabash"
export AB_BOOT_MODE="fast"
source "${AB_ROOT_DIR}/astrabash.sh"
```

Reload your shell: `source ~/.bashrc` or start a new terminal.

## Verify Installation

```bash
ab version
# → AstraBash v2.3.0

ab doctor
# → Runtime health check output

ab::registry::list_modules | wc -w
# → 29 (or more)
```

## Updating

```bash
cd ~/.local/share/astrabash   # or wherever you installed
git pull origin main
bash bin/ab generate          # rebuild autoload map
```

## Uninstalling

```bash
bash ~/.local/share/astrabash/install.sh --uninstall
```

Or manually:
```bash
rm -rf ~/.local/share/astrabash
rm -f ~/.local/bin/ab
# Remove the AstraBash block from ~/.bashrc and/or ~/.zshrc
```
