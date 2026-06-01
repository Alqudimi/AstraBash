# Monitoring and Alerting Examples

System monitoring, health checking, and alerting scripts using AstraBash.

---

## Example 1: System Health Dashboard

```bash
#!/usr/bin/env bash
# scripts/health-dashboard.sh — Live system health dashboard
set -euo pipefail
source astrabash.sh
ab::import log ui table color net sys time

REFRESH_INTERVAL="${1:-5}"

render_dashboard() {
  clear
  local NOW
  NOW="$(date '+%Y-%m-%d %H:%M:%S')"

  ab::ui::header "System Health Dashboard" "Refreshed: ${NOW} | Interval: ${REFRESH_INTERVAL}s"
  echo ""

  # ── CPU ──────────────────────────────────────────────────────────────────
  CPU_USAGE="$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | tr -d '%us,')"
  LOAD_AVG="$(cat /proc/loadavg | awk '{print $1, $2, $3}')"
  CPUS="$(nproc)"

  # ── Memory ───────────────────────────────────────────────────────────────
  MEMINFO="$(cat /proc/meminfo)"
  MEM_TOTAL="$(grep MemTotal: <<< "${MEMINFO}" | awk '{print $2}')"
  MEM_FREE="$(grep MemAvailable: <<< "${MEMINFO}" | awk '{print $2}')"
  MEM_USED=$(( MEM_TOTAL - MEM_FREE ))
  MEM_PCT=$(( MEM_USED * 100 / MEM_TOTAL ))

  MEM_TOTAL_H="$(( MEM_TOTAL / 1024 / 1024 ))G"
  MEM_USED_H="$(( MEM_USED / 1024 / 1024 ))G"

  # ── Disk ─────────────────────────────────────────────────────────────────
  DISK_USAGE="$(df -h / | tail -1)"
  DISK_USED="$(echo "${DISK_USAGE}" | awk '{print $3}')"
  DISK_TOTAL="$(echo "${DISK_USAGE}" | awk '{print $2}')"
  DISK_PCT="$(echo "${DISK_USAGE}" | awk '{print $5}' | tr -d '%')"

  # ── Table ─────────────────────────────────────────────────────────────────
  T="$(ab::table::new)"
  ab::table::add_header "${T}" "Resource" "Used" "Total" "%" "Status"

  cpu_status() {
    local pct="$1"
    [[ "${pct%.*}" -lt 70 ]] && echo "✔ OK" && return
    [[ "${pct%.*}" -lt 90 ]] && echo "⚠ HIGH" && return
    echo "✖ CRITICAL"
  }

  mem_status() {
    [[ "$1" -lt 70 ]] && echo "✔ OK" && return
    [[ "$1" -lt 90 ]] && echo "⚠ HIGH" && return
    echo "✖ CRITICAL"
  }

  ab::table::add_row "${T}" "CPU"  "${CPU_USAGE}% (load: ${LOAD_AVG})" "${CPUS} cores"  "${CPU_USAGE%.*}" "$(cpu_status "${CPU_USAGE}")"
  ab::table::add_row "${T}" "RAM"  "${MEM_USED_H}"                      "${MEM_TOTAL_H}" "${MEM_PCT}"      "$(mem_status "${MEM_PCT}")"
  ab::table::add_row "${T}" "Disk" "${DISK_USED}"                       "${DISK_TOTAL}"  "${DISK_PCT}"     "$(mem_status "${DISK_PCT}")"

  ab::table::render "${T}"
  echo ""

  # ── Top Processes ─────────────────────────────────────────────────────────
  ab::ui::section "Top CPU Consumers"
  ps aux --sort=-%cpu | head -6 | tail -5 | \
    awk '{printf "  %-20s %5s%%cpu  %5s%%mem\n", $11, $3, $4}'

  echo ""
  ab::ui::section "Recent Log Errors"
  journalctl -p err --since "10 minutes ago" --no-pager -n 5 2>/dev/null || \
    echo "  (journald not available)"
}

# Live dashboard loop
while true; do
  render_dashboard
  sleep "${REFRESH_INTERVAL}"
done
```

---

## Example 2: Service Monitor with Alerting

```bash
#!/usr/bin/env bash
# scripts/service-monitor.sh — Monitor services and alert on failure
set -euo pipefail
source astrabash.sh
ab::import log http net notify time lock

# ── Configuration ─────────────────────────────────────────────────────────────
SERVICES_FILE="${1:-/etc/astrabash/services.conf}"
ALERT_COOLDOWN="${ALERT_COOLDOWN:-300}"  # don't repeat alert for 5 min
STATE_DIR="/var/run/service-monitor"

mkdir -p "${STATE_DIR}"

# ── Services config format (services.conf) ────────────────────────────────────
# FORMAT: name|type|target|expected
# HTTP:  web-api|http|https://api.example.com/health|200
# TCP:   postgres|tcp|db.internal:5432|open
# PROC:  nginx|process|nginx|-

# ── Check functions ───────────────────────────────────────────────────────────
check_http() {
  local name="$1" url="$2" expected_code="${3:-200}"
  local actual_code
  actual_code="$(ab::http::status_code "${url}" 10 2>/dev/null)" || actual_code="000"
  [[ "${actual_code}" == "${expected_code}" ]]
}

check_tcp() {
  local name="$1"
  local host="${2%:*}" port="${2#*:}"
  ab::net::is_reachable "${host}" "${port}" 5
}

check_process() {
  local name="$1" proc_name="$2"
  pgrep -x "${proc_name}" > /dev/null 2>&1
}

# ── Alert with cooldown ────────────────────────────────────────────────────────
send_alert() {
  local name="$1" status="$2" message="$3"
  local state_file="${STATE_DIR}/${name}.last_alert"
  local now
  now="$(ab::time::now_ms)"
  now=$(( now / 1000 ))

  # Check cooldown
  if [[ -f "${state_file}" ]]; then
    local last_alert
    last_alert="$(cat "${state_file}")"
    if [[ $(( now - last_alert )) -lt "${ALERT_COOLDOWN}" ]]; then
      ab::log::debug "Alert suppressed for ${name} (cooldown)"
      return 0
    fi
  fi

  # Send alert
  ab::notify::error "Service ${status}: ${name}" "${message}"
  ab::log::error "${message}"
  echo "${now}" > "${state_file}"
}

# ── Main monitoring loop ───────────────────────────────────────────────────────
check_all_services() {
  local passed=0 failed=0

  while IFS='|' read -r name type target expected; do
    [[ -z "${name}" || "${name}" =~ ^# ]] && continue

    local ok=false
    case "${type}" in
      http)    check_http    "${name}" "${target}" "${expected}" && ok=true ;;
      tcp)     check_tcp     "${name}" "${target}"               && ok=true ;;
      process) check_process "${name}" "${target}"               && ok=true ;;
      *)       ab::log::warn "Unknown check type: ${type}" ;;
    esac

    if "${ok}"; then
      ab::log::success "  ✔ ${name}"
      rm -f "${STATE_DIR}/${name}.down"
      passed=$(( passed + 1 ))
    else
      ab::log::error "  ✖ ${name} [${type}: ${target}]"
      if [[ ! -f "${STATE_DIR}/${name}.down" ]]; then
        touch "${STATE_DIR}/${name}.down"
        send_alert "${name}" "DOWN" "Service ${name} is not responding (${type}: ${target})"
      fi
      failed=$(( failed + 1 ))
    fi

  done < "${SERVICES_FILE}"

  ab::log::info "Monitor pass: ${passed} OK, ${failed} FAILED"
  return "${failed}"
}

ab::log::section "Service Monitor"
ab::log::field "Config" "${SERVICES_FILE}"
ab::log::field "Cooldown" "${ALERT_COOLDOWN}s"

check_all_services
```

---

## Example 3: Log Aggregator

```bash
#!/usr/bin/env bash
# scripts/log-aggregator.sh — Aggregate logs and detect patterns
set -euo pipefail
source astrabash.sh
ab::import log watch notify time

LOG_DIR="${LOG_DIR:-/var/log}"
PATTERNS_FILE="${1:-/etc/astrabash/alert-patterns.conf}"
# Patterns file format: LEVEL|REGEX|DESCRIPTION
# error|FATAL|Fatal error detected
# warn|OOM|Out-of-memory condition
# error|Connection refused|Database connection issue

declare -A PATTERN_COUNTS

check_log_line() {
  local line="$1"

  while IFS='|' read -r level pattern description; do
    [[ -z "${pattern}" || "${pattern}" =~ ^# ]] && continue

    if echo "${line}" | grep -qE "${pattern}"; then
      PATTERN_COUNTS["${pattern}"]=$(( ${PATTERN_COUNTS["${pattern}"]:-0} + 1 ))

      case "${level}" in
        error) ab::notify::error "${description}" "${line:0:100}" ;;
        warn)  ab::notify::warn  "${description}" "${line:0:100}" ;;
      esac
      ab::log::"${level}" "[MATCH:${pattern}] ${line:0:150}"
    fi
  done < "${PATTERNS_FILE}"
}

ab::log::section "Log Aggregator"
ab::log::field "Directory" "${LOG_DIR}"
ab::log::field "Patterns"  "${PATTERNS_FILE}"

# Watch all *.log files
ab::watch::dirs "${LOG_DIR}" "*.log" check_log_line
```

---

## See Also

- [watch module](../api/modules/watch.md) — file and directory watching
- [net module](../api/modules/net.md) — connectivity checks
- [notify module](../api/modules/notify.md) — desktop/system notifications
- [http module](../api/modules/http.md) — HTTP health checks
