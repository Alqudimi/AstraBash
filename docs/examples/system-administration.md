# Example: System Administration

Real-world system administration scripts using AstraBash.

---

## System Inventory

```bash
#!/usr/bin/env bash
# system-inventory.sh — collect comprehensive system information
set -euo pipefail
source astrabash.sh
ab::import log os format

ab::log::section "System Inventory — $(hostname)"
ab::log::info "Date:        $(date -Iseconds)"

# OS Information
ab::log::section "Operating System"
if ab::os::is_linux; then
  ab::log::info "OS:          Linux"
  ab::log::info "Distro:      $(ab::os::distro)"
elif ab::os::is_macos; then
  ab::log::info "OS:          macOS $(sw_vers -productVersion)"
fi
ab::log::info "Kernel:      $(uname -r)"
ab::log::info "Arch:        $(ab::os::arch)"

# Hardware
ab::log::section "Hardware"
cpu_count="$(nproc 2>/dev/null || sysctl -n hw.ncpu)"
ab::log::info "CPUs:        ${cpu_count}"

if [[ -f /proc/meminfo ]]; then
  mem_total="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
  mem_free="$(awk '/MemAvailable/ {print $2}' /proc/meminfo)"
  ab::log::info "Memory:      $(ab::format::bytes $(( mem_total * 1024 ))) total"
  ab::log::info "Available:   $(ab::format::bytes $(( mem_free * 1024 )))"
fi

# Disk
ab::log::section "Disk"
df -h | awk 'NR==1 || /\/$/' | while IFS= read -r line; do
  ab::log::info "${line}"
done

# Network
ab::log::section "Network"
ip addr show 2>/dev/null || ifconfig 2>/dev/null | grep 'inet ' | while IFS= read -r line; do
  ab::log::info "${line}"
done

# Running services
ab::log::section "Active Services"
if command -v systemctl &>/dev/null; then
  systemctl list-units --type=service --state=running --no-pager --no-legend \
    | head -20 | while IFS= read -r line; do
    ab::log::info "${line}"
  done
fi
```

---

## Disk Space Monitor with Alerts

```bash
#!/usr/bin/env bash
# disk-monitor.sh — alert when disk usage exceeds threshold
set -euo pipefail
source astrabash.sh
ab::import log notify store

THRESHOLD="${DISK_THRESHOLD:-80}"   # percent
CHECK_INTERVAL="${CHECK_INTERVAL:-300}"  # seconds
ALERT_COOLDOWN="${ALERT_COOLDOWN:-3600}" # 1 hour between alerts

check_disk() {
  local alerted=false

  while IFS= read -r line; do
    local filesystem mountpoint usage
    read -r filesystem _ _ _ usage mountpoint <<< "${line}"
    usage="${usage%\%}"   # remove trailing %

    if [[ "${usage}" -ge "${THRESHOLD}" ]]; then
      local alert_key="disk_alert_${filesystem//\//_}"

      # Rate limit alerts (don't spam)
      if ! ab::store::has "${alert_key}"; then
        ab::log::error "DISK ALERT: ${filesystem} is ${usage}% full (mounted at ${mountpoint})"
        ab::notify::error "Disk Space Warning" \
          "${filesystem} is ${usage}% full"
        ab::store::set "${alert_key}" "1" "${ALERT_COOLDOWN}"
        alerted=true
      fi
    else
      ab::log::debug "Disk OK: ${filesystem} ${usage}%"
    fi
  done < <(df -P | awk 'NR>1 {print}')

  ${alerted} || ab::log::info "All disks below ${THRESHOLD}% threshold"
}

ab::log::info "Disk monitor started (threshold: ${THRESHOLD}%)"
while true; do
  check_disk
  sleep "${CHECK_INTERVAL}"
done
```

---

## User Audit Script

```bash
#!/usr/bin/env bash
# user-audit.sh — audit system users and permissions
set -euo pipefail
source astrabash.sh
ab::import log format task

ab::log::section "User Audit — $(date +%Y-%m-%d)"

# Privileged users
ab::log::section "Users with sudo access"
if [[ -f /etc/sudoers ]]; then
  grep -E '^[^#].*ALL' /etc/sudoers | while IFS= read -r line; do
    ab::log::warn "${line}"
  done
fi

getent group sudo 2>/dev/null | cut -d: -f4 | tr ',' '\n' | while read -r user; do
  ab::log::warn "sudo group member: ${user}"
done

# Recently modified files in sensitive locations
ab::log::section "Recently Modified Sensitive Files"
declare -a sensitive_dirs=("/etc" "/usr/local/bin" "/home" "/root")

declare -A tids=()
for dir in "${sensitive_dirs[@]}"; do
  [[ -d "${dir}" ]] || continue
  ab::task::run_async find "${dir}" -newer /tmp/audit_mark -type f -maxdepth 3 2>/dev/null
  tids["${dir}"]="${_AB_TASK_LAST_ID}"
done

for dir in "${sensitive_dirs[@]}"; do
  [[ -v "tids[${dir}]" ]] || continue
  ab::task::wait "${tids[${dir}]}"
  results="$(ab::task::output "${tids[${dir}]}")"
  if [[ -n "${results}" ]]; then
    ab::log::warn "Modified files in ${dir}:"
    printf '%s\n' "${results}" | while IFS= read -r f; do
      ab::log::warn "  ${f}"
    done
  fi
done

touch /tmp/audit_mark

# Failed login attempts
ab::log::section "Recent Failed Login Attempts"
if [[ -f /var/log/auth.log ]]; then
  grep "Failed password" /var/log/auth.log | tail -20 | while IFS= read -r line; do
    ab::log::warn "${line}"
  done
elif [[ -f /var/log/secure ]]; then
  grep "Failed password" /var/log/secure | tail -20 | while IFS= read -r line; do
    ab::log::warn "${line}"
  done
fi

ab::log::success "Audit complete"
```

---

## Multi-Server Command Runner

```bash
#!/usr/bin/env bash
# run-on-all.sh — run a command on multiple servers in parallel
set -euo pipefail
source astrabash.sh
ab::import task log format

COMMAND="${1:?Usage: run-on-all.sh COMMAND}"
SERVERS_FILE="${2:-servers.txt}"
SSH_USER="${SSH_USER:-$(whoami)}"
SSH_KEY="${SSH_KEY:-${HOME}/.ssh/id_rsa}"
TIMEOUT="${SSH_TIMEOUT:-30}"

mapfile -t servers < "${SERVERS_FILE}"
ab::log::section "Running on ${#servers[@]} servers"
ab::log::info "Command: ${COMMAND}"

start_ms="$(ab::compat::hrtime_ms)"
declare -A tids=()

# Fan out
for server in "${servers[@]}"; do
  [[ -n "${server}" ]] || continue
  [[ "${server}" =~ ^# ]] && continue  # skip comments

  ab::task::run_async bash -c "
    ssh -o StrictHostKeyChecking=no \
        -o ConnectTimeout=${TIMEOUT} \
        -i '${SSH_KEY}' \
        '${SSH_USER}@${server}' \
        '${COMMAND}' 2>&1
    echo \"__EXIT__\$?\"
  "
  tids["${server}"]="${_AB_TASK_LAST_ID}"
done

# Fan in
success=0
failed=0

for server in "${servers[@]}"; do
  [[ -v "tids[${server}]" ]] || continue
  tid="${tids[${server}]}"
  ab::task::wait "${tid}"

  output="$(ab::task::output "${tid}")"
  exit_line="$(printf '%s' "${output}" | grep '^__EXIT__')"
  rc="${exit_line#__EXIT__}"
  clean_output="$(printf '%s' "${output}" | grep -v '^__EXIT__')"

  if [[ "${rc}" == "0" ]]; then
    printf '\033[32m[%s]\033[0m OK\n' "${server}"
    [[ -n "${clean_output}" ]] && printf '  %s\n' "${clean_output}"
    success=$(( success + 1 ))
  else
    printf '\033[31m[%s]\033[0m FAILED (exit %s)\n' "${server}" "${rc}"
    [[ -n "${clean_output}" ]] && printf '  %s\n' "${clean_output}"
    failed=$(( failed + 1 ))
  fi
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
printf '\n'
ab::log::info "Completed in $(ab::format::duration_ms "${elapsed}")"
ab::log::info "Success: ${success} | Failed: ${failed}"
[[ "${failed}" -eq 0 ]] || exit 1
```
