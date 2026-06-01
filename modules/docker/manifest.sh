#!/usr/bin/env bash
# Manifest: docker — Docker and container runtime integration

AB_MODULE_ID="docker"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Docker/container integration: images, containers, volumes, networks, compose"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("json" "str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("docker" "container" "devops" "infra")
AB_MODULE_CAPABILITIES=("docker")
AB_MODULE_EXPORTS=(
  "ab::docker::available"
  "ab::docker::backend"
  "ab::docker::version"
  "ab::docker::info"
  "ab::docker::ps"
  "ab::docker::ps_all"
  "ab::docker::images"
  "ab::docker::pull"
  "ab::docker::push"
  "ab::docker::build"
  "ab::docker::run"
  "ab::docker::exec"
  "ab::docker::stop"
  "ab::docker::start"
  "ab::docker::restart"
  "ab::docker::rm"
  "ab::docker::rmi"
  "ab::docker::logs"
  "ab::docker::inspect"
  "ab::docker::stats"
  "ab::docker::container_id"
  "ab::docker::container_ip"
  "ab::docker::container_status"
  "ab::docker::is_running"
  "ab::docker::volume_create"
  "ab::docker::volume_rm"
  "ab::docker::volume_list"
  "ab::docker::network_create"
  "ab::docker::network_rm"
  "ab::docker::network_list"
  "ab::docker::compose_up"
  "ab::docker::compose_down"
  "ab::docker::compose_ps"
  "ab::docker::compose_logs"
  "ab::docker::prune"
  "ab::docker::tag"
  "ab::docker::login"
  "ab::docker::logout"
  "ab::docker::cp"
  "ab::docker::port"
)
