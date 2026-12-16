#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: net — Network Utilities
# =============================================================================

[[ -n "${_AB_MOD_NET_LOADED:-}" ]] && return 0
readonly _AB_MOD_NET_LOADED=1

# ---------------------------------------------------------------------------
# IP / Interface
# ---------------------------------------------------------------------------

ab::net::my_ip() {
  # Get primary local IP
  local ip
  # "|| printf ''" (2.3.22 set -e hardening): the tool may be present but the
  # pipeline can still fail (no default route, restricted /proc/net) — the
  # contract is the "unknown" fallback below, never an abort of the caller.
  if command -v ip &>/dev/null; then
    ip="$(ip route get 8.8.8.8 2>/dev/null | awk '/src/ {print $7; exit}' || printf '')"
  elif command -v ifconfig &>/dev/null; then
    ip="$(ifconfig 2>/dev/null | awk '/inet / && !/127.0.0.1/ {print $2; exit}' | head -1 || printf '')"
  fi
  printf '%s' "${ip:-unknown}"
}

ab::net::public_ip() {
  # Try multiple public IP services
  local backends=("https://api.ipify.org" "https://ifconfig.me/ip" "https://icanhazip.com")
  local url
  for url in "${backends[@]}"; do
    local ip
    # "|| printf ''" (2.3.22 set -e hardening): a failed backend request
    # (offline, timeout) must try the NEXT service in the list, not kill the
    # caller via the failed assignment (pipefail propagates http_get's rc).
    ip="$(ab::cap::http_get "${url}" 2>/dev/null | tr -d '[:space:]' || printf '')"
    if ab::net::is_ipv4 "${ip}" || ab::net::is_ipv6 "${ip}"; then
      printf '%s' "${ip}"
      return 0
    fi
  done
  return 1
}

ab::net::interfaces() {
  if command -v ip &>/dev/null; then
    ip -o link show 2>/dev/null | awk -F': ' '{print $2}'
  elif command -v ifconfig &>/dev/null; then
    ifconfig -a 2>/dev/null | awk '/^[a-z]/ {print $1}' | tr -d ':'
  fi
}

ab::net::ip_of() {
  local iface="$1"
  if command -v ip &>/dev/null; then
    ip addr show "${iface}" 2>/dev/null | awk '/inet / {print $2}' | cut -d'/' -f1 | head -1
  elif command -v ifconfig &>/dev/null; then
    ifconfig "${iface}" 2>/dev/null | awk '/inet / {print $2}' | head -1
  fi
}

ab::net::hostname() {
  hostname 2>/dev/null || printf 'unknown'
}

ab::net::mac_address() {
  local iface="${1:-}"
  if command -v ip &>/dev/null; then
    local dev="${iface:-$(ip route get 8.8.8.8 2>/dev/null | awk '/dev/ {print $5; exit}')}"
    ip link show "${dev}" 2>/dev/null | awk '/link\/ether/ {print $2}'
  elif command -v ifconfig &>/dev/null; then
    ifconfig "${iface:-en0}" 2>/dev/null | awk '/ether|HWaddr/ {print $2}' | head -1
  fi
}

# ---------------------------------------------------------------------------
# DNS
# ---------------------------------------------------------------------------

ab::net::dns_lookup() {
  local hostname="$1" type="${2:-A}"
  if command -v dig &>/dev/null; then
    dig +short "${type}" "${hostname}" 2>/dev/null
  elif command -v nslookup &>/dev/null; then
    nslookup "${hostname}" 2>/dev/null | awk '/^Address/ && !/#53/ {print $2}'
  elif command -v host &>/dev/null; then
    host "${hostname}" 2>/dev/null | awk '/has address/ {print $4}'
  else
    getent hosts "${hostname}" 2>/dev/null | awk '{print $1}'
  fi
}

ab::net::dns_reverse() {
  local ip="$1"
  if command -v dig &>/dev/null; then
    dig +short -x "${ip}" 2>/dev/null
  elif command -v host &>/dev/null; then
    host "${ip}" 2>/dev/null | awk '{print $NF}'
  else
    nslookup "${ip}" 2>/dev/null | awk '/name =/ {print $NF}'
  fi
}

# ---------------------------------------------------------------------------
# Reachability
# ---------------------------------------------------------------------------

ab::net::is_reachable() {
  local host="$1" timeout="${2:-3}"
  ping -c 1 -W "${timeout}" "${host}" &>/dev/null
}

ab::net::ping() {
  local host="$1" count="${2:-4}"
  ping -c "${count}" "${host}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Ports
# ---------------------------------------------------------------------------

ab::net::port_open() {
  local host="$1" port="$2" timeout="${3:-3}"

  # Argument gates (2.3.22): port and timeout reach both command arguments
  # and (previously) the python3 source template, so a non-integer port
  # either died as "bad substitution" under set -e or, worse, let its text
  # become code. Both are now strict integers; a violation is a clean rc=1
  # WARN, never a crash and never injected source.
  if [[ ! "${port}" =~ ^[0-9]+$ ]]; then
    printf '[net] WARN: port must be an integer, got: %s\n' "${port}" >&2
    return 1
  fi
  if [[ ! "${timeout}" =~ ^[0-9]+$ ]]; then
    printf '[net] WARN: timeout must be an integer, got: %s\n' "${timeout}" >&2
    return 1
  fi

  # set -e hardening: capability::get returns 1 when no backend is
  # registered (e.g. a minimal environment) — that must fall through to the
  # generic /dev/tcp case below, not abort the caller.
  local backend=""
  backend="$(ab::capability::get "port_check" 2>/dev/null || printf '')"

  case "${backend}" in
    nc | ncat)
      nc -z -w "${timeout}" "${host}" "${port}" &>/dev/null
      ;;
    nmap)
      nmap -p "${port}" --open -T4 "${host}" 2>/dev/null | grep -q "open"
      ;;
    python3)
      # INJECTION FIX (2.3.22, canary-reproduced): the host was previously
      # interpolated INTO the Python source ("...connect_ex(('${host}',
      # ${port}))..."), so a host like `127.0.0.1', __import__('os').system(
      # 'cmd'), 'x` executed arbitrary code (scripts/canary_net_inject.sh
      # confirmed a canary file creation on the pre-fix tree). Now the
      # source is a FIXED string and all inputs flow through the
      # environment — data can never become code again, for any host string
      # (IPv6 zones, hostnames, adversarial text alike).
      AB_NET_PROBE_HOST="${host}" \
      AB_NET_PROBE_PORT="${port}" \
      AB_NET_PROBE_TIMEOUT="${timeout}" \
      python3 -c '
import os, socket, sys
host = os.environ.get("AB_NET_PROBE_HOST", "")
try:
    port = int(os.environ.get("AB_NET_PROBE_PORT", ""))
    timeout = float(os.environ.get("AB_NET_PROBE_TIMEOUT", "3"))
except ValueError:
    sys.exit(2)
s = socket.socket()
s.settimeout(timeout)
sys.exit(0 if s.connect_ex((host, port)) == 0 else 1)
' 2>/dev/null
      ;;
    *)
      (echo >/dev/tcp/"${host}"/"${port}") 2>/dev/null
      ;;
  esac
}

ab::net::wait_for_port() {
  local host="$1" port="$2" timeout="${3:-60}"
  local elapsed=0
  while ! ab::net::port_open "${host}" "${port}" 1; do
    sleep 1
    elapsed=$((elapsed + 1))
    if ((elapsed >= timeout)); then
      ab::error::throw "${AB_ERR_NET_TIMEOUT}" "Port ${host}:${port} not open after ${timeout}s"
      return 1
    fi
  done
}

ab::net::port_scan() {
  local host="$1"
  shift
  local ports=("$@")
  local port
  for port in "${ports[@]}"; do
    if ab::net::port_open "${host}" "${port}" 1; then
      printf '%d OPEN\n' "${port}"
    else
      printf '%d closed\n' "${port}"
    fi
  done
}

# ---------------------------------------------------------------------------
# SSH
# ---------------------------------------------------------------------------

ab::net::ssh_exec() {
  local user_host="$1"
  shift
  local opts=(-o StrictHostKeyChecking=no -o ConnectTimeout=10)
  ssh "${opts[@]}" "${user_host}" "$@"
}

ab::net::ssh_copy() {
  local src="$1" user_host="$2" dst="$3"
  local opts=(-o StrictHostKeyChecking=no)
  scp "${opts[@]}" "${src}" "${user_host}:${dst}"
}

ab::net::sftp_put() {
  local local_path="$1" user_host="$2" remote_path="$3"
  local opts=(-o StrictHostKeyChecking=no)
  sftp "${opts[@]}" "${user_host}" <<<"put ${local_path} ${remote_path}"
}

ab::net::sftp_get() {
  local user_host="$1" remote_path="$2" local_path="$3"
  local opts=(-o StrictHostKeyChecking=no)
  sftp "${opts[@]}" "${user_host}" <<<"get ${remote_path} ${local_path}"
}

# ---------------------------------------------------------------------------
# URL parsing (pure shell)
# ---------------------------------------------------------------------------

ab::net::parse_url() {
  local url="$1" field="${2:-}"
  local proto="${url%%://*}"
  local rest="${url#*://}"
  local userinfo="" host_port="" path=""

  if [[ "${rest}" == *"@"* ]]; then
    userinfo="${rest%%@*}"
    rest="${rest#*@}"
  fi

  if [[ "${rest}" == *"/"* ]]; then
    host_port="${rest%%/*}"
    path="/${rest#*/}"
  else
    host_port="${rest}"
    path="/"
  fi

  local host="${host_port%%:*}"
  local port="${host_port##*:}"
  [[ "${port}" == "${host}" ]] && port=""

  case "${field}" in
    proto | scheme) printf '%s' "${proto}" ;;
    host) printf '%s' "${host}" ;;
    port) printf '%s' "${port}" ;;
    path) printf '%s' "${path}" ;;
    userinfo) printf '%s' "${userinfo}" ;;
    *)
      printf 'proto=%s host=%s port=%s path=%s userinfo=%s\n' \
        "${proto}" "${host}" "${port}" "${path}" "${userinfo}"
      ;;
  esac
}

ab::net::build_url() {
  local proto="${1:-https}" host="$2" port="${3:-}" path="${4:-/}"
  if [[ -n "${port}" ]]; then
    printf '%s://%s:%s%s' "${proto}" "${host}" "${port}" "${path}"
  else
    printf '%s://%s%s' "${proto}" "${host}" "${path}"
  fi
}

# ---------------------------------------------------------------------------
# Validation (pure shell — zero subprocesses)
# ---------------------------------------------------------------------------

ab::net::is_ipv4() {
  local ip="$1"
  [[ "${ip}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.'
  local -a parts
  read -ra parts <<<"${ip}"
  local p
  for p in "${parts[@]}"; do
    ((p > 255)) && return 1
  done
  return 0
}

ab::net::is_ipv6() {
  [[ "$1" =~ ^([0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}$ ]]
}

ab::net::cidr_contains() {
  local cidr="$1" ip="$2"
  local network="${cidr%%/*}" prefix="${cidr##*/}"
  command -v python3 &>/dev/null || { return 1; }
  python3 -c "
import ipaddress, sys
sys.exit(0 if ipaddress.ip_address('${ip}') in ipaddress.ip_network('${cidr}', strict=False) else 1)
" 2>/dev/null
}

ab::net::whois() {
  command -v whois &>/dev/null || {
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "whois"
    return 1
  }
  whois "$1" 2>/dev/null
}

ab::net::traceroute() {
  if command -v traceroute &>/dev/null; then
    traceroute "$1" 2>/dev/null
  elif command -v tracert &>/dev/null; then
    tracert "$1" 2>/dev/null
  else
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "traceroute"
    return 1
  fi
}

# ---------------------------------------------------------------------------
# Socket
# ---------------------------------------------------------------------------

ab::net::socket_connect() {
  local host="$1" port="$2"
  if command -v nc &>/dev/null; then
    nc "${host}" "${port}"
  else
    (
      exec 3<>/dev/tcp/"${host}"/"${port}"
      cat <&3
    )
  fi
}

ab::net::socket_listen() {
  local port="$1"
  ab::error::require_cmd "nc"
  nc -l -p "${port}"
}
