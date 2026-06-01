# CI/CD Examples

Real-world CI/CD automation examples built with AstraBash.

---

## Example 1: Full Deployment Pipeline

A complete deploy script with checks, rollback, and notifications:

```bash
#!/usr/bin/env bash
# scripts/deploy.sh — Production deployment pipeline
set -euo pipefail
source astrabash.sh
ab::import cli log net http json time lock mutex

# ── CLI ─────────────────────────────────────────────────────────────────────
ab::cli::name        "deploy"
ab::cli::description "Deploy application to production"
ab::cli::option      "--version|-v"    "Image version to deploy" "VERSION"
ab::cli::option      "--env|-e"        "Target environment"      "ENV"      "staging"
ab::cli::option      "--timeout|-t"    "Deploy timeout (seconds)" "TIMEOUT" "600"
ab::cli::flag        "--dry-run|-n"    "Preview deploy without changes"
ab::cli::flag        "--skip-checks"   "Skip pre-deploy health checks"
ab::cli::flag        "--rollback-on-fail" "Auto-rollback if health check fails"
ab::cli::require     "--version"
ab::cli::validate_enum "--env" "staging" "production"
ab::cli::parse       "$@"

VERSION="$(ab::cli::get --version)"
ENV="$(ab::cli::get --env)"
TIMEOUT="$(ab::cli::get --timeout)"
DRY_RUN="$(ab::cli::flag_set --dry-run && echo 1 || echo 0)"
SKIP_CHECKS="$(ab::cli::flag_set --skip-checks && echo 1 || echo 0)"
AUTO_ROLLBACK="$(ab::cli::flag_set --rollback-on-fail && echo 1 || echo 0)"

# ── Config per environment ───────────────────────────────────────────────────
declare -A ENV_CONFIG=(
  ["staging.api_url"]="https://deploy.staging.example.com"
  ["staging.health_url"]="https://staging.example.com/health"
  ["staging.min_healthy_pods"]="1"
  ["production.api_url"]="https://deploy.prod.example.com"
  ["production.health_url"]="https://www.example.com/health"
  ["production.min_healthy_pods"]="3"
)

API_URL="${ENV_CONFIG["${ENV}.api_url"]}"
HEALTH_URL="${ENV_CONFIG["${ENV}.health_url"]}"
MIN_HEALTHY="${ENV_CONFIG["${ENV}.min_healthy_pods"]}"

# ── Pre-deploy health checks ─────────────────────────────────────────────────
if [[ "${SKIP_CHECKS}" == "0" ]]; then
  ab::log::section "Pre-Deploy Health Checks"

  CHECKS=(
    "Deploy API:${API_URL%/health}/health"
    "Database:${API_URL%/health}/db/health"
    "Cache:${API_URL%/health}/cache/health"
  )

  for check in "${CHECKS[@]}"; do
    IFS=':' read -r name url <<< "${check}"
    printf 'Checking %-25s' "${name}..."
    if ab::http::is_ok "${url}" 10; then
      printf ' ✔\n'
    else
      printf ' ✖\n'
      ab::log::fatal "Pre-deploy check failed: ${name}"
    fi
  done
fi

# ── Deploy ───────────────────────────────────────────────────────────────────
PREVIOUS_VERSION="$(ab::http::get_json "${API_URL}/current" | \
  ab::json::get - "version")" || PREVIOUS_VERSION="unknown"

ab::log::section "Deploying ${VERSION} → ${ENV}"
ab::log::field "Current Version" "${PREVIOUS_VERSION}"
ab::log::field "New Version"     "${VERSION}"
ab::log::field "Environment"     "${ENV}"
ab::log::field "Deploy URL"      "${API_URL}"

if [[ "${DRY_RUN}" == "1" ]]; then
  ab::log::warn "DRY RUN — no changes will be made"
  exit 0
fi

# Use a distributed lock to prevent concurrent deploys
ab::mutex::with "deploy-${ENV}" -- bash -c "
  ab::http::post '${API_URL}/deploy' \\
    '{\"version\":\"${VERSION}\",\"environment\":\"${ENV}\"}' \\
    'Authorization: Bearer ${DEPLOY_TOKEN}' \\
    'Content-Type: application/json'
"

# ── Health check loop ────────────────────────────────────────────────────────
ab::log::section "Watching Deploy Progress"

START="$(ab::time::now_ms)"
DEADLINE=$(( $(ab::time::now_ms) + TIMEOUT * 1000 ))

until ab::http::is_ok "${HEALTH_URL}" 5; do
  NOW="$(ab::time::now_ms)"
  if [[ "${NOW}" -gt "${DEADLINE}" ]]; then
    ab::log::error "Health check timed out after ${TIMEOUT}s"
    if [[ "${AUTO_ROLLBACK}" == "1" ]]; then
      ab::log::warn "AUTO-ROLLBACK: reverting to ${PREVIOUS_VERSION}"
      ab::http::post "${API_URL}/rollback" \
        "{\"version\":\"${PREVIOUS_VERSION}\"}" \
        "Authorization: Bearer ${DEPLOY_TOKEN}"
    fi
    exit 1
  fi
  ELAPSED=$(( (NOW - START) / 1000 ))
  printf '\r  Waiting... %ds elapsed' "${ELAPSED}"
  sleep 5
done

TOTAL=$(( ($(ab::time::now_ms) - START) / 1000 ))
echo ""
ab::log::success "Deploy complete in ${TOTAL}s"
```

---

## Example 2: GitHub Actions Integration Script

```bash
#!/usr/bin/env bash
# scripts/ci-checks.sh — Run in GitHub Actions
set -euo pipefail
source astrabash.sh
ab::import log git time

CI_START="$(ab::time::now_ms)"

ab::log::section "CI Environment"
ab::log::field "Branch"   "${GITHUB_REF_NAME:-unknown}"
ab::log::field "Commit"   "${GITHUB_SHA:-unknown}"
ab::log::field "Actor"    "${GITHUB_ACTOR:-unknown}"
ab::log::field "Workflow" "${GITHUB_WORKFLOW:-unknown}"

# ── Checks ───────────────────────────────────────────────────────────────────
run_check() {
  local name="$1" cmd="$2"
  local start end duration

  printf '%-40s' "  ${name}..."
  start="$(ab::time::now_ms)"

  if eval "${cmd}" > /tmp/check-output.txt 2>&1; then
    end="$(ab::time::now_ms)"
    duration=$(( end - start ))
    printf ' ✔ (%dms)\n' "${duration}"
    return 0
  else
    printf ' ✖\n'
    ab::log::error "  Check failed: ${name}"
    cat /tmp/check-output.txt | head -30 >&2
    return 1
  fi
}

ab::log::section "Running Checks"
FAILURES=0

run_check "ShellCheck Lint"           "make lint"       || FAILURES=$(( FAILURES + 1 ))
run_check "Format Validation"         "make validate"   || FAILURES=$(( FAILURES + 1 ))
run_check "Unit Tests"                "make test"       || FAILURES=$(( FAILURES + 1 ))
run_check "Integration Tests"         "make test-integration" || FAILURES=$(( FAILURES + 1 ))
run_check "Health Check"              "make health"     || FAILURES=$(( FAILURES + 1 ))

# ── Summary ──────────────────────────────────────────────────────────────────
TOTAL_MS=$(( $(ab::time::now_ms) - CI_START ))
TOTAL_S=$(( TOTAL_MS / 1000 ))

ab::log::section "CI Summary"
ab::log::field "Duration"  "${TOTAL_S}s"
ab::log::field "Failures"  "${FAILURES}"

if [[ "${FAILURES}" -eq 0 ]]; then
  ab::log::success "All checks passed"
  exit 0
else
  ab::log::error "${FAILURES} check(s) failed"
  exit 1
fi
```

---

## Example 3: Multi-Stage Release Automation

```bash
#!/usr/bin/env bash
# scripts/release.sh — Cut a new release
set -euo pipefail
source astrabash.sh
ab::import cli log git semver prompt time

ab::cli::name "release"
ab::cli::description "Cut a new AstraBash release"
ab::cli::option "--bump|-b" "Version bump type" "BUMP" "patch"
ab::cli::validate_enum "--bump" "major" "minor" "patch" "prerelease"
ab::cli::flag "--dry-run|-n" "Preview only"
ab::cli::parse "$@"

BUMP="$(ab::cli::get --bump)"
DRY_RUN="$(ab::cli::flag_set --dry-run && echo 1 || echo 0)"

# Current version
CURRENT="$(grep -m1 'AB_VERSION=' astrabash.sh | cut -d'"' -f2)"
NEW="$(ab::semver::bump "${CURRENT}" "${BUMP}")"

ab::log::section "Release Planning"
ab::log::field "Current" "${CURRENT}"
ab::log::field "New"     "${NEW}"
ab::log::field "Bump"    "${BUMP}"
ab::log::field "Dry Run" "$([[ "${DRY_RUN}" == "1" ]] && echo "YES" || echo "no")"

[[ "${DRY_RUN}" == "1" ]] && { ab::log::warn "DRY RUN — exiting"; exit 0; }

ab::prompt::confirm "Release v${NEW}?" || exit 0

ab::log::section "Running Pre-Release Checks"
make qa   # full QA gate

ab::log::section "Creating Release"
# Update version in source
sed -i "s/AB_VERSION=\"${CURRENT}\"/AB_VERSION=\"${NEW}\"/" astrabash.sh
# Build release archives
make release

ab::log::success "Release v${NEW} artifacts created in dist/"
ab::log::info "Next: git tag v${NEW} && git push --tags"
```

---

## See Also

- [CI/CD Integration Wiki](../../wiki/CI-CD-Integration.md)
- [Deployment Examples](deployment-scripts.md)
- [System Administration](system-administration.md)
