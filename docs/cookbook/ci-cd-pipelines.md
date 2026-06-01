# Cookbook: CI/CD Pipelines

Production-grade CI/CD pipeline scripts using AstraBash.

---

## Multi-Stage Build Pipeline

```bash
#!/usr/bin/env bash
# pipeline.sh — Multi-stage build pipeline with parallel execution
set -euo pipefail

source astrabash.sh
ab::import log task fmt time

PIPELINE_START="$(ab::time::now_ms)"

ab::log::section "Build Pipeline — $(ab::time::date)"

# ── Stage 1: Lint (parallel) ──────────────────────────────────────────────────
ab::log::info "Stage 1/4: Linting"
LINT_START="$(ab::time::now_ms)"

ab::task::run_async bash -c 'shellcheck modules/**/*.sh runtime/*.sh 2>&1'
LINT_SC="${_AB_TASK_LAST_ID}"

ab::task::run_async bash -c 'shfmt -d -i 2 modules/**/*.sh runtime/*.sh 2>&1'
LINT_FMT="${_AB_TASK_LAST_ID}"

ab::task::wait "${LINT_SC}"
if [[ "$(ab::task::exit_code "${LINT_SC}")" != "0" ]]; then
  ab::log::error "shellcheck failed:"
  ab::task::output "${LINT_SC}" >&2
  exit 1
fi

ab::task::wait "${LINT_FMT}"
if [[ "$(ab::task::exit_code "${LINT_FMT}")" != "0" ]]; then
  ab::log::error "shfmt check failed:"
  ab::task::output "${LINT_FMT}" >&2
  exit 1
fi

LINT_MS="$(( $(ab::time::now_ms) - LINT_START ))"
ab::log::success "Lint passed in $(ab::time::format_duration_ms "${LINT_MS}")"

# ── Stage 2: Unit Tests (parallel, 4 workers) ─────────────────────────────────
ab::log::info "Stage 2/4: Unit tests"
TEST_START="$(ab::time::now_ms)"

TEST_FILES=()
while IFS= read -r f; do
  TEST_FILES+=("${f}")
done < <(find tests/modules -name 'test_*.sh' | sort)

FAILED=0
PASSED=0
PIDS=()

# Run up to 4 tests in parallel
printf '%s\n' "${TEST_FILES[@]}" | ab::task::run_pool 4 run_test_file

run_test_file() {
  local file="$1"
  if bash "${file}" >/dev/null 2>&1; then
    return 0
  else
    printf 'FAIL: %s\n' "${file}" >&2
    return 1
  fi
}

TEST_MS="$(( $(ab::time::now_ms) - TEST_START ))"
ab::log::success "Tests passed in $(ab::time::format_duration_ms "${TEST_MS}")"

# ── Stage 3: Integration Tests ────────────────────────────────────────────────
ab::log::info "Stage 3/4: Integration tests"
INT_START="$(ab::time::now_ms)"

if ! bash tests/integration/test_health_check.sh; then
  ab::log::fatal "Health check failed"
fi

INT_MS="$(( $(ab::time::now_ms) - INT_START ))"
ab::log::success "Integration tests passed in $(ab::time::format_duration_ms "${INT_MS}")"

# ── Stage 4: Build Release ────────────────────────────────────────────────────
ab::log::info "Stage 4/4: Building release"
BUILD_START="$(ab::time::now_ms)"

make release

BUILD_MS="$(( $(ab::time::now_ms) - BUILD_START ))"
ab::log::success "Release built in $(ab::time::format_duration_ms "${BUILD_MS}")"

# ── Summary ───────────────────────────────────────────────────────────────────
TOTAL_MS="$(( $(ab::time::now_ms) - PIPELINE_START ))"
ab::log::section "Pipeline Complete"
ab::log::info "  Lint:         $(ab::time::format_duration_ms "${LINT_MS}")"
ab::log::info "  Unit tests:   $(ab::time::format_duration_ms "${TEST_MS}")"
ab::log::info "  Integration:  $(ab::time::format_duration_ms "${INT_MS}")"
ab::log::info "  Build:        $(ab::time::format_duration_ms "${BUILD_MS}")"
ab::log::success "Total: $(ab::time::format_duration_ms "${TOTAL_MS}")"
```

---

## Automated Deployment Script

```bash
#!/usr/bin/env bash
# deploy.sh — Zero-downtime rolling deployment
set -euo pipefail

source astrabash.sh
ab::import log cli retry net time

ab::cli::name        "deploy"
ab::cli::version     "1.0.0"
ab::cli::description "Zero-downtime rolling deployment"
ab::cli::option "--env|-e"     "Target environment" "ENV"
ab::cli::option "--version|-v" "Version to deploy"  "VERSION"
ab::cli::option "--timeout|-t" "Health check timeout" "SECS"
ab::cli::flag   "--dry-run"    "Show what would happen"
ab::cli::flag   "--rollback"   "Rollback to previous version"
ab::cli::parse "$@"

ENV="$(ab::cli::get "--env")"
VERSION="$(ab::cli::get "--version")"
TIMEOUT="$(ab::cli::get_or_default "--timeout" "120")"
DRY_RUN="$(ab::cli::flag_set "--dry-run" && echo 1 || echo 0)"
ROLLBACK="$(ab::cli::flag_set "--rollback" && echo 1 || echo 0)"

[[ -z "${ENV}" ]] && ab::log::fatal "Environment is required (--env)"

# Configuration per environment
case "${ENV}" in
  production)
    SERVERS=("web-01.prod.example.com" "web-02.prod.example.com" "web-03.prod.example.com")
    HEALTH_URL="https://api.example.com/health"
    ;;
  staging)
    SERVERS=("web-01.staging.example.com")
    HEALTH_URL="https://staging.example.com/health"
    ;;
  *)
    ab::log::fatal "Unknown environment: ${ENV}"
    ;;
esac

deploy_to_server() {
  local server="$1"
  local version="$2"

  ab::log::info "  → ${server}: deploying ${version}"

  if [[ "${DRY_RUN}" == "1" ]]; then
    ab::log::info "  [dry-run] would deploy ${version} to ${server}"
    return 0
  fi

  # Pull new version
  ssh "${server}" "docker pull myapp:${version}" || {
    ab::log::error "  → ${server}: pull failed"
    return 1
  }

  # Graceful restart
  ssh "${server}" "
    docker stop myapp-current 2>/dev/null || true
    docker rm myapp-current 2>/dev/null || true
    docker run -d --name myapp-current \
      --restart unless-stopped \
      -p 80:8080 \
      -e APP_ENV=${ENV} \
      myapp:${version}
  " || {
    ab::log::error "  → ${server}: restart failed"
    return 1
  }

  # Health check
  ab::retry::run \
    --max "$(( TIMEOUT / 5 ))" \
    --delay 5 \
    --on-retry "ab::log::warn '  → ${server}: waiting for health...'" \
    ab::net::is_reachable "${server}" 80

  ab::log::success "  → ${server}: deployment succeeded"
}

rollback_server() {
  local server="$1"
  ab::log::warn "  → ${server}: rolling back"
  ssh "${server}" "
    docker stop myapp-current 2>/dev/null || true
    docker rm myapp-current 2>/dev/null || true
    docker run -d --name myapp-current \
      --restart unless-stopped \
      -p 80:8080 \
      -e APP_ENV=${ENV} \
      myapp:previous
  " && ab::log::success "  → ${server}: rollback complete"
}

ab::log::section "Deployment: ${VERSION} → ${ENV}"
ab::log::info "Servers: ${#SERVERS[@]}"
ab::log::info "Health URL: ${HEALTH_URL}"

DEPLOYED=0
FAILED_SERVERS=()

for server in "${SERVERS[@]}"; do
  if deploy_to_server "${server}" "${VERSION}"; then
    DEPLOYED=$(( DEPLOYED + 1 ))
    # Pause between servers for rolling deployment
    [[ "${DEPLOYED}" -lt "${#SERVERS[@]}" ]] && sleep 10
  else
    FAILED_SERVERS+=("${server}")
    ab::log::error "Deployment failed on ${server}"
  fi
done

if [[ "${#FAILED_SERVERS[@]}" -gt 0 ]]; then
  ab::log::error "Failed servers: ${FAILED_SERVERS[*]}"
  ab::log::warn "Rolling back all deployed servers..."
  for server in "${SERVERS[@]:0:${DEPLOYED}}"; do
    rollback_server "${server}"
  done
  exit 1
fi

# Final health check
ab::log::info "Running final health check..."
ab::retry::run --max 10 --delay 5 ab::http::get "${HEALTH_URL}"

ab::log::section "Deployment Complete"
ab::log::success "${VERSION} deployed to ${ENV} on ${DEPLOYED}/${#SERVERS[@]} servers"
```

---

## Release Automation

```bash
#!/usr/bin/env bash
# release.sh — Automated release with semver, tagging, and changelog
set -euo pipefail

source astrabash.sh
ab::import log git semver time cli

ab::cli::name "release"
ab::cli::description "Create a new AstraBash release"
ab::cli::option "--type|-t" "Bump type (major|minor|patch)" "TYPE"
ab::cli::flag   "--dry-run" "Preview without making changes"
ab::cli::parse "$@"

TYPE="$(ab::cli::get_or_default "--type" "patch")"
DRY_RUN="$(ab::cli::flag_set "--dry-run" && echo 1 || echo 0)"

# Validate bump type
case "${TYPE}" in
  major|minor|patch) ;;
  *) ab::log::fatal "Invalid type: ${TYPE}. Use: major, minor, patch" ;;
esac

# Pre-checks
ab::git::is_repo       || ab::log::fatal "Not a git repository"
ab::git::is_clean      || ab::log::fatal "Uncommitted changes. Commit or stash first."
BRANCH="$(ab::git::branch)"
[[ "${BRANCH}" == "main" ]] || ab::log::fatal "Must be on main branch (current: ${BRANCH})"

# Get current version
CURRENT_TAG="$(ab::git::last_tag)"
CURRENT="${CURRENT_TAG#v}"
ab::semver::valid "${CURRENT}" || ab::log::fatal "Invalid current version: ${CURRENT}"

# Calculate new version
case "${TYPE}" in
  major) NEW="$(ab::semver::bump_major "${CURRENT}")" ;;
  minor) NEW="$(ab::semver::bump_minor "${CURRENT}")" ;;
  patch) NEW="$(ab::semver::bump_patch "${CURRENT}")" ;;
esac

ab::log::section "Release: v${CURRENT} → v${NEW}"

# Run QA
ab::log::info "Running QA pipeline..."
if [[ "${DRY_RUN}" == "1" ]]; then
  ab::log::info "[dry-run] Would run: make qa"
else
  make qa || ab::log::fatal "QA failed — fix issues before releasing"
fi

if [[ "${DRY_RUN}" == "1" ]]; then
  ab::log::info "[dry-run] Would:"
  ab::log::info "  1. Update version in astrabash.sh to ${NEW}"
  ab::log::info "  2. Update CHANGELOG.md"
  ab::log::info "  3. git commit -m 'chore: bump version to ${NEW}'"
  ab::log::info "  4. git tag v${NEW} -m 'Release v${NEW}'"
  ab::log::info "  5. make release (build dist/)"
  ab::log::info "  6. git push --tags"
  exit 0
fi

# Update version in code
sed -i "s/AB_VERSION=\"${CURRENT}\"/AB_VERSION=\"${NEW}\"/" astrabash.sh
sed -i "s/## \[${CURRENT}\]/## [${NEW}] — $(ab::time::date '%Y-%m-%d')\n\n## [${CURRENT}]/" CHANGELOG.md

# Rebuild generated files
bash bin/ab generate

# Commit and tag
ab::git::add
ab::git::commit "chore: release v${NEW}"
ab::git::tag "v${NEW}" "Release v${NEW}"

# Build release archive
make release

# Push
ab::git::push origin main
ab::git::push origin --tags

ab::log::section "Release Complete"
ab::log::success "v${NEW} released!"
ab::log::info "Archive: dist/astrabash-v${NEW}.tar.gz"
ab::log::info "SHA256: dist/astrabash-v${NEW}.sha256"
```

---

## Environment Parity Check

```bash
#!/usr/bin/env bash
# env-check.sh — Verify all environments have matching configuration
set -euo pipefail

source astrabash.sh
ab::import log http json table

ENVIRONMENTS=("dev" "staging" "production")
ENDPOINT="/api/config/summary"

declare -A CONFIGS

for env in "${ENVIRONMENTS[@]}"; do
  URL="https://${env}.example.com${ENDPOINT}"

  RESPONSE="$(ab::http::get "${URL}" "Authorization: Bearer ${API_TOKEN}")"

  if ! ab::json::validate "${RESPONSE}"; then
    ab::log::error "[${env}] Invalid response"
    continue
  fi

  CONFIGS["${env}:version"]="$(ab::json::get "${RESPONSE}" "version")"
  CONFIGS["${env}:db_schema"]="$(ab::json::get "${RESPONSE}" "database.schema_version")"
  CONFIGS["${env}:feature_flags"]="$(ab::json::get "${RESPONSE}" "features.enabled_count")"
done

# Report
ab::log::section "Environment Parity Report — $(date)"

ab::format::table "Environment" "Version" "DB Schema" "Feature Flags" -- \
  "dev"         "${CONFIGS[dev:version]}"        "${CONFIGS[dev:db_schema]}"        "${CONFIGS[dev:feature_flags]}" \
  "staging"     "${CONFIGS[staging:version]}"    "${CONFIGS[staging:db_schema]}"    "${CONFIGS[staging:feature_flags]}" \
  "production"  "${CONFIGS[production:version]}" "${CONFIGS[production:db_schema]}" "${CONFIGS[production:feature_flags]}"

# Check for mismatches
MISMATCHES=0
if [[ "${CONFIGS[staging:db_schema]}" != "${CONFIGS[production:db_schema]}" ]]; then
  ab::log::warn "DB schema mismatch: staging=${CONFIGS[staging:db_schema]} prod=${CONFIGS[production:db_schema]}"
  MISMATCHES=$(( MISMATCHES + 1 ))
fi

if [[ "${MISMATCHES}" -gt 0 ]]; then
  ab::log::error "Found ${MISMATCHES} environment mismatch(es)"
  exit 1
else
  ab::log::success "All environments are in parity"
fi
```

---

## See Also

- [Parallel Processing Examples](../examples/parallel-processing.md)
- [Deployment Scripts](../examples/deployment-scripts.md)
- [Docker Workflows](../api/modules/docker.md)
- [Retry Module](../api/modules/retry.md)
