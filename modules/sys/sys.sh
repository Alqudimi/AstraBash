#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: sys — System Information
# =============================================================================

[[ -n "${_AB_MOD_SYS_LOADED:-}" ]] && return 0
readonly _AB_MOD_SYS_LOADED=1

# ---------------------------------------------------------------------------
# OS detection (cached)
# ---------------------------------------------------------------------------

ab::sys::os() {
  local cache_key="sys.os"
  if ab::registry::cache_has "${cache_key}"; then
    ab::registry::cache_get "${cache_key}"
    return
  fi
  local os
  case "$(uname -s 2>/dev/null)" in
    Linux*) os="linux" ;;
    Darwin*) os="macos" ;;
    MINGW* | MSYS* | CYGWIN*) os="windows" ;;
    FreeBSD*) os="freebsd" ;;
    *) os="unknown" ;;
  esac
  ab::registry::cache_set "${cache_key}" "${os}" 0
  printf '%s' "${os}"
}

ab::sys::os_family() {
  local os
  os="$(ab::sys::os)"
  case "${os}" in
    linux | freebsd) printf 'unix' ;;
    macos) printf 'unix' ;;
    windows) printf 'windows' ;;
    *) printf 'unknown' ;;
  esac
}

ab::sys::os_version() {
  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    source /etc/os-release 2>/dev/null
    printf '%s' "${PRETTY_NAME:-${NAME:-unknown}}"
  elif command -v sw_vers &>/dev/null; then
    sw_vers -productVersion 2>/dev/null
  else
    uname -r 2>/dev/null
  fi
}

ab::sys::arch() {
  uname -m 2>/dev/null
}

ab::sys::hostname() {
  hostname 2>/dev/null || printf 'unknown'
}

ab::sys::kernel() {
  uname -r 2>/dev/null
}

# ---------------------------------------------------------------------------
# Hardware info (cached)
# ---------------------------------------------------------------------------

ab::sys::cpu_count() {
  local cache_key="sys.cpu_count"
  ab::registry::cache_has "${cache_key}" && {
    ab::registry::cache_get "${cache_key}"
    return
  }
  local n
  if [[ -f /proc/cpuinfo ]]; then
    n="$(grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)"
  elif command -v sysctl &>/dev/null; then
    n="$(sysctl -n hw.ncpu 2>/dev/null || echo 1)"
  else
    n=1
  fi
  ab::registry::cache_set "${cache_key}" "${n}" 300
  printf '%d' "${n}"
}

ab::sys::cpu_model() {
  if [[ -f /proc/cpuinfo ]]; then
    grep 'model name' /proc/cpuinfo 2>/dev/null | head -1 | sed 's/.*: //'
  elif command -v sysctl &>/dev/null; then
    sysctl -n machdep.cpu.brand_string 2>/dev/null
  else
    printf 'unknown'
  fi
}

ab::sys::memory_total() {
  if [[ -f /proc/meminfo ]]; then
    awk '/MemTotal/ {printf "%d", $2*1024}' /proc/meminfo
  elif command -v sysctl &>/dev/null; then
    sysctl -n hw.memsize 2>/dev/null
  else
    printf '0'
  fi
}

ab::sys::memory_free() {
  if [[ -f /proc/meminfo ]]; then
    awk '/MemAvailable/ {printf "%d", $2*1024}' /proc/meminfo
  else
    printf '0'
  fi
}

ab::sys::memory_used_pct() {
  local total free
  total="$(ab::sys::memory_total)"
  free="$(ab::sys::memory_free)"
  ((total > 0)) || {
    printf '0'
    return
  }
  awk "BEGIN { printf \"%.1f\", (1 - ${free}/${total}) * 100 }"
}

ab::sys::disk_total() {
  local path="${1:-/}"
  df -B1 "${path}" 2>/dev/null | awk 'NR==2 {print $2}'
}

ab::sys::disk_free() {
  local path="${1:-/}"
  df -B1 "${path}" 2>/dev/null | awk 'NR==2 {print $4}'
}

ab::sys::disk_used_pct() {
  local path="${1:-/}"
  df "${path}" 2>/dev/null | awk 'NR==2 {gsub(/%/,""); print $5}'
}

ab::sys::uptime() {
  if [[ -f /proc/uptime ]]; then
    local secs
    secs="$(awk '{print int($1)}' /proc/uptime)"
    local days=$((secs / 86400))
    local hours=$(((secs % 86400) / 3600))
    local mins=$(((secs % 3600) / 60))
    printf '%dd %dh %dm' "${days}" "${hours}" "${mins}"
  else
    uptime 2>/dev/null | sed 's/.*up \([^,]*\),.*/\1/'
  fi
}

ab::sys::load_avg() {
  if [[ -f /proc/loadavg ]]; then
    cut -d' ' -f1-3 /proc/loadavg
  else
    uptime 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | paste -sd ' '
  fi
}

# ---------------------------------------------------------------------------
# Identity
# ---------------------------------------------------------------------------

ab::sys::whoami() {
  id -un 2>/dev/null || whoami 2>/dev/null || printf 'unknown'
}

ab::sys::is_root() {
  [[ "$(id -u)" == "0" ]]
}

ab::sys::temp_dir() {
  printf '%s' "${TMPDIR:-/tmp}"
}

# ---------------------------------------------------------------------------
# Environment detection
# ---------------------------------------------------------------------------

ab::sys::is_container() {
  [[ -f /.dockerenv ]] ||
    [[ -f /run/.containerenv ]] ||
    (grep -q 'docker\|lxc\|kubepods' /proc/1/cgroup 2>/dev/null)
}

ab::sys::is_mac() {
  [[ "$(ab::sys::os)" == "macos" ]]
}

ab::sys::is_linux() {
  [[ "$(ab::sys::os)" == "linux" ]]
}

ab::sys::is_wsl() {
  [[ -f /proc/version ]] && grep -qi 'microsoft\|wsl' /proc/version 2>/dev/null
}

ab::sys::shell_type() {
  printf '%s' "${AB_SHELL}"
}

ab::sys::shell_version() {
  printf '%s' "${AB_SHELL_VERSION}"
}

ab::sys::env_var() {
  local name="$1" default="${2:-}"
  printf '%s' "${!name:-${default}}"
}

ab::sys::path_contains() {
  local dir="$1"
  [[ ":${PATH}:" == *":${dir}:"* ]]
}

# ---------------------------------------------------------------------------
# Service management (systemd / launchctl / service)
# ---------------------------------------------------------------------------

ab::sys::service_status() {
  local name="$1"
  if command -v systemctl &>/dev/null; then
    systemctl is-active "${name}" 2>/dev/null
  elif command -v service &>/dev/null; then
    service "${name}" status 2>/dev/null | grep -qiE 'running|active' && printf 'active' || printf 'inactive'
  else
    printf 'unknown'
  fi
}

ab::sys::service_start() {
  local name="$1"
  if command -v systemctl &>/dev/null; then
    systemctl start "${name}"
  elif command -v service &>/dev/null; then
    service "${name}" start
  else
    ab::error::throw "${AB_ERR_UNSUPPORTED}" "No service manager available"
  fi
}

ab::sys::service_stop() {
  local name="$1"
  if command -v systemctl &>/dev/null; then
    systemctl stop "${name}"
  elif command -v service &>/dev/null; then
    service "${name}" stop
  else
    ab::error::throw "${AB_ERR_UNSUPPORTED}" "No service manager available"
  fi
}

ab::sys::reboot() { ab::sys::is_root && reboot || sudo reboot; }
ab::sys::shutdown() { ab::sys::is_root && poweroff || sudo poweroff; }
