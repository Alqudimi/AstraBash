#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: os — Extended OS & Platform Detection
# =============================================================================
# Provides rich OS/platform information, distro detection, package manager
# abstraction, and CI/container environment detection.
# All results are cached in-memory after first call.
# =============================================================================

[[ -n "${_AB_MOD_OS_LOADED:-}" ]] && return 0
readonly _AB_MOD_OS_LOADED=1

ab::compat::declare_assoc _AB_OS_CACHE

_ab_os_cached() {
  local key="$1"
  if ab::compat::assoc_has _AB_OS_CACHE "${key}"; then
    ab::compat::assoc_get _AB_OS_CACHE "${key}"
    return 0
  fi
  return 1
}

_ab_os_cache_set() {
  ab::compat::assoc_set _AB_OS_CACHE "$1" "$2"
}

# ---------------------------------------------------------------------------
# OS/Kernel detection
# ---------------------------------------------------------------------------

ab::os::name() {
  _ab_os_cached "name" && return 0
  local name
  if [[ -f /etc/os-release ]]; then
    name="$(. /etc/os-release && printf '%s' "${NAME:-}")"
  elif command -v sw_vers &>/dev/null; then
    name="macOS"
  elif [[ -f /etc/redhat-release ]]; then
    # "|| printf ''" (2.3.22 set -e hardening): TOCTOU-safe read — a vanished
    # release file must degrade to the uname fallback path, not abort.
    name="$(cat /etc/redhat-release 2>/dev/null || printf '')"
  else
    name="$(uname -s)"
  fi
  _ab_os_cache_set "name" "${name}"
  printf '%s' "${name}"
}

ab::os::version() {
  _ab_os_cached "version" && return 0
  local ver
  if [[ -f /etc/os-release ]]; then
    ver="$(. /etc/os-release && printf '%s' "${VERSION_ID:-${VERSION:-}}")"
  elif command -v sw_vers &>/dev/null; then
    ver="$(sw_vers -productVersion 2>/dev/null)"
  else
    ver="$(uname -r)"
  fi
  _ab_os_cache_set "version" "${ver}"
  printf '%s' "${ver}"
}

ab::os::codename() {
  _ab_os_cached "codename" && return 0
  local cn=""
  if [[ -f /etc/os-release ]]; then
    cn="$(. /etc/os-release && printf '%s' "${VERSION_CODENAME:-}")"
  fi
  _ab_os_cache_set "codename" "${cn}"
  printf '%s' "${cn}"
}

ab::os::family() {
  _ab_os_cached "family" && return 0
  local family="unknown"
  if ab::os::is_linux; then
    family="linux"
  elif ab::os::is_macos; then
    family="darwin"
  elif [[ "$(uname -s)" == "CYGWIN"* || "$(uname -s)" == "MINGW"* ]]; then
    family="windows"
  fi
  _ab_os_cache_set "family" "${family}"
  printf '%s' "${family}"
}

ab::os::arch() {
  _ab_os_cached "arch" && return 0
  local arch
  arch="$(uname -m 2>/dev/null || printf 'unknown')"
  _ab_os_cache_set "arch" "${arch}"
  printf '%s' "${arch}"
}

ab::os::kernel_version() {
  uname -r 2>/dev/null
}

# ---------------------------------------------------------------------------
# OS type predicates
# ---------------------------------------------------------------------------

ab::os::is_linux() {
  [[ "$(uname -s 2>/dev/null)" == "Linux" ]]
}

ab::os::is_macos() {
  [[ "$(uname -s 2>/dev/null)" == "Darwin" ]]
}

ab::os::is_windows() {
  local s
  s="$(uname -s 2>/dev/null)"
  [[ "${s}" == "CYGWIN"* || "${s}" == "MINGW"* || "${s}" == "MSYS"* ]]
}

ab::os::is_wsl() {
  [[ -f /proc/version ]] && grep -qi "microsoft" /proc/version 2>/dev/null
}

ab::os::is_container() {
  ab::os::is_docker || ab::os::is_podman || [[ -f /.dockerenv ]] ||
    ([[ -f /proc/1/cgroup ]] && grep -q 'docker\|lxc\|container' /proc/1/cgroup 2>/dev/null)
}

ab::os::is_docker() {
  [[ -f /.dockerenv ]] || ([[ -f /proc/1/cgroup ]] && grep -q 'docker' /proc/1/cgroup 2>/dev/null)
}

ab::os::is_podman() {
  [[ -f /run/.containerenv ]] ||
    ([[ -f /proc/1/cgroup ]] && grep -q 'libpod' /proc/1/cgroup 2>/dev/null)
}

# ---------------------------------------------------------------------------
# CI detection
# ---------------------------------------------------------------------------

ab::os::is_ci() {
  [[ -n "${CI:-}" || -n "${CONTINUOUS_INTEGRATION:-}" || -n "${BUILD_ID:-}" ]]
}

ab::os::ci_name() {
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    printf 'GitHub Actions'
    return
  fi
  if [[ -n "${GITLAB_CI:-}" ]]; then
    printf 'GitLab CI'
    return
  fi
  if [[ -n "${TRAVIS:-}" ]]; then
    printf 'Travis CI'
    return
  fi
  if [[ -n "${CIRCLECI:-}" ]]; then
    printf 'CircleCI'
    return
  fi
  if [[ -n "${JENKINS_URL:-}" ]]; then
    printf 'Jenkins'
    return
  fi
  if [[ -n "${BITBUCKET_BUILD_NUMBER:-}" ]]; then
    printf 'Bitbucket'
    return
  fi
  if [[ -n "${DRONE:-}" ]]; then
    printf 'Drone CI'
    return
  fi
  if [[ -n "${BUILDKITE:-}" ]]; then
    printf 'Buildkite'
    return
  fi
  if [[ -n "${CI:-}" ]]; then
    printf 'CI (unknown)'
    return
  fi
  printf 'none'
}

# ---------------------------------------------------------------------------
# Distro detection
# ---------------------------------------------------------------------------

ab::os::distro() {
  _ab_os_cached "distro" && return 0
  local d=""
  if [[ -f /etc/os-release ]]; then
    d="$(. /etc/os-release && printf '%s' "${NAME:-}")"
  elif [[ -f /etc/debian_version ]]; then
    d="Debian"
  elif [[ -f /etc/fedora-release ]]; then
    d="Fedora"
  elif [[ -f /etc/redhat-release ]]; then
    d="RHEL"
  elif [[ -f /etc/arch-release ]]; then
    d="Arch Linux"
  elif command -v sw_vers &>/dev/null; then
    d="macOS"
  else
    d="Unknown"
  fi
  _ab_os_cache_set "distro" "${d}"
  printf '%s' "${d}"
}

ab::os::distro_id() {
  _ab_os_cached "distro_id" && return 0
  local id=""
  if [[ -f /etc/os-release ]]; then
    id="$(. /etc/os-release && printf '%s' "${ID:-}")"
  fi
  _ab_os_cache_set "distro_id" "${id}"
  printf '%s' "${id}"
}

ab::os::distro_version() { ab::os::version; }

# ---------------------------------------------------------------------------
# Package manager detection
# ---------------------------------------------------------------------------

ab::os::package_manager() {
  _ab_os_cached "pkg_mgr" && return 0
  local pm="none"
  if command -v apt-get &>/dev/null; then
    pm="apt"
  elif command -v dnf &>/dev/null; then
    pm="dnf"
  elif command -v yum &>/dev/null; then
    pm="yum"
  elif command -v pacman &>/dev/null; then
    pm="pacman"
  elif command -v zypper &>/dev/null; then
    pm="zypper"
  elif command -v apk &>/dev/null; then
    pm="apk"
  elif command -v brew &>/dev/null; then
    pm="brew"
  elif command -v port &>/dev/null; then
    pm="macports"
  elif command -v choco &>/dev/null; then
    pm="choco"
  fi
  _ab_os_cache_set "pkg_mgr" "${pm}"
  printf '%s' "${pm}"
}

ab::os::pkg_install() {
  local package="$1"
  local pm
  pm="$(ab::os::package_manager)"
  case "${pm}" in
    apt) sudo apt-get install -y "${package}" ;;
    dnf) sudo dnf install -y "${package}" ;;
    yum) sudo yum install -y "${package}" ;;
    pacman) sudo pacman -S --noconfirm "${package}" ;;
    zypper) sudo zypper install -y "${package}" ;;
    apk) sudo apk add "${package}" ;;
    brew) brew install "${package}" ;;
    macports) sudo port install "${package}" ;;
    *)
      printf '[os] ERROR: no supported package manager found\n' >&2
      return 1
      ;;
  esac
}

ab::os::pkg_update() {
  local pm
  pm="$(ab::os::package_manager)"
  case "${pm}" in
    apt) sudo apt-get update ;;
    dnf) sudo dnf update -y ;;
    yum) sudo yum update -y ;;
    pacman) sudo pacman -Syu --noconfirm ;;
    zypper) sudo zypper refresh && sudo zypper update -y ;;
    apk) sudo apk update ;;
    brew) brew update ;;
    *)
      printf '[os] ERROR: no package manager\n' >&2
      return 1
      ;;
  esac
}

ab::os::pkg_installed() {
  local package="$1"
  local pm
  pm="$(ab::os::package_manager)"
  case "${pm}" in
    apt) dpkg -l "${package}" &>/dev/null ;;
    dnf | yum) rpm -q "${package}" &>/dev/null ;;
    pacman) pacman -Qi "${package}" &>/dev/null ;;
    brew) brew list "${package}" &>/dev/null ;;
    apk) apk info -e "${package}" &>/dev/null ;;
    *) command -v "${package}" &>/dev/null ;;
  esac
}

ab::os::pkg_search() {
  local query="$1"
  local pm
  pm="$(ab::os::package_manager)"
  case "${pm}" in
    apt) apt-cache search "${query}" 2>/dev/null ;;
    dnf) dnf search "${query}" 2>/dev/null ;;
    pacman) pacman -Ss "${query}" 2>/dev/null ;;
    brew) brew search "${query}" 2>/dev/null ;;
    *)
      printf '[os] pkg_search: unsupported package manager: %s\n' "${pm}" >&2
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Init / service management
# ---------------------------------------------------------------------------

ab::os::init_system() {
  _ab_os_cached "init" && return 0
  local init="unknown"
  if command -v systemctl &>/dev/null && systemctl --version &>/dev/null 2>&1; then
    init="systemd"
  elif command -v service &>/dev/null && [[ -f /sbin/init ]]; then
    init="sysvinit"
  elif command -v launchctl &>/dev/null; then
    init="launchd"
  elif command -v rc-status &>/dev/null; then
    init="openrc"
  elif command -v runit &>/dev/null; then
    init="runit"
  fi
  _ab_os_cache_set "init" "${init}"
  printf '%s' "${init}"
}

ab::os::service_manager() { ab::os::init_system; }

# ---------------------------------------------------------------------------
# System resources
# ---------------------------------------------------------------------------

ab::os::total_memory() {
  local kb
  if ab::os::is_linux; then
    kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)"
    printf '%d' "$((${kb:-0} * 1024))"
  elif ab::os::is_macos; then
    sysctl -n hw.memsize 2>/dev/null || printf '0'
  else
    printf '0'
  fi
}

ab::os::free_memory() {
  if ab::os::is_linux; then
    local kb
    kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
    printf '%d' "$((${kb:-0} * 1024))"
  elif ab::os::is_macos; then
    vm_stat 2>/dev/null | awk '/Pages free/ {print $3 * 4096}' | tr -d '.'
  else
    printf '0'
  fi
}

ab::os::cpu_cores() {
  local cores
  if ab::os::is_linux; then
    cores="$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || printf '1')"
  elif ab::os::is_macos; then
    cores="$(sysctl -n hw.ncpu 2>/dev/null || printf '1')"
  else
    cores="1"
  fi
  printf '%d' "${cores}"
}

ab::os::cpu_model() {
  if ab::os::is_linux; then
    grep -m1 "model name" /proc/cpuinfo 2>/dev/null | sed 's/.*: //'
  elif ab::os::is_macos; then
    sysctl -n machdep.cpu.brand_string 2>/dev/null
  else
    printf 'unknown'
  fi
}

ab::os::disk_info() {
  local path="${1:-/}"
  df -h "${path}" 2>/dev/null | tail -1
}

# ---------------------------------------------------------------------------
# Tool availability
# ---------------------------------------------------------------------------
ab::os::has_systemd() { command -v systemctl &>/dev/null && systemctl --version &>/dev/null 2>&1; }
ab::os::has_brew() { command -v brew &>/dev/null; }
ab::os::has_snap() { command -v snap &>/dev/null; }
ab::os::has_flatpak() { command -v flatpak &>/dev/null; }

# ---------------------------------------------------------------------------
# Environment info
# ---------------------------------------------------------------------------

ab::os::env_type() {
  if ab::os::is_docker; then
    printf 'docker'
  elif ab::os::is_podman; then
    printf 'podman'
  elif ab::os::is_wsl; then
    printf 'wsl'
  elif ab::os::is_container; then
    printf 'container'
  elif ab::os::is_ci; then
    printf 'ci'
  elif ab::os::is_macos; then
    printf 'macos'
  elif ab::os::is_linux; then
    printf 'linux'
  else
    printf 'unknown'
  fi
}

ab::os::user() { id -un 2>/dev/null || printf "${USER:-unknown}"; }
ab::os::home() { printf '%s' "${HOME:-}"; }
ab::os::shell() { printf '%s' "${SHELL:-unknown}"; }
ab::os::terminal() { printf '%s' "${TERM_PROGRAM:-${TERM:-unknown}}"; }
