# os — OS Detection & System Information

The `os` module provides cross-platform operating system detection, distribution identification, hardware information, and environment queries.

```bash
ab::import os
```

---

## OS Detection

### `ab::os::name`

Print the OS name: `linux`, `macos`, `windows` (WSL), `freebsd`, `unknown`.

```bash
OS="$(ab::os::name)"
case "${OS}" in
  linux)   ab::log::info "Running on Linux" ;;
  macos)   ab::log::info "Running on macOS" ;;
  windows) ab::log::info "Running on Windows (WSL)" ;;
esac
```

### `ab::os::is_linux`

Exit 0 if running on Linux.

```bash
ab::os::is_linux && echo "Linux confirmed"
```

### `ab::os::is_macos`

Exit 0 if running on macOS.

### `ab::os::is_windows`

Exit 0 if running on Windows (WSL/Cygwin/MINGW).

### `ab::os::is_bsd`

Exit 0 if running on FreeBSD/OpenBSD/NetBSD.

---

## Linux Distribution

### `ab::os::distro`

Print the Linux distribution ID: `ubuntu`, `debian`, `fedora`, `centos`, `rhel`, `arch`, `alpine`, `nixos`, etc.

```bash
DISTRO="$(ab::os::distro)"
ab::log::info "Distribution: ${DISTRO}"
```

### `ab::os::distro_version`

Print the distribution version string.

```bash
ab::os::distro_version   # e.g. "22.04" on Ubuntu
```

### `ab::os::distro_codename`

Print the distribution codename.

```bash
ab::os::distro_codename   # e.g. "jammy" on Ubuntu 22.04
```

### `ab::os::is_distro NAME`

Exit 0 if the current distribution matches.

```bash
ab::os::is_distro ubuntu && apt-get install -y curl
ab::os::is_distro alpine && apk add curl
```

### `ab::os::package_manager`

Print the package manager: `apt`, `dnf`, `yum`, `pacman`, `apk`, `brew`, `nix`.

```bash
PM="$(ab::os::package_manager)"
case "${PM}" in
  apt)    apt-get install -y "${PKG}" ;;
  dnf)    dnf install -y "${PKG}" ;;
  pacman) pacman -S --noconfirm "${PKG}" ;;
  apk)    apk add "${PKG}" ;;
  brew)   brew install "${PKG}" ;;
esac
```

---

## Hardware Information

### `ab::os::arch`

Print CPU architecture: `x86_64`, `aarch64`, `arm`, `i386`, etc.

```bash
ARCH="$(ab::os::arch)"
ab::log::info "Architecture: ${ARCH}"
```

### `ab::os::cpu_count`

Print the number of logical CPU cores.

```bash
CORES="$(ab::os::cpu_count)"
ab::task::set_max_jobs "${CORES}"
```

### `ab::os::cpu_model`

Print the CPU model name.

```bash
ab::os::cpu_model   # e.g. "Intel(R) Core(TM) i7-12700K"
```

### `ab::os::total_memory`

Print total RAM in bytes.

```bash
TOTAL="$(ab::os::total_memory)"
ab::log::info "Total RAM: $(ab::format::bytes "${TOTAL}")"
```

### `ab::os::free_memory`

Print free RAM in bytes.

```bash
FREE="$(ab::os::free_memory)"
ab::log::info "Free RAM: $(ab::format::bytes "${FREE}")"
```

### `ab::os::disk_total PATH`

Print total disk space in bytes for the filesystem containing PATH.

```bash
TOTAL="$(ab::os::disk_total /var)"
```

### `ab::os::disk_free PATH`

Print free disk space in bytes.

```bash
FREE="$(ab::os::disk_free /var)"
if [[ "${FREE}" -lt 1073741824 ]]; then   # < 1GB
  ab::log::error "Low disk space: $(ab::format::bytes "${FREE}")"
fi
```

### `ab::os::disk_used PATH`

Print used disk space in bytes.

---

## Kernel & System

### `ab::os::kernel_version`

Print the kernel version string.

```bash
ab::os::kernel_version   # e.g. "6.1.0-21-amd64"
```

### `ab::os::hostname`

Print the system hostname.

```bash
HOST="$(ab::os::hostname)"
```

### `ab::os::fqdn`

Print the fully-qualified domain name.

### `ab::os::uptime_seconds`

Print system uptime in seconds.

```bash
UPTIME="$(ab::os::uptime_seconds)"
ab::log::info "Uptime: $(ab::format::duration_s "${UPTIME}")"
```

### `ab::os::boot_time`

Print system boot time as Unix timestamp.

### `ab::os::load_average`

Print 1/5/15-minute load averages (space-separated).

```bash
read -r LOAD1 LOAD5 LOAD15 <<< "$(ab::os::load_average)"
ab::log::info "Load: ${LOAD1} ${LOAD5} ${LOAD15}"
```

---

## User & Environment

### `ab::os::username`

Print the current username.

```bash
USER="$(ab::os::username)"
```

### `ab::os::user_home`

Print the current user's home directory.

```bash
HOME_DIR="$(ab::os::user_home)"
```

### `ab::os::is_root`

Exit 0 if running as root (UID 0).

```bash
ab::os::is_root || ab::log::fatal "This script must run as root"
```

### `ab::os::uid`

Print the current user's UID.

### `ab::os::gid`

Print the current user's GID.

### `ab::os::shell`

Print the current shell: `bash`, `zsh`, `sh`, etc.

```bash
ab::log::info "Shell: $(ab::os::shell) v$(ab::os::shell_version)"
```

### `ab::os::shell_version`

Print the shell version string.

---

## Container & Virtualization

### `ab::os::is_container`

Exit 0 if running inside a container (Docker, LXC, etc.).

```bash
if ab::os::is_container; then
  ab::log::info "Running inside container"
else
  ab::log::info "Running on bare metal / VM"
fi
```

### `ab::os::is_docker`

Exit 0 if running inside a Docker container.

### `ab::os::is_vm`

Exit 0 if running inside a virtual machine.

### `ab::os::container_runtime`

Print the container runtime: `docker`, `podman`, `lxc`, `none`.

---

## Environment Variables

### `ab::os::env_get NAME [DEFAULT]`

Get an environment variable with optional default.

```bash
PORT="$(ab::os::env_get PORT 8080)"
DB_URL="$(ab::os::env_get DATABASE_URL)"
```

### `ab::os::env_require NAME [MESSAGE]`

Get a required environment variable — fatal error if not set.

```bash
API_KEY="$(ab::os::env_require API_KEY "Set API_KEY in your environment")"
```

### `ab::os::env_set NAME VALUE`

Set an environment variable (exported to child processes).

```bash
ab::os::env_set APP_MODE production
```

---

## Production Example: Cross-Platform Setup Script

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import os log

ab::log::section "System Detection"
ab::log::info "OS: $(ab::os::name)"
ab::log::info "Distro: $(ab::os::distro) $(ab::os::distro_version)"
ab::log::info "Arch: $(ab::os::arch)"
ab::log::info "CPUs: $(ab::os::cpu_count)"
ab::log::info "RAM: $(ab::format::bytes "$(ab::os::total_memory)")"
ab::log::info "Free disk (/): $(ab::format::bytes "$(ab::os::disk_free /)")"

ab::os::is_root || ab::log::fatal "Run as root"

ab::log::section "Installing Dependencies"
PM="$(ab::os::package_manager)"
case "${PM}" in
  apt)
    apt-get update -q
    apt-get install -y -q curl git jq
    ;;
  dnf)
    dnf install -y curl git jq
    ;;
  brew)
    brew install curl git jq
    ;;
  *)
    ab::log::fatal "Unsupported package manager: ${PM}"
    ;;
esac

ab::log::success "Setup complete on $(ab::os::hostname)"
```

---

## See Also

- [sys module](sys.md) — deeper process and resource management
- [proc module](proc.md) — process inspection and control
- [env module](env.md) — `.env` file management
