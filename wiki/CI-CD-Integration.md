# CI/CD Integration

> Complete guide to using AstraBash in CI/CD pipelines, configuring optimal boot settings
> for cloud environments, caching generated files, and running AstraBash's own test suite in CI.

---

## Table of Contents

- [Installation in CI](#installation-in-ci)
- [Critical CI Settings](#critical-ci-settings)
- [GitHub Actions Integration](#github-actions-integration)
- [GitLab CI Integration](#gitlab-ci-integration)
- [CircleCI Integration](#circleci-integration)
- [Jenkins Integration](#jenkins-integration)
- [Caching Generated Files](#caching-generated-files)
- [Environment Variables in CI](#environment-variables-in-ci)
- [Running AstraBash's Own Test Suite](#running-astrabash-own-test-suite)
- [Cross-Shell Testing](#cross-shell-testing)
- [Performance Optimization for CI](#performance-optimization-for-ci)
- [Notifications in CI](#notifications-in-ci)
- [Troubleshooting CI Issues](#troubleshooting-ci-issues)

---

## Installation in CI

### Method 1: Direct Clone (Recommended)

```bash
# Install a specific version
git clone --depth=1 --branch=v2.3.0 \
  https://github.com/Alqudimi/AstraBash.git /opt/astrabash

export AB_ROOT_DIR=/opt/astrabash
export PATH="/opt/astrabash/bin:${PATH}"
```

### Method 2: Installer Script

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh) \
  --version v2.3.0 \
  --install-dir /opt/astrabash
```

### Method 3: Vendored in Repository

```bash
# Commit AstraBash as a subdirectory of your project
git subtree add --prefix=vendor/astrabash \
  https://github.com/Alqudimi/AstraBash.git v2.3.0 --squash

# In scripts:
source "${REPO_ROOT}/vendor/astrabash/astrabash.sh"
```

### Verification After Install

```bash
source /opt/astrabash/astrabash.sh
bash bin/ab health --verbose
echo "AstraBash ${AB_VERSION} ready"
```

---

## Critical CI Settings

**Always set these before sourcing in CI:**

```bash
# 1. Use fast boot for CI (avoids slow scan mode)
export AB_BOOT_MODE="${AB_BOOT_MODE:-fast}"

# 2. Disable plugins in test/pipeline scripts
export AB_PLUGINS_ENABLED=0

# 3. Structured logging for CI log parsers
export AB_LOG_LEVEL="${AB_LOG_LEVEL:-INFO}"
export AB_LOG_TIMESTAMPS=1
export AB_LOG_NO_COLOR=1

# 4. If generated files exist, use ultra mode
if [[ -f "generated/manifests.cache" ]]; then
  export AB_BOOT_MODE=ultra
fi

source astrabash.sh
```

**In GitHub Actions, set via `env:`:**

```yaml
env:
  AB_BOOT_MODE: ultra
  AB_PLUGINS_ENABLED: "0"
  AB_LOG_TIMESTAMPS: "1"
  AB_LOG_NO_COLOR: "1"
```

---

## GitHub Actions Integration

### Basic CI Workflow

```yaml
# .github/workflows/ci.yml
name: CI

on:
  push:
    branches: [main, develop]
  pull_request:

jobs:
  test:
    runs-on: ubuntu-latest
    env:
      AB_BOOT_MODE: ultra
      AB_PLUGINS_ENABLED: "0"

    steps:
      - uses: actions/checkout@v4

      # ── Install AstraBash ──────────────────────────────────────────────────
      - name: Install AstraBash
        run: |
          git clone --depth=1 --branch=v2.3.0 \
            https://github.com/Alqudimi/AstraBash.git /opt/astrabash
          echo "AB_ROOT_DIR=/opt/astrabash" >> "${GITHUB_ENV}"
          echo "/opt/astrabash/bin" >> "${GITHUB_PATH}"

      # ── Cache generated files ──────────────────────────────────────────────
      - name: Cache AstraBash generated files
        uses: actions/cache@v4
        id: astrabash-cache
        with:
          path: |
            generated/autoload.map
            generated/manifests.cache
          key: astrabash-${{ hashFiles('modules/**') }}
          restore-keys: astrabash-

      - name: Regenerate if cache miss
        if: steps.astrabash-cache.outputs.cache-hit != 'true'
        run: |
          export AB_BOOT_MODE=scan
          source /opt/astrabash/astrabash.sh || true
          bash bin/ab generate

      # ── Tests ──────────────────────────────────────────────────────────────
      - name: Run test suite
        run: |
          export AB_BOOT_MODE=ultra
          export AB_PLUGINS_ENABLED=0
          source /opt/astrabash/astrabash.sh
          make test

      - name: Health gate
        run: |
          source /opt/astrabash/astrabash.sh
          make test-health
```

### Full QA Pipeline (for AstraBash contributors)

```yaml
# .github/workflows/qa.yml
name: QA Pipeline

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install ShellCheck
        run: sudo apt-get install -y shellcheck
      - name: ShellCheck
        run: make lint

  format:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install shfmt
        run: |
          curl -sSfL https://github.com/mvdan/sh/releases/latest/download/shfmt_linux_amd64 \
            -o /usr/local/bin/shfmt && chmod +x /usr/local/bin/shfmt
      - name: Format check
        run: make fmt-check

  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Validate manifests
        run: bash bin/ab validate

  test-bash:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        bash-version: ["4.4", "5.0", "5.1", "5.2"]
    steps:
      - uses: actions/checkout@v4
      - name: Install Bash ${{ matrix.bash-version }}
        run: |
          sudo add-apt-repository ppa:ubuntu-toolchain-r/test -y
          sudo apt-get update -q
          sudo apt-get install -y "bash"
      - name: Run tests on Bash ${{ matrix.bash-version }}
        run: |
          export AB_BOOT_MODE=fast
          export AB_PLUGINS_ENABLED=0
          make test

  test-zsh:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install Zsh
        run: sudo apt-get install -y zsh
      - name: Run tests on Zsh
        run: |
          export AB_BOOT_MODE=fast
          export AB_PLUGINS_ENABLED=0
          zsh tests/run_all.sh

  health:
    runs-on: ubuntu-latest
    needs: [test-bash]
    steps:
      - uses: actions/checkout@v4
      - name: Health gate (162 assertions)
        run: |
          export AB_BOOT_MODE=fast
          export AB_PLUGINS_ENABLED=0
          make test-health

  benchmark:
    runs-on: ubuntu-latest
    needs: [health]
    steps:
      - uses: actions/checkout@v4
      - name: Benchmarks
        run: |
          export AB_BOOT_MODE=fast
          make benchmark
```

---

## GitLab CI Integration

```yaml
# .gitlab-ci.yml
default:
  before_script:
    - |
      git clone --depth=1 --branch=v2.3.0 \
        https://github.com/Alqudimi/AstraBash.git /opt/astrabash
      export AB_ROOT_DIR=/opt/astrabash
      export PATH="/opt/astrabash/bin:${PATH}"
      export AB_BOOT_MODE=fast
      export AB_PLUGINS_ENABLED=0

stages:
  - lint
  - test
  - health
  - deploy

lint:
  stage: lint
  script:
    - apt-get install -y shellcheck
    - make lint

test:
  stage: test
  script:
    - source /opt/astrabash/astrabash.sh
    - make test
  artifacts:
    reports:
      junit: test-results.xml

health:
  stage: health
  script:
    - source /opt/astrabash/astrabash.sh
    - make test-health

deploy-staging:
  stage: deploy
  environment: staging
  script:
    - source /opt/astrabash/astrabash.sh
    - AB_PLUGINS_ENABLED=1 bash scripts/deploy.sh staging "${CI_COMMIT_SHA}"
  only:
    - develop

deploy-production:
  stage: deploy
  environment: production
  script:
    - source /opt/astrabash/astrabash.sh
    - AB_PLUGINS_ENABLED=1 bash scripts/deploy.sh production "${CI_COMMIT_TAG}"
  only:
    - tags
  when: manual
```

---

## CircleCI Integration

```yaml
# .circleci/config.yml
version: 2.1

executors:
  astrabash:
    docker:
      - image: ubuntu:22.04
    environment:
      AB_ROOT_DIR: /opt/astrabash
      AB_BOOT_MODE: fast
      AB_PLUGINS_ENABLED: "0"

commands:
  install_astrabash:
    steps:
      - run:
          name: Install AstraBash
          command: |
            git clone --depth=1 --branch=v2.3.0 \
              https://github.com/Alqudimi/AstraBash.git /opt/astrabash
            echo 'export PATH="/opt/astrabash/bin:${PATH}"' >> "${BASH_ENV}"

jobs:
  test:
    executor: astrabash
    steps:
      - checkout
      - install_astrabash
      - restore_cache:
          keys:
            - astrabash-generated-{{ checksum "modules/str/manifest.sh" }}
      - run:
          name: Generate if missing
          command: |
            [[ -f generated/autoload.map ]] || bash bin/ab generate
      - save_cache:
          key: astrabash-generated-{{ checksum "modules/str/manifest.sh" }}
          paths:
            - generated/
      - run:
          name: Test suite
          command: |
            source /opt/astrabash/astrabash.sh
            make test

workflows:
  ci:
    jobs:
      - test
```

---

## Jenkins Integration

```groovy
// Jenkinsfile
pipeline {
    agent any

    environment {
        AB_ROOT_DIR = '/opt/astrabash'
        AB_BOOT_MODE = 'fast'
        AB_PLUGINS_ENABLED = '0'
    }

    stages {
        stage('Install AstraBash') {
            steps {
                sh '''
                    if [[ ! -d /opt/astrabash ]]; then
                        git clone --depth=1 --branch=v2.3.0 \
                            https://github.com/Alqudimi/AstraBash.git /opt/astrabash
                    else
                        git -C /opt/astrabash pull origin v2.3.0
                    fi
                '''
            }
        }

        stage('Generate') {
            steps {
                sh '''
                    source /opt/astrabash/astrabash.sh
                    bash bin/ab generate
                '''
            }
        }

        stage('Test') {
            steps {
                sh '''
                    source /opt/astrabash/astrabash.sh
                    make test
                '''
            }
            post {
                always {
                    sh 'make test-health'
                }
            }
        }

        stage('Deploy') {
            when {
                branch 'main'
            }
            steps {
                sh '''
                    source /opt/astrabash/astrabash.sh
                    AB_PLUGINS_ENABLED=1 bash scripts/deploy.sh production
                '''
            }
        }
    }

    post {
        failure {
            sh '''
                source /opt/astrabash/astrabash.sh || true
                ab::log::error "Pipeline failed: ${JOB_NAME} #${BUILD_NUMBER}"
            '''
        }
    }
}
```

---

## Caching Generated Files

Generated files (`generated/autoload.map` and `generated/manifests.cache`) are the key to
fast CI boot. Cache them to avoid regenerating on every run.

### Option 1: Commit to Repository (Simplest)

```bash
# Generate locally
bash bin/ab generate

# Commit the generated files
git add generated/
git commit -m "build: regenerate autoload artifacts"
git push
```

Pros: No cache warming needed; always available  
Cons: Git history includes generated files; must remember to regenerate after module changes

### Option 2: CI Cache

```yaml
# GitHub Actions cache key based on module file hashes
- name: Cache generated files
  uses: actions/cache@v4
  with:
    path: |
      generated/autoload.map
      generated/manifests.cache
    key: astrabash-${{ hashFiles('modules/**', 'plugins/**') }}
    restore-keys: |
      astrabash-

- name: Regenerate if needed
  run: |
    [[ -f generated/autoload.map ]] || bash bin/ab generate
```

Pros: No committed generated files  
Cons: First run after module change is slow (cache miss)

### Option 3: Pre-built Docker Image

```dockerfile
FROM ubuntu:22.04
RUN git clone --depth=1 --branch=v2.3.0 \
    https://github.com/Alqudimi/AstraBash.git /opt/astrabash && \
    cd /opt/astrabash && bash bin/ab generate
```

Pros: Fastest — pre-warmed at image build time  
Cons: Must rebuild image when AstraBash updates

---

## Environment Variables in CI

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import log env

# Detect CI environment
IS_CI="${CI:-0}"
[[ "${IS_CI}" == "true" ]] && IS_CI=1

if [[ "${IS_CI}" == "1" ]]; then
  export AB_LOG_TIMESTAMPS=1   # include timestamps in all log lines
  export AB_LOG_NO_COLOR=1     # no ANSI color codes (CI logs are plain text)
  export AB_LOG_LEVEL=INFO     # suppress DEBUG in CI
fi

# Require secrets in CI (fail fast if not set)
if [[ "${IS_CI}" == "1" ]]; then
  required_vars=( DEPLOY_KEY DATABASE_URL API_TOKEN )
  for var in "${required_vars[@]}"; do
    [[ -n "${!var:-}" ]] || ab::log::fatal "Required CI variable not set: ${var}"
  done
fi

# CI-specific paths
if [[ "${IS_CI}" == "1" ]]; then
  ARTIFACTS_DIR="${GITHUB_WORKSPACE:-${CI_PROJECT_DIR:-${PWD}}}/artifacts"
  LOGS_DIR="${ARTIFACTS_DIR}/logs"
  mkdir -p "${LOGS_DIR}"
fi
```

### GitHub Actions Outputs

```bash
# Set a GitHub Actions output value
set_output() {
  local name="$1" value="$2"
  printf '%s=%s\n' "${name}" "${value}" >> "${GITHUB_OUTPUT}"
}

# Set an environment variable for subsequent steps
set_env() {
  local name="$1" value="$2"
  printf '%s=%s\n' "${name}" "${value}" >> "${GITHUB_ENV}"
}

# Usage in a step:
ab::import semver
new_version="$(bash bin/ab version)"
set_output "version" "${new_version}"
set_env "APP_VERSION" "${new_version}"
```

---

## Running AstraBash's Own Test Suite

For AstraBash contributors running the full test suite in CI:

```bash
# Clone
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash

# Install dependencies
sudo apt-get install -y shellcheck
curl -sSfL https://github.com/mvdan/sh/releases/latest/download/shfmt_linux_amd64 \
  -o /usr/local/bin/shfmt && chmod +x /usr/local/bin/shfmt

# Generate artifacts
bash bin/ab generate

# Run all QA stages
make qa              # lint + validate + namespaces + tests + health
make test            # test suite only (40+ files, 1517+ assertions)
make test-health     # health gate (162 assertions)
make benchmark       # performance benchmarks
```

### Individual QA Stages

```bash
make lint            # ShellCheck on all .sh files
make fmt-check       # shfmt format check
make validate        # manifest validation
make namespaces      # namespace convention check
make test            # full test suite
make test-health     # health gate
make test-runtime    # runtime subsystem tests
make test-modules    # module tests
make benchmark       # performance benchmarks
```

---

## Cross-Shell Testing

Test your scripts on both Bash and Zsh:

```bash
#!/usr/bin/env bash
# test-cross-shell.sh — run tests on all available shells

SHELLS=( bash zsh )
FAILED=0

for sh in "${SHELLS[@]}"; do
  if command -v "${sh}" >/dev/null 2>&1; then
    version="$("${sh}" --version 2>&1 | head -1)"
    printf '\n[%s] %s\n' "${sh}" "${version}"
    if "${sh}" tests/run_all.sh; then
      printf '[%s] ✔ All tests passed\n' "${sh}"
    else
      printf '[%s] ✖ Tests FAILED\n' "${sh}"
      FAILED=$(( FAILED + 1 ))
    fi
  else
    printf '[%s] not installed, skipping\n' "${sh}"
  fi
done

exit "${FAILED}"
```

```yaml
# GitHub Actions matrix
test-cross-shell:
  strategy:
    matrix:
      shell: [bash, zsh]
      os: [ubuntu-latest, macos-latest]
  runs-on: ${{ matrix.os }}
  steps:
    - uses: actions/checkout@v4
    - name: Test on ${{ matrix.shell }}
      run: |
        export AB_BOOT_MODE=fast
        export AB_PLUGINS_ENABLED=0
        ${{ matrix.shell }} tests/run_all.sh
```

---

## Performance Optimization for CI

### The Cloud Subshell Problem

Every `$()` on GitHub Actions costs ~50ms (vs ~1ms on bare metal). `fast` mode spawns ~200
subshells at boot = **~10 seconds wasted** per job.

**Solution:** Use `ultra` mode with committed generated files:

```bash
# Measure current boot time
time bash -c '
  export AB_BOOT_MODE=fast
  source astrabash.sh
  echo "done"
'
# → real 0m2.4s on GitHub Actions

time bash -c '
  export AB_BOOT_MODE=ultra
  source astrabash.sh
  echo "done"
'
# → real 0m0.08s on GitHub Actions
```

**30× faster boot** with `ultra` mode.

### Parallelizing CI Stages

```yaml
# Run independent stages in parallel
jobs:
  lint:        # parallel
    runs-on: ubuntu-latest
    steps: [...]

  test:        # parallel (doesn't need lint to pass first)
    runs-on: ubuntu-latest
    steps: [...]

  validate:    # parallel
    runs-on: ubuntu-latest
    steps: [...]

  deploy:      # sequential — needs all above to pass
    needs: [lint, test, validate]
    runs-on: ubuntu-latest
    steps: [...]
```

---

## Notifications in CI

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import log http json

# Slack notification
notify_slack() {
  local status="$1" message="$2"
  [[ -z "${SLACK_WEBHOOK:-}" ]] && return 0

  local color
  case "${status}" in
    success) color="good"    ;;
    failure) color="danger"  ;;
    warning) color="warning" ;;
    *)       color="#888888" ;;
  esac

  ab::http::post "${SLACK_WEBHOOK}" \
    "$(ab::json::object \
      "attachments" "$(ab::json::array \
        "$(ab::json::object \
          "color" "${color}" \
          "title" "CI: ${status^^}" \
          "text" "${message}" \
          "footer" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        )")" \
    )" \
    "Content-Type: application/json" &>/dev/null || true
}

# Wrap pipeline with success/failure notifications
main() {
  ab::log::info "Starting pipeline..."
  run_pipeline
  notify_slack "success" "Pipeline passed: ${GITHUB_REF:-local}"
}

handle_failure() {
  notify_slack "failure" "Pipeline FAILED: ${GITHUB_REF:-local} — check logs"
  exit 1
}

trap handle_failure ERR
main "$@"
```

---

## Troubleshooting CI Issues

### ❌ `AB_BOOT_MODE=fast` but boot takes 3+ seconds

```bash
# Verify autoload.map exists and has entries
wc -l generated/autoload.map   # should be 200+
head -3 generated/autoload.map

# If missing, regenerate:
bash bin/ab generate

# Switch to ultra if cloud performance is critical:
export AB_BOOT_MODE=ultra
```

### ❌ Tests pass locally but fail in CI

```bash
# Common causes:
# 1. AB_PLUGINS_ENABLED not set — plugins interfere
export AB_PLUGINS_ENABLED=0

# 2. Different Bash version in CI
bash --version   # check version
echo "${BASH_VERSION}"

# 3. Different PATH in CI
echo "${PATH}"

# 4. Missing external commands
ab::capability::list   # shows what's available

# 5. Timing issues with async tasks
# Use explicit timeouts in all ab::task::wait calls
```

### ❌ `command not found: ab`

```bash
# Ensure bin/ is in PATH
export PATH="/opt/astrabash/bin:${PATH}"

# Or use full path:
bash /opt/astrabash/bin/ab generate
```

### ❌ `manifests.cache not found` with ultra mode

```bash
# Ultra requires generated/manifests.cache
ls -la generated/

# If missing:
bash bin/ab generate   # generates both files

# Or fall back to fast:
export AB_BOOT_MODE=fast
```
