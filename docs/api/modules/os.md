# os — Extended OS & Platform Detection

**العربية | [Arabic](os.ar.md)**

The `os` module provides rich platform facts that go beyond the basics of
[`sys`](sys.md): distro name and ID, codename, package-manager detection and
wrappers, init/service-manager detection, CI-server detection, container
type (Docker vs Podman), and environment identity (user, home, terminal).
Results are cached in memory after the first call.

```bash
ab::import os
```

> **Accuracy note (2026-12-14, AstraBash 2.3.9).** This page documents the
> **real** `os` API — all **39** exported functions. Every example below was
> executed before publication and its output captured verbatim (values vary
> per machine; the shape does not). This page previously documented a
> fictional API (`ab::os::env_get`, `ab::os::env_require`, `ab::os::fqdn`,
> `ab::os::disk_free`, `ab::os::load_average`, `ab::os::uptime_seconds`,
> `ab::os::gid`, `ab::os::uid`, …) that does not exist — disk facts live in
> [`sys`](sys.md), process/user ids in [`proc`](proc.md). See the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page.** Printers → capture with `x="$(...)"`.
> Predicates → 0 (true) / 1 (false), never print. Wrappers
> (`pkg_install`, `pkg_update`) actually change the system and need root.

---

## OS name, version, family

### `ab::os::name`

Print the distribution/OS name (from `/etc/os-release` `NAME`, or `macOS`,
or `/etc/redhat-release`, or `uname -s`). *Cached.*

```bash
echo "$(ab::os::name)"   # → Debian GNU/Linux
```

### `ab::os::version`

Print the OS version (`VERSION_ID` on Linux, `sw_vers -productVersion` on
macOS, `uname -r` otherwise). *Cached.*

```bash
echo "$(ab::os::version)"   # → 13
```

### `ab::os::codename`

Print the distro codename (`VERSION_CODENAME`), empty when not defined. *Cached.*

```bash
echo "$(ab::os::codename)"   # → trixie
```

### `ab::os::family`

Print the OS family: `linux` | `darwin` | `windows` | `unknown`. *Cached.*

```bash
echo "$(ab::os::family)"   # → linux
```

### `ab::os::arch`

Print the machine architecture. *Cached.*

```bash
echo "$(ab::os::arch)"   # → x86_64
```

### `ab::os::kernel_version`

Print the kernel release (`uname -r`).

```bash
echo "$(ab::os::kernel_version)"   # → 5.10.134-013.15.kangaroo.al8.x86_64
```

---

## Platform predicates

### `ab::os::is_linux` / `ab::os::is_macos` / `ab::os::is_windows` / `ab::os::is_wsl`

Branch on the platform (`is_windows` matches Cygwin/MinGW/MSYS `uname -s`).

```bash
ab::os::is_linux   && echo "linux=yes"   # → linux=yes
ab::os::is_macos   && echo "mac=yes" || echo "mac=no"    # → mac=no
ab::os::is_windows && echo "win=yes" || echo "win=no"    # → win=no
ab::os::is_wsl     && echo "wsl=yes" || echo "wsl=no"    # → wsl=no
```

### `ab::os::is_container` / `ab::os::is_docker` / `ab::os::is_podman`

Detect containerization (files + `/proc/1/cgroup` inspection).

```bash
ab::os::is_container && echo "container=yes"  # → container=yes
ab::os::is_docker    && echo "docker=yes"     # → docker=yes
ab::os::is_podman    && echo "podman=yes" || echo "podman=no"  # → podman=no
```

### `ab::os::is_ci`

Predicate: true on any CI server (`CI`, `CONTINUOUS_INTEGRATION`, `BUILD_ID`).

```bash
ab::os::is_ci && echo "ci=yes" || echo "ci=no"   # → ci=no
```

---

## CI detection

### `ab::os::ci_name`

Print the CI server name: `GitHub Actions` | `GitLab CI` | `Travis CI` |
`CircleCI` | `Jenkins` | `Bitbucket` | `Drone CI` | `Buildkite` |
`CI (unknown)` | `none`.

```bash
echo "$(ab::os::ci_name)"   # → none   (on a laptop/terminal)
# inside GitHub Actions the same call prints: GitHub Actions
```

---

## Distro details

### `ab::os::distro`

Print the distro name (same source as `name`, with fallbacks for
Debian/Fedora/RHEL/Arch release files). *Cached.*

```bash
echo "$(ab::os::distro)"   # → Debian GNU/Linux
```

### `ab::os::distro_id`

Print the lowercase distro id (`ID` from `/etc/os-release`). *Cached.*

```bash
echo "$(ab::os::distro_id)"   # → debian
```

### `ab::os::distro_version`

Alias of [`ab::os::version`](#abosversion).

---

## Package manager

### `ab::os::package_manager`

Print the detected package manager: `apt` | `dnf` | `yum` | `pacman` |
`zypper` | `apk` | `brew` | `macports` | `choco` | `none`. *Cached.*

```bash
echo "$(ab::os::package_manager)"   # → apt
```

### `ab::os::pkg_installed PACKAGE`

Predicate: is the package installed (uses the native query:
`dpkg -l`, `rpm -q`, `pacman -Qi`, `brew list`, `apk info -e`, falling back
to `command -v`).

```bash
ab::os::pkg_installed bash && echo "yes" || echo "no"                    # → yes
ab::os::pkg_installed does-not-exist-xyz && echo "yes" || echo "no"      # → no
```

### `ab::os::pkg_install PACKAGE`

Install a package via the detected manager (uses `sudo` for system
managers, plain `brew` on macOS). Prints an error and returns 1 when no
supported manager exists.

```bash
ab::os::pkg_install jq   # requires root; not run during verification
```

### `ab::os::pkg_update`

Refresh the package index (`apt-get update`, `dnf update -y`, …).

```bash
ab::os::pkg_update   # requires root; not run during verification
```

### `ab::os::pkg_search QUERY`

Search packages by name (native search of the detected manager); returns 1
for unsupported managers.

```bash
ab::os::pkg_search nginx   # hits the network; not run during verification
```

---

## Init system / service manager

### `ab::os::init_system`

Print the init system: `systemd` | `sysvinit` | `launchd` | `openrc` |
`runit` | `unknown`. *Cached.*

```bash
echo "$(ab::os::init_system)"   # → systemd
```

### `ab::os::service_manager`

Alias of [`ab::os::init_system`](#abosinit_system).

---

## System resources

### `ab::os::total_memory` / `ab::os::free_memory`

Print total / available RAM in **bytes** (Linux `/proc/meminfo`; macOS
`hw.memsize` / `vm_stat`).

```bash
echo "$(ab::os::total_memory)"   # → 4237889536
echo "$(ab::os::free_memory)"    # → 3736625152
```

### `ab::os::cpu_cores` / `ab::os::cpu_model`

Print core count (`nproc` or `/proc/cpuinfo`) and CPU model string.

```bash
echo "$(ab::os::cpu_cores)"   # → 2
echo "$(ab::os::cpu_model)"   # → Intel(R) Xeon(R) Processor
```

### `ab::os::disk_info [PATH]`

Print the raw `df -h` line for PATH (default `/`) — one line, tab-separated:
filesystem, size, used, available, use%, mount point.

```bash
echo "$(ab::os::disk_info /)"
# → c-6b1eeb30-1463cd94-31b6394fffcf-rootfs  9.9G  1.4G  8.0G  15% /
```

> For parsed numbers (bytes, percentages) prefer
> [`ab::sys::disk_total`](sys.md#abassysdisk_total-path),
> [`ab::sys::disk_free`](sys.md#abassysdisk_free-path) and
> [`ab::sys::disk_used_pct`](sys.md#abassysdisk_used_pct-path).

---

## Tool availability

### `ab::os::has_systemd` / `ab::os::has_brew` / `ab::os::has_snap` / `ab::os::has_flatpak`

Predicates: is the given tooling available?

```bash
ab::os::has_systemd && echo "sd=yes" || echo "sd=no"    # → sd=yes
ab::os::has_brew    && echo "brew=yes" || echo "brew=no" # → brew=no
```

---

## Environment identity

### `ab::os::env_type`

Classify the runtime environment (first match wins): `docker` | `podman` |
`wsl` | `container` | `ci` | `macos` | `linux` | `unknown`.

```bash
echo "$(ab::os::env_type)"   # → docker
```

### `ab::os::user` / `ab::os::home` / `ab::os::shell` / `ab::os::terminal`

Identity of the current session.

```bash
echo "$(ab::os::user)"       # → z
echo "$(ab::os::home)"       # → /home/z
echo "$(ab::os::shell)"      # → /bin/bash
echo "$(ab::os::terminal)"   # → dumb   ($TERM_PROGRAM, fallback $TERM)
```

---

## Function inventory (all 39 exports)

| Function | Kind | Returns |
| --- | --- | --- |
| `ab::os::name` | printer (cached) | distro/OS name |
| `ab::os::version` | printer (cached) | OS version |
| `ab::os::codename` | printer (cached) | distro codename |
| `ab::os::family` | printer (cached) | linux/darwin/windows |
| `ab::os::arch` | printer (cached) | architecture |
| `ab::os::kernel_version` | printer | kernel release |
| `ab::os::is_linux` | predicate | rc 0/1 |
| `ab::os::is_macos` | predicate | rc 0/1 |
| `ab::os::is_windows` | predicate | rc 0/1 |
| `ab::os::is_wsl` | predicate | rc 0/1 |
| `ab::os::is_container` | predicate | rc 0/1 |
| `ab::os::is_docker` | predicate | rc 0/1 |
| `ab::os::is_podman` | predicate | rc 0/1 |
| `ab::os::is_ci` | predicate | rc 0/1 |
| `ab::os::ci_name` | printer | CI server name or `none` |
| `ab::os::distro` | printer (cached) | distro name |
| `ab::os::distro_id` | printer (cached) | lowercase distro id |
| `ab::os::distro_version` | printer | alias of `version` |
| `ab::os::package_manager` | printer (cached) | apt/dnf/…/none |
| `ab::os::pkg_installed` | predicate | rc 0/1 |
| `ab::os::pkg_install` | action (root) | installs package |
| `ab::os::pkg_update` | action (root) | refreshes index |
| `ab::os::pkg_search` | action | native search |
| `ab::os::init_system` | printer (cached) | systemd/…/unknown |
| `ab::os::service_manager` | printer | alias of `init_system` |
| `ab::os::total_memory` | printer | bytes |
| `ab::os::free_memory` | printer | bytes |
| `ab::os::cpu_cores` | printer | core count |
| `ab::os::cpu_model` | printer | CPU model |
| `ab::os::disk_info` | printer | raw `df -h` line |
| `ab::os::has_systemd` | predicate | rc 0/1 |
| `ab::os::has_brew` | predicate | rc 0/1 |
| `ab::os::has_snap` | predicate | rc 0/1 |
| `ab::os::has_flatpak` | predicate | rc 0/1 |
| `ab::os::env_type` | printer | docker/podman/wsl/… |
| `ab::os::user` | printer | username |
| `ab::os::home` | printer | `$HOME` |
| `ab::os::shell` | printer | `$SHELL` |
| `ab::os::terminal` | printer | terminal id |

---

## Related modules

- [`sys`](sys.md) — basic OS/CPU/memory/disk facts and numeric disk values.
- [`proc`](proc.md) — process lookup, signals, pidfiles.
- [`validate`](validate.md) — validate user input before acting on it.
- [`env`](env.md) — typed environment-variable access (`get_int`, `get_bool`, …).
