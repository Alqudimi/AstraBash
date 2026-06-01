# Security Policy

## Supported Versions

| Version | Supported |
|---|---|
| 2.3.x | ✅ Active support — security fixes + bug fixes |
| 2.2.x | 🔒 Security fixes only |
| 2.1.x | ⛔ End of life — please upgrade |
| < 2.1 | ⛔ End of life — no patches |

---

## Reporting a Vulnerability

**Do NOT open a public GitHub Issue for security vulnerabilities.**

Security issues must be reported privately. Use one of these methods:

### Method 1: GitHub Private Security Advisory (Preferred)

1. Go to [https://github.com/Alqudimi/AstraBash/security/advisories/new](https://github.com/Alqudimi/AstraBash/security/advisories/new)
2. Fill in the advisory form with:
   - Affected version(s)
   - Description of the vulnerability
   - Reproduction steps
   - Potential impact
   - Suggested fix (if known)

### Method 2: Email

Send a report to the maintainer at the email address listed on [Abdulaziz Alqudimi's GitHub profile](https://github.com/Alqudimi).

Use the subject line: `[AstraBash Security] <brief description>`

---

## Response Timeline

| Stage | Target |
|---|---|
| Initial acknowledgement | Within 48 hours |
| Severity assessment | Within 5 business days |
| Fix development (critical) | Within 14 days |
| Fix development (high) | Within 30 days |
| Fix development (medium/low) | Next scheduled release |
| Public disclosure | After fix is released and users have time to update |

---

## Security Scope

### In Scope

The following are considered security vulnerabilities in AstraBash:

- **Code injection** — ability to execute arbitrary shell code via module inputs
- **Privilege escalation** — gaining elevated privileges through AstraBash functions
- **Lock bypass** — circumventing the mutex subsystem to create race conditions
- **Path traversal** — accessing files outside intended directories via path functions
- **Denial of service** — infinite loops, excessive resource consumption in runtime code
- **Information disclosure** — exposing sensitive data (keys, secrets) through log/output functions
- **Plugin sandbox bypass** — a plugin escaping its isolation boundaries

### Out of Scope

The following are not considered AstraBash security vulnerabilities:

- Security issues in user scripts that happen to use AstraBash
- OS-level vulnerabilities that affect all shell scripts
- Issues requiring direct filesystem access to the AstraBash installation directory
- Performance characteristics that don't lead to denial of service
- Issues in dependencies not maintained by AstraBash

---

## Security Model

Understanding AstraBash's security model helps contextualize reports:

### Trust Boundaries

1. **AstraBash runtime code** — Trusted. All modules and runtime files are maintained code.
2. **User scripts** — Outside AstraBash's control. Users are responsible for their own script security.
3. **Plugins** — Explicitly opt-in via `AB_PLUGINS_ENABLED=1`. Plugins run with full shell privileges.
4. **Module inputs** — AstraBash does **not** sanitize inputs passed to module functions. Callers are responsible for sanitizing values before passing them to modules.

### Shell Security Fundamentals

AstraBash runs as a shell framework with the same privileges as the calling process. It does not:
- Create setuid/setgid executables
- Bind network ports
- Open privileged system calls

All security properties of the underlying shell environment apply.

### Lock Subsystem Security

The file-based mutex (`runtime/lock.sh`) uses:
- Atomic `mkdir(2)` — kernel-level atomicity, no race conditions
- PID tracking for stale-lock detection
- Configurable lock directory (default: `/tmp/astrabash.locks`)

**Note:** If `AB_LOCK_DIR` is set to a world-writable directory (default `/tmp`), other local users on the system could create lock directories to cause denial of service. For sensitive applications, use a directory with restricted permissions:
```bash
mkdir -p /var/run/myapp/locks
chmod 700 /var/run/myapp/locks
export AB_LOCK_DIR="/var/run/myapp/locks"
```

### Plugin Security

Plugins run with the same privileges as the rest of the AstraBash session. There is no sandboxing. Only install plugins from sources you trust.

---

## Security Best Practices for AstraBash Users

### Quote All Variables

```bash
# UNSAFE — word splitting on user input
ab::file::read ${user_input}

# SAFE — always quote
ab::file::read "${user_input}"
```

### Validate External Input

```bash
# Always validate before using in file paths
input="$1"
if [[ "${input}" == *".."* ]] || [[ "${input}" == /* ]]; then
  ab::log::fatal "Invalid path input"
fi
```

### Lock Directory Permissions

For production use, restrict the lock directory:
```bash
mkdir -p /var/run/myapp/locks
chmod 700 /var/run/myapp/locks
export AB_LOCK_DIR="/var/run/myapp/locks"
```

### Disable Plugins in Sensitive Scripts

```bash
AB_PLUGINS_ENABLED=0 source astrabash.sh
```

### Use `set -euo pipefail` Always

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
```

---

## Disclosure Policy

AstraBash follows [responsible disclosure](https://en.wikipedia.org/wiki/Coordinated_vulnerability_disclosure):

1. Researcher reports vulnerability privately
2. Maintainer acknowledges and investigates
3. Fix is developed and tested privately
4. Fix is released in a new version
5. Credit is given to the reporter (unless they request anonymity)
6. A public security advisory is published
7. The CVE process is followed for issues meeting the threshold

---

## Credits

Security researchers who have responsibly disclosed vulnerabilities will be credited here with their permission.

*No vulnerabilities have been reported to date.*
