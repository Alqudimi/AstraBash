#!/usr/bin/env bash
# Manifest: os — Extended OS and platform utilities

AB_MODULE_ID="os"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Extended OS utilities: distro detection, package managers, system info, init systems"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("sys" "str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("os" "system" "platform" "linux" "macos")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::os::name"
  "ab::os::version"
  "ab::os::codename"
  "ab::os::family"
  "ab::os::arch"
  "ab::os::kernel_version"
  "ab::os::is_linux"
  "ab::os::is_macos"
  "ab::os::is_windows"
  "ab::os::is_wsl"
  "ab::os::is_container"
  "ab::os::is_docker"
  "ab::os::is_podman"
  "ab::os::is_ci"
  "ab::os::ci_name"
  "ab::os::distro"
  "ab::os::distro_id"
  "ab::os::distro_version"
  "ab::os::package_manager"
  "ab::os::pkg_install"
  "ab::os::pkg_update"
  "ab::os::pkg_installed"
  "ab::os::pkg_search"
  "ab::os::init_system"
  "ab::os::service_manager"
  "ab::os::total_memory"
  "ab::os::free_memory"
  "ab::os::cpu_cores"
  "ab::os::cpu_model"
  "ab::os::disk_info"
  "ab::os::has_systemd"
  "ab::os::has_brew"
  "ab::os::has_snap"
  "ab::os::has_flatpak"
  "ab::os::env_type"
  "ab::os::user"
  "ab::os::home"
  "ab::os::shell"
  "ab::os::terminal"
)
