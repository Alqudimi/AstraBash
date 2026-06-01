# Security Guide

Security considerations for AstraBash users and developers.

---

## Security Model

AstraBash runs with the same privileges as the calling shell process. It does not:
- Create setuid/setgid executables
- Bind network ports (the `http` module uses `curl`/`wget`, not a server)
- Open privileged system calls

All standard Unix process security applies.

### Trust Boundaries

| Component | Trust Level |
|---|---|
| AstraBash runtime code | Trusted (maintained code) |
| Standard library modules | Trusted (maintained code) |
| Official plugins | Trusted (maintained code) |
| Third-party plugins | **Not trusted** — review before installing |
| User scripts using AstraBash | User's responsibility |
| Module function inputs | **Not sanitized** — callers must validate |

---

## Input Sanitization

**AstraBash does not sanitize inputs to module functions.** This is intentional — the module layer cannot know the intent of the caller. You are responsible for validating inputs before passing them to modules.

### Path Traversal

```bash
# UNSAFE — user input directly to file path
ab::file::read "${user_input}"

# SAFE — validate before using
validate_path() {
  local path="$1"
  # Reject paths with .. or absolute paths outside the allowed directory
  if [[ "${path}" == *".."* ]] || [[ "${path}" != "${ALLOWED_DIR}/"* ]]; then
    ab::log::fatal "Invalid path: ${path}"
  fi
}
validate_path "${user_input}"
ab::file::read "${user_input}"
```

### Command Injection

```bash
# UNSAFE — eval with user input
eval "ab::str::trim '${user_input}'"   # injection if input contains '

# SAFE — always pass as separate argument
ab::str::trim "${user_input}"
```

### Log Injection

```bash
# Log injection: a malicious value with newlines/control chars can
# forge log entries or corrupt log files.
# Sanitize before logging:
clean_input="${user_input//[$'\n\r']/ }"   # remove newlines
ab::log::info "User input: ${clean_input}"
```

---

## Lock Directory Security

The default lock directory is `/tmp/astrabash.locks`, which is world-writable. A local attacker could:
- Pre-create a lock directory to cause denial of service
- Read lock metadata (PIDs) from the lock files

For sensitive applications, use a restricted directory:

```bash
# Create a restricted lock directory
install -d -m 700 /var/run/myapp/locks
chown myapp:myapp /var/run/myapp/locks
export AB_LOCK_DIR="/var/run/myapp/locks"
```

---

## Plugin Security

Plugins run with the **same privileges** as the AstraBash session. There is no sandboxing. A malicious plugin could:
- Read all files accessible to the user
- Exfiltrate data
- Execute arbitrary commands
- Subscribe to events and intercept all runtime activity

**Only install plugins from sources you trust.** Review plugin code before enabling.

Control which plugins are loaded:
```bash
# Disable all plugins
AB_PLUGINS_ENABLED=0 source astrabash.sh

# Enable all except one
AB_PLUGINS_ENABLED=1
AB_PLUGIN_MYPLUGIN_ENABLED=0
source astrabash.sh
```

---

## Safe Scripting Practices

### Use Strict Mode

```bash
#!/usr/bin/env bash
set -euo pipefail

source astrabash.sh
```

`set -euo pipefail` catches:
- Unset variable references (`-u`)
- Non-zero exit codes (`-e`)
- Pipe failures (`-o pipefail`)

### Quote All Variables

```bash
# UNSAFE — word splitting on spaces; globbing on *
rm -rf ${user_directory}

# SAFE
rm -rf "${user_directory}"
```

### Never Use `printf "${variable}"`

```bash
# UNSAFE — format injection
printf "${user_message}"   # user can inject %d, %n, etc.

# SAFE
printf '%s\n' "${user_message}"
```

### Avoid `eval` with User Data

```bash
# UNSAFE
eval "${user_command}"

# SAFE — pass as separate arguments
bash -c "${validated_command}"   # only if command is validated
# or better: call specific functions with user data as arguments
```

### Temporary Files

```bash
# UNSAFE — predictable name, race condition
TMPFILE="/tmp/astrabash-data"

# SAFE — mktemp creates with restrictive permissions
TMPFILE="$(mktemp)"
trap 'rm -f "${TMPFILE}"' EXIT
```

---

## Secrets Management

Never store secrets in:
- AstraBash store (`ab::store::set`) — stored plaintext on disk
- Log files (`AB_LOG_FILE`) — logs may be read by others
- Script source code — committed to git

Use these patterns instead:

```bash
# Read from environment variable (set by calling process or secret manager)
AB_API_TOKEN="${MY_SERVICE_TOKEN:?MY_SERVICE_TOKEN is required}"

# Read from a secrets file with restricted permissions
if [[ -r "${HOME}/.myapp/secrets" ]]; then
  source "${HOME}/.myapp/secrets"
fi
chmod 600 "${HOME}/.myapp/secrets"   # ensure restricted permissions
```

---

## Reporting Security Issues

**Do not open a public GitHub Issue for security vulnerabilities.**

Use the private reporting procedure in [SECURITY.md](../../SECURITY.md):
1. GitHub Private Security Advisory (preferred)
2. Email the maintainer

Response timeline: initial acknowledgement within 48 hours.

---

## Dependency Security

AstraBash's only runtime dependencies are:
- Bash 4.4+ (or Zsh 5.0+)
- POSIX utilities: `printf`, `mkdir`, `cat`, `find`, `sort`

Optional dependencies (used only when available):
- `curl` or `wget` — HTTP module
- `jq` or `python3` — JSON module
- `notify-send`, `osascript`, etc. — notify module

There are no npm, pip, or other package manager dependencies.

To audit the HTTP module for data exfiltration risk:
```bash
grep -n 'curl\|wget' modules/http/http.sh
```

All outbound HTTP calls are explicit user actions — AstraBash does not make any background network calls.
