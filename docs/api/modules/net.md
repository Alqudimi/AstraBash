# net — Network Utilities

The `net` module provides network connectivity checking, DNS resolution, port scanning, interface inspection, and IP address manipulation.

```bash
ab::import net
```

---

## Connectivity

### `ab::net::is_online`

Exit 0 if the system has internet connectivity.

```bash
ab::net::is_online || ab::log::fatal "No internet connection"
```

### `ab::net::is_reachable HOST [PORT] [TIMEOUT]`

Exit 0 if the host is reachable. Checks TCP connectivity if PORT is given.

```bash
ab::net::is_reachable google.com              # ICMP ping
ab::net::is_reachable db.internal 5432 5      # TCP to port 5432, 5s timeout
ab::net::is_reachable api.example.com 443     # HTTPS port check
```

### `ab::net::wait_for_host HOST [PORT] [TIMEOUT]`

Block until host is reachable, or timeout (default: 60s).

```bash
ab::net::wait_for_host db.internal 5432 120
ab::log::info "Database is ready"
```

### `ab::net::ping HOST [COUNT]`

Ping a host and print statistics.

```bash
ab::net::ping google.com 4
```

### `ab::net::latency HOST`

Print round-trip time to a host in milliseconds.

```bash
LAT="$(ab::net::latency 8.8.8.8)"
ab::log::info "Latency to 8.8.8.8: ${LAT}ms"
```

---

## DNS

### `ab::net::resolve HOST`

Print IP address(es) for a hostname.

```bash
IP="$(ab::net::resolve api.example.com)"
IPS="$(ab::net::resolve api.example.com)"   # may return multiple lines
```

### `ab::net::resolve_ipv4 HOST`

Print only IPv4 address(es).

```bash
IPV4="$(ab::net::resolve_ipv4 example.com)"
```

### `ab::net::resolve_ipv6 HOST`

Print only IPv6 address(es).

### `ab::net::reverse_resolve IP`

Reverse DNS lookup: IP → hostname.

```bash
HOST="$(ab::net::reverse_resolve 8.8.8.8)"
```

### `ab::net::mx_records DOMAIN`

Print MX records for a domain.

```bash
ab::net::mx_records example.com
```

### `ab::net::txt_records DOMAIN`

Print TXT records.

```bash
ab::net::txt_records example.com
```

---

## Port Operations

### `ab::net::port_open HOST PORT [TIMEOUT]`

Exit 0 if `HOST:PORT` accepts a connection. Backend is auto-detected
(`nc` → `nmap` → `python3` → bash `/dev/tcp`). Since 2.3.22 the python3
backend passes host/port/timeout through environment variables — the
interpreter source is a fixed string, so a crafted host string can never
be executed as code (the host was previously interpolated into the Python
source, a confirmed code-injection surface; see CHANGELOG 2.3.22). `PORT`
and `TIMEOUT` must be integers — violations answer a clean rc=1 with a
`[net] WARN` on stderr. A missing port-check backend falls through to the
generic `/dev/tcp` probe instead of aborting under `set -e`.

```bash
ab::net::port_open 127.0.0.1 8080 && ab::log::info "Server already running on :8080"
ab::net::port_open "db.internal.example" 5432 5 || ab::log::fatal "Postgres not reachable"
ab::net::port_open "db.internal.example" not-a-port 5; # rc=1 + [net] WARN (no crash)
```

### `ab::net::port_available PORT`

Exit 0 if the port is NOT in use (available to bind).

```bash
ab::net::port_available 8080 || ab::log::fatal "Port 8080 is already in use"
```

### `ab::net::find_free_port [MIN] [MAX]`

Find and print an available port in the range [MIN, MAX]. Default: 8000–9000.

```bash
PORT="$(ab::net::find_free_port)"
PORT="$(ab::net::find_free_port 3000 4000)"
```

### `ab::net::port_pid PORT`

Print the PID of the process listening on a port.

```bash
PID="$(ab::net::port_pid 8080)"
ab::log::info "Port 8080 held by PID ${PID}"
```

### `ab::net::scan_ports HOST PORTS...`

Check which ports are open on a host.

```bash
ab::net::scan_ports example.com 80 443 22 8080
# → 80   open
#   443  open
#   22   open
#   8080 closed
```

---

## Network Interfaces

### `ab::net::interfaces`

List network interface names.

```bash
ab::net::interfaces
# → lo eth0 wlan0
```

### `ab::net::if_ip INTERFACE`

Print the IP address of an interface.

```bash
ETH_IP="$(ab::net::if_ip eth0)"
```

### `ab::net::if_mac INTERFACE`

Print the MAC address of an interface.

```bash
MAC="$(ab::net::if_mac eth0)"
```

### `ab::net::if_is_up INTERFACE`

Exit 0 if interface is up.

```bash
ab::net::if_is_up eth0 || ab::log::warn "eth0 is down"
```

### `ab::net::public_ip`

Print the public (external) IP address.

```bash
PUBLIC_IP="$(ab::net::public_ip)"
ab::log::info "Public IP: ${PUBLIC_IP}"
```

### `ab::net::local_ip`

Print the primary local IP address (best non-loopback).

```bash
LOCAL_IP="$(ab::net::local_ip)"
```

---

## IP Address Utilities

### `ab::net::ip_valid IP`

Exit 0 if string is a valid IPv4 or IPv6 address.

```bash
ab::net::ip_valid "192.168.1.1"   # → exit 0
ab::net::ip_valid "not-an-ip"     # → exit 1
```

### `ab::net::is_ipv4 STRING`

Exit 0 if valid IPv4.

### `ab::net::is_ipv6 STRING`

Exit 0 if valid IPv6.

### `ab::net::ip_in_cidr IP CIDR`

Exit 0 if IP is within the CIDR range.

```bash
ab::net::ip_in_cidr "10.0.1.100" "10.0.0.0/16"   # → exit 0
ab::net::ip_in_cidr "192.168.1.1" "10.0.0.0/8"   # → exit 1
```

### `ab::net::cidr_to_range CIDR`

Print the first and last IP of a CIDR block.

```bash
ab::net::cidr_to_range "192.168.1.0/24"
# → 192.168.1.0 192.168.1.255
```

---

## URL Utilities

### `ab::net::url_encode STRING`

Percent-encode a string for use in a URL.

```bash
QUERY="$(ab::net::url_encode "hello world & more")"
# → hello%20world%20%26%20more
```

### `ab::net::url_decode STRING`

Decode a percent-encoded string.

```bash
ab::net::url_decode "hello%20world"   # → hello world
```

### `ab::net::url_parse URL`

Parse a URL into components. Prints `SCHEME HOST PORT PATH QUERY FRAGMENT`.

```bash
read -r SCHEME HOST PORT PATH QUERY FRAG <<< \
  "$(ab::net::url_parse "https://api.example.com:8443/v1/data?key=val#section")"
```

---

## Production Example: Service Discovery & Health

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import net log format

SERVICES=(
  "api:api.internal:8080"
  "db:postgres.internal:5432"
  "cache:redis.internal:6379"
  "queue:rabbitmq.internal:5672"
)

ab::log::info "── Service Connectivity Check ──"

HEALTHY=0
UNHEALTHY=0

for entry in "${SERVICES[@]}"; do
  IFS=':' read -r name host port <<< "${entry}"

  if ab::net::is_reachable "${host}" "${port}" 3; then
    LATENCY="$(ab::net::latency "${host}")"
    ab::log::info "  ✔ ${name} (${host}:${port}) — ${LATENCY}ms"
    HEALTHY=$(( HEALTHY + 1 ))
  else
    ab::log::error "  ✖ ${name} (${host}:${port}) — UNREACHABLE"
    UNHEALTHY=$(( UNHEALTHY + 1 ))
  fi
done

ab::log::info "Healthy: ${HEALTHY}  Unhealthy: ${UNHEALTHY}"

[[ "${UNHEALTHY}" -eq 0 ]] || exit 1
```

---

## See Also

- [http module](../index.md#http) — HTTP client for web requests
- [retry module](retry.md) — retry logic for flaky connections
- [proc module](proc.md) — process management (kill port holders)
