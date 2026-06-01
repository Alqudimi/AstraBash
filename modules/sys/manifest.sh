#!/usr/bin/env bash
# Manifest: sys — System information module

AB_MODULE_ID="sys"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="System info: OS, CPU, memory, disk, hostname, users, services"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("system" "os" "hardware")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::sys::os"
  "ab::sys::os_version"
  "ab::sys::os_family"
  "ab::sys::arch"
  "ab::sys::hostname"
  "ab::sys::kernel"
  "ab::sys::cpu_count"
  "ab::sys::cpu_model"
  "ab::sys::memory_total"
  "ab::sys::memory_free"
  "ab::sys::memory_used_pct"
  "ab::sys::disk_total"
  "ab::sys::disk_free"
  "ab::sys::disk_used_pct"
  "ab::sys::uptime"
  "ab::sys::load_avg"
  "ab::sys::whoami"
  "ab::sys::is_root"
  "ab::sys::is_container"
  "ab::sys::is_mac"
  "ab::sys::is_linux"
  "ab::sys::is_wsl"
  "ab::sys::shell_type"
  "ab::sys::shell_version"
  "ab::sys::env_var"
  "ab::sys::path_contains"
  "ab::sys::temp_dir"
  "ab::sys::reboot"
  "ab::sys::shutdown"
  "ab::sys::service_status"
  "ab::sys::service_start"
  "ab::sys::service_stop"
)
