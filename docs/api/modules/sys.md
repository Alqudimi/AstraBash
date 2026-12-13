# sys — System Information

**العربية | [Arabic](sys.ar.md)**

The `sys` module answers the question *what machine and environment am I
running on?* — operating system, kernel, CPU, memory, disk, uptime, load,
current user, and service-manager queries. Every value is read directly from
the operating system (`/proc`, `uname`, `df`, `id`, …) and printed to stdout,
so you capture it with `var="$(ab::sys::…)"`.

```bash
ab::import sys
```

> **Accuracy note (2026-12-14, AstraBash 2.3.9).** This page documents the
> **real** `sys` API — all **32** exported functions. Every example below was
> executed before publication and its output captured verbatim (values vary
> per machine; the shape does not). This page previously documented a
> fictional API (`ab::sys::pid`, `ab::sys::ppid`, `ab::sys::kill`, …) that
> does not exist anywhere in the framework — process tools live in
> [`proc`](proc.md) and [`task`](task.md); see the
> [accuracy audit](../accuracy-audit.md).

> **How to read this page.** Printers write their result to stdout — capture
> with `x="$(ab::sys::os)"`. Predicates return 0 (true) / 1 (false) and never
> print — use them inside `if`/`&&`/`||`. Cached values (marked *cached*)
> are computed once per shell and reused.

---

## Operating system

### `ab::sys::os`

Print the OS identifier: `linux` | `macos` | `windows` | `freebsd` | `unknown`. *Cached.*

```bash
os="$(ab::sys::os)"
echo "os=$os"            # → os=linux
```

### `ab::sys::os_family`

Collapse the OS into a family: `unix` (linux/macos/freebsd) | `windows` | `unknown`.

```bash
echo "family=$(ab::sys::os_family)"   # → family=unix
```

### `ab::sys::os_version`

Print the human OS version (from `/etc/os-release` `PRETTY_NAME`, or
`sw_vers` on macOS, or `uname -r` as last resort).

```bash
echo "$(ab::sys::os_version)"   # → Debian GNU/Linux 13 (trixie)
```

### `ab::sys::arch`

Print the machine architecture (`uname -m`).

```bash
echo "$(ab::sys::arch)"   # → x86_64
```

### `ab::sys::hostname`

Print the hostname, or the literal `unknown` if it cannot be determined.

```bash
host="$(ab::sys::hostname)"   # → e.g. c-6b1eeb30-1463cd94-31b6394fffcf
```

### `ab::sys::kernel`

Print the kernel release (`uname -r`).

```bash
echo "$(ab::sys::kernel)"   # → 5.10.134-013.15.kangaroo.al8.x86_64
```

---

## CPU and memory

### `ab::sys::cpu_count`

Print the number of CPU cores. *Cached (300 s).*

```bash
echo "$(ab::sys::cpu_count)"   # → 2
```

### `ab::sys::cpu_model`

Print the CPU model string (may be empty on exotic platforms).

```bash
echo "$(ab::sys::cpu_model)"   # → Intel(R) Xeon(R) Processor
```

### `ab::sys::memory_total`

Print **total** RAM in bytes (integer).

```bash
echo "$(ab::sys::memory_total)"   # → 4237889536
```

### `ab::sys::memory_free`

Print **available** RAM in bytes (Linux: `MemAvailable`).

```bash
echo "$(ab::sys::memory_free)"   # → 3738718208
```

### `ab::sys::memory_used_pct`

Print the used-memory percentage with one decimal place (e.g. `11.8`).
Prints `0` when total is 0.

```bash
echo "$(ab::sys::memory_used_pct)"   # → 11.8
```

---

## Disk

### `ab::sys::disk_total [PATH]`

Print the total size of the filesystem holding PATH (default `/`) in **bytes**.

```bash
echo "$(ab::sys::disk_total /)"     # → 10531131392
echo "$(ab::sys::disk_total /home)" # → size of /home's filesystem
```

### `ab::sys::disk_free [PATH]`

Print free space in **bytes** for PATH's filesystem.

```bash
echo "$(ab::sys::disk_free /)"   # → 8561799168
```

### `ab::sys::disk_used_pct [PATH]`

Print used-space percentage (integer, no `%` sign) for PATH.

```bash
echo "$(ab::sys::disk_used_pct /)"   # → 15
```

> Prefer [`ab::fmt::bytes`](fmt.md) to render these byte counts humanly:
> `ab::fmt::bytes "$(ab::sys::disk_free /)"`.

---

## Runtime and load

### `ab::sys::uptime`

Print uptime as `Nd Nh Nm` (days, hours, minutes).

```bash
echo "$(ab::sys::uptime)"   # → 0d 0h 4m
```

### `ab::sys::load_avg`

Print the three load averages (1/5/15 min), space-separated.

```bash
echo "$(ab::sys::load_avg)"   # → 0.04 0.11 0.06
```

### `ab::sys::temp_dir`

Print the temp directory: `$TMPDIR` or `/tmp`.

```bash
tmp="$(ab::sys::temp_dir)"   # → /tmp
```

---

## Identity and shell

### `ab::sys::whoami`

Print the current user name (`id -un`, fallback `whoami`, fallback `unknown`).

```bash
echo "$(ab::sys::whoami)"   # → z
```

### `ab::sys::is_root`

Predicate: true when the effective UID is 0.

```bash
ab::sys::is_root && echo "running as root" || echo "not root"
# → not root
```

### `ab::sys::shell_type`

Print the shell running the framework: `bash` or `zsh`.

```bash
echo "$(ab::sys::shell_type)"   # → bash
```

### `ab::sys::shell_version`

Print the shell's version string.

```bash
echo "$(ab::sys::shell_version)"   # → 5.2.37(1)-release
```

### `ab::sys::env_var NAME [DEFAULT]`

Print the environment variable NAME, or DEFAULT when unset/empty.
Never aborts under `set -u` (the lookup is indirect and guarded).

```bash
echo "$(ab::sys::env_var HOME)"                        # → /home/z
echo "$(ab::sys::env_var MISSING_XYZ fallback!)"       # → fallback!
```

### `ab::sys::path_contains DIR`

Predicate: true when DIR is already on `$PATH`.

```bash
ab::sys::path_contains /usr/bin && echo "yes" || echo "no"    # → yes
ab::sys::path_contains /no/such/dir && echo "yes" || echo "no" # → no
```

---

## Environment detection

### `ab::sys::is_container`

Predicate: true inside Docker/LXC/Kubernetes (checks `/.dockerenv`,
`/run/.containerenv`, `/proc/1/cgroup`).

```bash
ab::sys::is_container && echo "in container" || echo "bare metal"
# → in container
```

### `ab::sys::is_linux` / `ab::sys::is_mac` / `ab::sys::is_wsl`

Predicates for platform branches.

```bash
ab::sys::is_linux && echo "linux=yes"    # → linux=yes
ab::sys::is_mac   && echo "mac=yes" || echo "mac=no"   # → mac=no
ab::sys::is_wsl   && echo "wsl=yes" || echo "wsl=no"   # → wsl=no
```

> For richer platform facts (distro, package manager, CI name, init system)
> use the [`os`](os.md) module — `sys` and `os` overlap only on the basics.

---

## Service management

These functions talk to the system's service manager (`systemctl`, then
`service`). They require root/sudo for start/stop and are no-ops of
AstraBash itself — the framework just forwards the call.

### `ab::sys::service_status NAME`

Print the service state and return 0 only when the service is active.
On a manager that is installed but not running (common inside containers),
stdout is empty and the return code is non-zero.

```bash
if ab::sys::service_status sshd; then
  echo "sshd is active"
else
  echo "sshd not active (rc=$?) — empty stdout when no manager is running"
fi
# → sshd not active (rc=1) — empty stdout when no manager is running
```

### `ab::sys::service_start NAME` / `ab::sys::service_stop NAME`

Start/stop a system service via `systemctl` or `service`. Throws a typed
error (`AB_ERR_UNSUPPORTED`) when no service manager exists at all.

```bash
ab::sys::service_start nginx   # requires root; not run during verification
ab::sys::service_stop  nginx
```

### `ab::sys::reboot` / `ab::sys::shutdown`

Reboot / power off the machine (`reboot`/`poweroff`, or via `sudo` when not
root). **Destructive — there is no dry run.** Not executed during
verification for obvious reasons.

---

## Function inventory (all 32 exports)

| Function | Kind | Returns |
| --- | --- | --- |
| `ab::sys::os` | printer (cached) | OS id: linux/macos/windows/freebsd/unknown |
| `ab::sys::os_family` | printer | unix / windows / unknown |
| `ab::sys::os_version` | printer | human OS version |
| `ab::sys::arch` | printer | machine architecture |
| `ab::sys::hostname` | printer | hostname or `unknown` |
| `ab::sys::kernel` | printer | kernel release |
| `ab::sys::cpu_count` | printer (cached) | core count |
| `ab::sys::cpu_model` | printer | CPU model string |
| `ab::sys::memory_total` | printer | total RAM in bytes |
| `ab::sys::memory_free` | printer | available RAM in bytes |
| `ab::sys::memory_used_pct` | printer | used % (1 decimal) |
| `ab::sys::disk_total` | printer | total bytes for path |
| `ab::sys::disk_free` | printer | free bytes for path |
| `ab::sys::disk_used_pct` | printer | used % (integer) |
| `ab::sys::uptime` | printer | `Nd Nh Nm` |
| `ab::sys::load_avg` | printer | 3 load averages |
| `ab::sys::whoami` | printer | current user |
| `ab::sys::is_root` | predicate | rc 0/1 |
| `ab::sys::temp_dir` | printer | `$TMPDIR` or `/tmp` |
| `ab::sys::is_container` | predicate | rc 0/1 |
| `ab::sys::is_mac` | predicate | rc 0/1 |
| `ab::sys::is_linux` | predicate | rc 0/1 |
| `ab::sys::is_wsl` | predicate | rc 0/1 |
| `ab::sys::shell_type` | printer | `bash` / `zsh` |
| `ab::sys::shell_version` | printer | shell version |
| `ab::sys::env_var` | printer | value or default |
| `ab::sys::path_contains` | predicate | rc 0/1 |
| `ab::sys::service_status` | printer + rc | active state |
| `ab::sys::service_start` | action | forwards to manager |
| `ab::sys::service_stop` | action | forwards to manager |
| `ab::sys::reboot` | action (destructive) | reboots |
| `ab::sys::shutdown` | action (destructive) | powers off |

---

## Related modules

- [`os`](os.md) — extended platform facts: distro, package manager, CI, init system.
- [`proc`](proc.md) — real process tools (lookup, signals, pidfiles).
- [`task`](task.md) — background jobs with state and stdout capture.
- [`validate`](validate.md) — typed input validation with `assert`.
- [`fmt`](fmt.md) — human formatting (`ab::fmt::bytes`, `ab::fmt::duration`).
