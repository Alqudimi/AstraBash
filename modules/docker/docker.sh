#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: docker — Docker & Container Runtime Integration
# =============================================================================
# Supports Docker and Podman (auto-detected). All operations use the
# detected backend. Graceful degradation when no runtime is available.
# =============================================================================

[[ -n "${_AB_MOD_DOCKER_LOADED:-}" ]] && return 0
readonly _AB_MOD_DOCKER_LOADED=1

# ---------------------------------------------------------------------------
# Backend detection (docker or podman)
# ---------------------------------------------------------------------------
_AB_DOCKER_BACKEND=""

_ab_docker_detect() {
  [[ -n "${_AB_DOCKER_BACKEND}" ]] && return 0
  if command -v docker &>/dev/null && docker info &>/dev/null 2>&1; then
    _AB_DOCKER_BACKEND="docker"
  elif command -v podman &>/dev/null; then
    _AB_DOCKER_BACKEND="podman"
  else
    _AB_DOCKER_BACKEND="none"
  fi
}
_ab_docker_detect

_ab_docker_require() {
  _ab_docker_detect
  if [[ "${_AB_DOCKER_BACKEND}" == "none" ]]; then
    printf '[docker] ERROR: no container runtime found (docker or podman)\n' >&2
    return 1
  fi
}

_ab_docker_run() {
  _ab_docker_detect
  [[ "${_AB_DOCKER_BACKEND}" == "none" ]] && return 1
  "${_AB_DOCKER_BACKEND}" "$@"
}

# ---------------------------------------------------------------------------
# Availability & info
# ---------------------------------------------------------------------------

ab::docker::available() {
  _ab_docker_detect
  [[ "${_AB_DOCKER_BACKEND}" != "none" ]]
}

ab::docker::backend() {
  _ab_docker_detect
  printf '%s' "${_AB_DOCKER_BACKEND}"
}

ab::docker::version() {
  _ab_docker_require || return 1
  _ab_docker_run version --format '{{.Server.Version}}' 2>/dev/null
}

ab::docker::info() {
  _ab_docker_require || return 1
  _ab_docker_run info 2>/dev/null
}

# ---------------------------------------------------------------------------
# Container operations
# ---------------------------------------------------------------------------

ab::docker::ps() {
  _ab_docker_require || return 1
  _ab_docker_run ps "$@" 2>/dev/null
}

ab::docker::ps_all() {
  _ab_docker_require || return 1
  _ab_docker_run ps -a "$@" 2>/dev/null
}

ab::docker::run() {
  _ab_docker_require || return 1
  _ab_docker_run run "$@" 2>&1
}

ab::docker::exec() {
  _ab_docker_require || return 1
  local container="$1"
  shift
  _ab_docker_run exec "${container}" "$@" 2>&1
}

ab::docker::stop() {
  _ab_docker_require || return 1
  _ab_docker_run stop "$@" 2>&1
}

ab::docker::start() {
  _ab_docker_require || return 1
  _ab_docker_run start "$@" 2>&1
}

ab::docker::restart() {
  _ab_docker_require || return 1
  _ab_docker_run restart "$@" 2>&1
}

ab::docker::rm() {
  _ab_docker_require || return 1
  _ab_docker_run rm "$@" 2>&1
}

ab::docker::logs() {
  _ab_docker_require || return 1
  _ab_docker_run logs "$@" 2>&1
}

ab::docker::inspect() {
  _ab_docker_require || return 1
  _ab_docker_run inspect "$@" 2>/dev/null
}

ab::docker::stats() {
  _ab_docker_require || return 1
  _ab_docker_run stats "$@" 2>/dev/null
}

ab::docker::cp() {
  _ab_docker_require || return 1
  _ab_docker_run cp "$@" 2>&1
}

ab::docker::port() {
  _ab_docker_require || return 1
  _ab_docker_run port "$@" 2>/dev/null
}

# Container info helpers
ab::docker::container_id() {
  _ab_docker_require || return 1
  local name="$1"
  _ab_docker_run inspect --format '{{.Id}}' "${name}" 2>/dev/null | cut -c1-12
}

ab::docker::container_ip() {
  _ab_docker_require || return 1
  local name="$1" network="${2:-bridge}"
  _ab_docker_run inspect \
    --format "{{.NetworkSettings.Networks.${network}.IPAddress}}" \
    "${name}" 2>/dev/null
}

ab::docker::container_status() {
  _ab_docker_require || return 1
  local name="$1"
  _ab_docker_run inspect --format '{{.State.Status}}' "${name}" 2>/dev/null
}

ab::docker::is_running() {
  _ab_docker_require || return 1
  local name="$1"
  [[ "$(ab::docker::container_status "${name}")" == "running" ]]
}

# ---------------------------------------------------------------------------
# Image operations
# ---------------------------------------------------------------------------

ab::docker::images() {
  _ab_docker_require || return 1
  _ab_docker_run images "$@" 2>/dev/null
}

ab::docker::pull() {
  _ab_docker_require || return 1
  _ab_docker_run pull "$@" 2>&1
}

ab::docker::push() {
  _ab_docker_require || return 1
  _ab_docker_run push "$@" 2>&1
}

ab::docker::build() {
  _ab_docker_require || return 1
  _ab_docker_run build "$@" 2>&1
}

ab::docker::rmi() {
  _ab_docker_require || return 1
  _ab_docker_run rmi "$@" 2>&1
}

ab::docker::tag() {
  _ab_docker_require || return 1
  _ab_docker_run tag "$@" 2>&1
}

# ---------------------------------------------------------------------------
# Registry
# ---------------------------------------------------------------------------

ab::docker::login() {
  _ab_docker_require || return 1
  _ab_docker_run login "$@" 2>&1
}

ab::docker::logout() {
  _ab_docker_require || return 1
  _ab_docker_run logout "$@" 2>&1
}

# ---------------------------------------------------------------------------
# Volumes
# ---------------------------------------------------------------------------

ab::docker::volume_create() {
  _ab_docker_require || return 1
  _ab_docker_run volume create "$@" 2>&1
}

ab::docker::volume_rm() {
  _ab_docker_require || return 1
  _ab_docker_run volume rm "$@" 2>&1
}

ab::docker::volume_list() {
  _ab_docker_require || return 1
  _ab_docker_run volume ls 2>/dev/null
}

# ---------------------------------------------------------------------------
# Networks
# ---------------------------------------------------------------------------

ab::docker::network_create() {
  _ab_docker_require || return 1
  _ab_docker_run network create "$@" 2>&1
}

ab::docker::network_rm() {
  _ab_docker_require || return 1
  _ab_docker_run network rm "$@" 2>&1
}

ab::docker::network_list() {
  _ab_docker_require || return 1
  _ab_docker_run network ls 2>/dev/null
}

# ---------------------------------------------------------------------------
# Docker Compose
# ---------------------------------------------------------------------------

_ab_compose_cmd() {
  _ab_docker_detect
  if "${_AB_DOCKER_BACKEND}" compose version &>/dev/null 2>&1; then
    printf '%s compose' "${_AB_DOCKER_BACKEND}"
  elif command -v docker-compose &>/dev/null; then
    printf 'docker-compose'
  else
    printf ''
  fi
}

ab::docker::compose_up() {
  local compose_cmd
  compose_cmd="$(_ab_compose_cmd)"
  [[ -z "${compose_cmd}" ]] && {
    printf '[docker] ERROR: docker compose not available\n' >&2
    return 1
  }
  ${compose_cmd} up "$@" 2>&1
}

ab::docker::compose_down() {
  local compose_cmd
  compose_cmd="$(_ab_compose_cmd)"
  [[ -z "${compose_cmd}" ]] && return 1
  ${compose_cmd} down "$@" 2>&1
}

ab::docker::compose_ps() {
  local compose_cmd
  compose_cmd="$(_ab_compose_cmd)"
  [[ -z "${compose_cmd}" ]] && return 1
  ${compose_cmd} ps 2>/dev/null
}

ab::docker::compose_logs() {
  local compose_cmd
  compose_cmd="$(_ab_compose_cmd)"
  [[ -z "${compose_cmd}" ]] && return 1
  ${compose_cmd} logs "$@" 2>&1
}

# ---------------------------------------------------------------------------
# Maintenance
# ---------------------------------------------------------------------------

ab::docker::prune() {
  _ab_docker_require || return 1
  local what="${1:-system}"
  case "${what}" in
    system) _ab_docker_run system prune -f 2>&1 ;;
    containers) _ab_docker_run container prune -f 2>&1 ;;
    images) _ab_docker_run image prune -f 2>&1 ;;
    volumes) _ab_docker_run volume prune -f 2>&1 ;;
    networks) _ab_docker_run network prune -f 2>&1 ;;
    *) _ab_docker_run system prune -f 2>&1 ;;
  esac
}
