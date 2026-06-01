# Tutorial 8: Real-World Deployment Automation

Build a complete, production-grade deployment automation system from scratch.

**Time:** ~35 minutes  
**Skill Level:** Advanced  
**Prerequisites:** [Concurrency](04-concurrency.md), [CLI Tools](07-building-cli-tools.md)

---

## What We're Building

A `deploy` script that orchestrates a complete deployment lifecycle:

1. Pre-flight checks (tests, version validation, connectivity)
2. Blue-green environment swap
3. Health check + smoke tests
4. Automatic rollback on failure
5. Post-deploy notifications

---

## Step 1: Project Layout

```
deploy/
  deploy.sh          ← main entry point
  lib/
    checks.sh        ← pre-flight checks
    docker.sh        ← container operations
    health.sh        ← health monitoring
    notify.sh        ← notification helpers
  config/
    staging.conf     ← staging environment
    production.conf  ← production environment
  tests/
    smoke-test.sh    ← post-deploy smoke tests
```

---

## Step 2: Main Entrypoint

```bash
#!/usr/bin/env bash
# deploy/deploy.sh
set -euo pipefail
source astrabash.sh
ab::import cli log time net lock events

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
source "${SCRIPT_DIR}/lib/checks.sh"
source "${SCRIPT_DIR}/lib/docker.sh"
source "${SCRIPT_DIR}/lib/health.sh"
source "${SCRIPT_DIR}/lib/notify.sh"

# ── CLI ─────────────────────────────────────────────────────────────────────
ab::cli::name        "deploy"
ab::cli::description "Blue-green application deployment"
ab::cli::version     "3.0.0"

ab::cli::option "--version|-v"   "Docker image tag to deploy"      "VERSION"
ab::cli::option "--env|-e"       "Target environment"              "DEPLOY_ENV"  "staging"
ab::cli::option "--replicas|-r"  "Number of replicas"              "REPLICAS"    "2"
ab::cli::option "--timeout|-t"   "Deploy timeout in seconds"       "TIMEOUT"     "600"
ab::cli::option "--config|-c"    "Config file"                     "CONFIG_FILE"
ab::cli::flag   "--dry-run|-n"   "Preview without applying changes"
ab::cli::flag   "--skip-tests"   "Skip pre-deploy test run"
ab::cli::flag   "--force"        "Skip confirmation prompts"
ab::cli::flag   "--no-rollback"  "Disable auto-rollback on failure"

ab::cli::require "--version"
ab::cli::validate_enum "--env" "staging" "production" "canary"
ab::cli::validate_integer "--replicas" 1 20
ab::cli::validate_integer "--timeout" 30 3600

ab::cli::example "deploy --version v2.3.0 --env staging"
ab::cli::example "deploy --version v2.3.0 --env production --replicas 5"

ab::cli::parse "$@"

# ── Load config ─────────────────────────────────────────────────────────────
DEPLOY_ENV="$(ab::cli::get --env)"
VERSION="$(ab::cli::get --version)"
REPLICAS="$(ab::cli::get --replicas)"
TIMEOUT="$(ab::cli::get --timeout)"
DRY_RUN="$(ab::cli::flag_set --dry-run && echo 1 || echo 0)"
SKIP_TESTS="$(ab::cli::flag_set --skip-tests && echo 1 || echo 0)"
FORCE="$(ab::cli::flag_set --force && echo 1 || echo 0)"
AUTO_ROLLBACK="$(ab::cli::flag_set --no-rollback && echo 0 || echo 1)"

CONFIG_FILE="$(ab::cli::get_or_default --config "${SCRIPT_DIR}/config/${DEPLOY_ENV}.conf")"
[[ -f "${CONFIG_FILE}" ]] || ab::log::fatal "Config not found: ${CONFIG_FILE}"
source "${CONFIG_FILE}"
```

---

## Step 3: Pre-flight Checks Library

```bash
# deploy/lib/checks.sh

run_preflight_checks() {
  ab::log::section "Pre-Flight Checks"
  local checks_passed=0
  local checks_failed=0

  run_check() {
    local name="$1"
    shift
    printf '  %-45s' "${name}..."
    local output
    if output="$("$@" 2>&1)"; then
      printf ' ✔\n'
      checks_passed=$(( checks_passed + 1 ))
    else
      printf ' ✖\n'
      [[ -n "${output}" ]] && echo "    ${output}" >&2
      checks_failed=$(( checks_failed + 1 ))
    fi
  }

  # Binary dependencies
  run_check "docker CLI available"       which docker
  run_check "kubectl CLI available"      which kubectl
  run_check "jq available"              which jq

  # Cluster connectivity
  run_check "Kubernetes API reachable"  kubectl cluster-info
  run_check "Image registry reachable"  ab::net::is_reachable "${REGISTRY_HOST}" 443 10

  # Image existence
  run_check "Docker image exists"       docker_image_exists "${IMAGE}:${VERSION}"

  # Run tests (unless skipped)
  if [[ "${SKIP_TESTS:-0}" == "0" ]]; then
    run_check "Unit tests passing"      make test
  fi

  # Summarize
  echo ""
  ab::log::field "Passed" "${checks_passed}"
  ab::log::field "Failed" "${checks_failed}"

  if [[ "${checks_failed}" -gt 0 ]]; then
    ab::log::fatal "Pre-flight checks failed — aborting deploy"
  fi

  ab::log::success "All pre-flight checks passed"
}
```

---

## Step 4: Blue-Green Deployment

```bash
# deploy/lib/docker.sh

docker_image_exists() {
  docker manifest inspect "$1" > /dev/null 2>&1
}

get_current_slot() {
  # Returns "blue" or "green"
  kubectl get service "${APP_NAME}" \
    -o jsonpath='{.spec.selector.slot}' 2>/dev/null || echo "blue"
}

get_inactive_slot() {
  local current="$1"
  [[ "${current}" == "blue" ]] && echo "green" || echo "blue"
}

deploy_to_slot() {
  local slot="$1" version="$2" replicas="$3"

  ab::log::info "Deploying ${IMAGE}:${version} to ${slot} slot..."

  kubectl set image "deployment/${APP_NAME}-${slot}" \
    "${APP_NAME}=${IMAGE}:${version}"

  kubectl scale "deployment/${APP_NAME}-${slot}" \
    --replicas="${replicas}"

  # Wait for rollout
  kubectl rollout status "deployment/${APP_NAME}-${slot}" \
    --timeout="${TIMEOUT}s"
}

switch_traffic() {
  local to_slot="$1"
  ab::log::info "Switching traffic to ${to_slot} slot..."
  kubectl patch service "${APP_NAME}" \
    -p "{\"spec\":{\"selector\":{\"slot\":\"${to_slot}\"}}}"
}

scale_down_slot() {
  local slot="$1"
  ab::log::info "Scaling down ${slot} slot..."
  kubectl scale "deployment/${APP_NAME}-${slot}" --replicas=0
}
```

---

## Step 5: Health Check Library

```bash
# deploy/lib/health.sh

wait_for_healthy() {
  local url="$1" timeout="$2"
  local start elapsed

  start="$(ab::time::now_ms)"
  ab::log::info "Waiting for health: ${url}"

  while true; do
    if ab::http::is_ok "${url}" 5; then
      ab::log::success "Service is healthy"
      return 0
    fi

    elapsed=$(( ($(ab::time::now_ms) - start) / 1000 ))
    if [[ "${elapsed}" -ge "${timeout}" ]]; then
      ab::log::error "Health check timeout after ${elapsed}s"
      return 1
    fi

    printf '\r  Waiting... %ds' "${elapsed}"
    sleep 5
  done
}

run_smoke_tests() {
  local base_url="$1"
  ab::log::section "Smoke Tests"

  local pass=0 fail=0

  smoke_test() {
    local name="$1" url="$2" expected="${3:-200}"
    local code
    code="$(ab::http::status_code "${url}" 10)"
    if [[ "${code}" == "${expected}" ]]; then
      ab::log::success "  ✔ ${name}"
      pass=$(( pass + 1 ))
    else
      ab::log::error "  ✖ ${name} (expected ${expected}, got ${code})"
      fail=$(( fail + 1 ))
    fi
  }

  smoke_test "Home page"       "${base_url}/"
  smoke_test "API health"      "${base_url}/api/v1/health"
  smoke_test "Static assets"   "${base_url}/static/app.css"
  smoke_test "404 handling"    "${base_url}/this-should-not-exist" "404"

  ab::log::field "Passed" "${pass}"
  ab::log::field "Failed" "${fail}"

  return "${fail}"
}
```

---

## Step 6: The Main Flow

```bash
# Back in deploy.sh — main orchestration

main() {
  local DEPLOY_START
  DEPLOY_START="$(ab::time::now_ms)"

  ab::log::section "Deploy: ${IMAGE}:${VERSION} → ${DEPLOY_ENV}"
  ab::log::field "Version"   "${VERSION}"
  ab::log::field "Env"       "${DEPLOY_ENV}"
  ab::log::field "Replicas"  "${REPLICAS}"
  ab::log::field "Timeout"   "${TIMEOUT}s"
  ab::log::field "Dry Run"   "$([[ "${DRY_RUN}" == 1 ]] && echo YES || echo no)"

  # Acquire deploy lock (prevents concurrent deploys)
  ab::lock::acquire "deploy-${DEPLOY_ENV}" "${TIMEOUT}" || \
    ab::log::fatal "Another deploy is in progress for ${DEPLOY_ENV}"
  trap 'ab::lock::release "deploy-${DEPLOY_ENV}"' EXIT

  # Pre-flight checks
  run_preflight_checks

  # Confirm production deploys
  if [[ "${DEPLOY_ENV}" == "production" && "${FORCE}" == "0" ]]; then
    ab::prompt::confirm "Deploy v${VERSION} to PRODUCTION?" || exit 0
  fi

  [[ "${DRY_RUN}" == 1 ]] && { ab::log::warn "DRY RUN — stopping here"; exit 0; }

  # Determine slots
  CURRENT_SLOT="$(get_current_slot)"
  TARGET_SLOT="$(get_inactive_slot "${CURRENT_SLOT}")"

  ab::log::info "Current slot: ${CURRENT_SLOT} (live)"
  ab::log::info "Target slot:  ${TARGET_SLOT} (deploying)"

  # Deploy to inactive slot
  ab::log::section "Deploying to ${TARGET_SLOT} slot"
  deploy_to_slot "${TARGET_SLOT}" "${VERSION}" "${REPLICAS}"

  # Health check on inactive slot before switching
  INACTIVE_URL="${BASE_URLS["${TARGET_SLOT}"]}"
  if ! wait_for_healthy "${INACTIVE_URL}/health" "120"; then
    ab::log::error "Health check failed on ${TARGET_SLOT} slot"
    if [[ "${AUTO_ROLLBACK}" == "1" ]]; then
      ab::log::warn "Auto-rollback: reverting ${TARGET_SLOT} to previous version"
      scale_down_slot "${TARGET_SLOT}"
    fi
    notify_failure "${VERSION}" "${DEPLOY_ENV}"
    exit 1
  fi

  # Smoke tests on inactive slot
  if ! run_smoke_tests "${INACTIVE_URL}"; then
    ab::log::error "Smoke tests failed on ${TARGET_SLOT}"
    if [[ "${AUTO_ROLLBACK}" == "1" ]]; then
      scale_down_slot "${TARGET_SLOT}"
    fi
    notify_failure "${VERSION}" "${DEPLOY_ENV}"
    exit 1
  fi

  # Switch traffic
  ab::log::section "Switching Traffic"
  switch_traffic "${TARGET_SLOT}"

  # Final verification on live URL
  wait_for_healthy "${HEALTH_URL}" "60" || {
    ab::log::error "Live health check failed after traffic switch"
    if [[ "${AUTO_ROLLBACK}" == "1" ]]; then
      ab::log::warn "Auto-rollback: switching back to ${CURRENT_SLOT}"
      switch_traffic "${CURRENT_SLOT}"
    fi
    notify_failure "${VERSION}" "${DEPLOY_ENV}"
    exit 1
  }

  # Scale down old slot
  scale_down_slot "${CURRENT_SLOT}"

  # Done!
  TOTAL=$(( ($(ab::time::now_ms) - DEPLOY_START) / 1000 ))

  ab::log::section "Deployment Complete"
  ab::log::field "Version"  "${VERSION}"
  ab::log::field "Slot"     "${TARGET_SLOT} (now live)"
  ab::log::field "Duration" "${TOTAL}s"
  ab::log::success "Deploy successful!"

  notify_success "${VERSION}" "${DEPLOY_ENV}" "${TOTAL}"
}

main
```

---

## What You Learned

- **Full deployment lifecycle** from pre-flight to post-deploy verification
- **Blue-green deployments** for zero-downtime releases
- **Distributed locking** to prevent concurrent deploys
- **Auto-rollback patterns** using events and health checks
- **Parallel health checks** during smoke test phases

---

## Next Steps

- [Parallel Processing Examples](../examples/parallel-processing.md)
- [CI/CD Integration](../../wiki/CI-CD-Integration.md)
- [lock module reference](../api/modules/lock.md)
- [net module reference](../api/modules/net.md)
