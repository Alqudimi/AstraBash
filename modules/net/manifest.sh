#!/usr/bin/env bash
# Manifest: net — Network utility module

AB_MODULE_ID="net"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Network utilities: IP, DNS, ports, ping, SSH, sockets, interfaces"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("http")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("network" "ip" "dns" "ssh")
AB_MODULE_CAPABILITIES=("http" "ssh" "port_check")
AB_MODULE_EXPORTS=(
  "ab::net::my_ip"
  "ab::net::public_ip"
  "ab::net::interfaces"
  "ab::net::ip_of"
  "ab::net::hostname"
  "ab::net::dns_lookup"
  "ab::net::dns_reverse"
  "ab::net::is_reachable"
  "ab::net::ping"
  "ab::net::port_open"
  "ab::net::port_scan"
  "ab::net::wait_for_port"
  "ab::net::ssh_exec"
  "ab::net::ssh_copy"
  "ab::net::sftp_put"
  "ab::net::sftp_get"
  "ab::net::socket_connect"
  "ab::net::socket_listen"
  "ab::net::parse_url"
  "ab::net::build_url"
  "ab::net::whois"
  "ab::net::traceroute"
  "ab::net::mac_address"
  "ab::net::is_ipv4"
  "ab::net::is_ipv6"
  "ab::net::cidr_contains"
)
