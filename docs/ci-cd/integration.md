# CI/CD Integration

Complete guide to integrating AstraBash into CI/CD pipelines, including GitHub Actions, GitLab CI, and Jenkins.

---

## AstraBash in CI Fundamentals

### Key Differences from Interactive Use

| Aspect | Interactive | CI/CD |
|---|---|---|
| Shell integration | Auto-sourced via `.bashrc` | Must source explicitly |
| Plugin loading | Enabled by default | Disable: `AB_PLUGINS_ENABLED=0` |
| Log output | Colorized | May need `AB_LOG_NO_COLOR=1` |
| Boot mode | `fast` | `fast` (after generating autoload map) |
| `AB_ROOT_DIR` | Set by shell integration | Must set explicitly |

### Standard CI Setup Pattern

```bash
#!/usr/bin/env bash
set -euo pipefail

# In CI scripts, always:
export AB_ROOT_DIR="/opt/astrabash"  # or wherever it's installed
export AB_BOOT_MODE="fast"
export AB_PLUGINS_ENABLED=0          # no plugins in CI (unless needed)
export AB_LOG_NO_COLOR=1             # clean output for log parsers

source "${AB_ROOT_DIR}/astrabash.sh"
```

---

## GitHub Actions

### Using AstraBash in a Workflow Step

```yaml
name: Deploy

on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-22.04
    steps:
      - uses: actions/checkout@v4

      - name: Install AstraBash
        run: |
          git clone https://github.com/Alqudimi/AstraBash.git /opt/astrabash
          bash /opt/astrabash/install.sh \
            --prefix /opt/astrabash \
            --bin-dir /usr/local/bin \
            --no-shell-integration \
            --yes

      - name: Generate autoload map
        run: bash /opt/astrabash/bin/ab generate

      - name: Run deployment
        env:
          AB_ROOT_DIR: /opt/astrabash
          AB_BOOT_MODE: fast
          AB_PLUGINS_ENABLED: "0"
          AB_LOG_NO_COLOR: "1"
        run: bash scripts/deploy.sh ${{ github.ref_name }}
```

### Caching AstraBash Installation

```yaml
      - name: Cache AstraBash
        id: cache-astrabash
        uses: actions/cache@v4
        with:
          path: /opt/astrabash
          key: astrabash-v2.3.0-${{ runner.os }}

      - name: Install AstraBash
        if: steps.cache-astrabash.outputs.cache-hit != 'true'
        run: |
          curl -L https://github.com/Alqudimi/AstraBash/releases/download/v2.3.0/astrabash-v2.3.0.tar.gz \
            -o /tmp/astrabash.tar.gz
          mkdir -p /opt/astrabash
          tar -xzf /tmp/astrabash.tar.gz -C /opt/astrabash --strip-components=1
          bash /opt/astrabash/bin/ab generate
```

### Full CI Matrix

```yaml
name: CI

on: [push, pull_request]

jobs:
  test:
    strategy:
      matrix:
        os: [ubuntu-22.04, ubuntu-20.04, macos-13]
        bash: ["5.1", "5.2"]
    runs-on: ${{ matrix.os }}
    steps:
      - uses: actions/checkout@v4

      - name: Generate autoload map
        run: bash bin/ab generate

      - name: Run tests
        env:
          AB_ROOT_DIR: ${{ github.workspace }}
          AB_BOOT_MODE: fast
          AB_PLUGINS_ENABLED: "0"
        run: bash tests/runner.sh --timeout 60
```

---

## GitLab CI

```yaml
# .gitlab-ci.yml

variables:
  AB_ROOT_DIR: "/opt/astrabash"
  AB_BOOT_MODE: "fast"
  AB_PLUGINS_ENABLED: "0"
  AB_LOG_NO_COLOR: "1"

.install_astrabash: &install_astrabash
  before_script:
    - |
      if [[ ! -f /opt/astrabash/astrabash.sh ]]; then
        git clone https://github.com/Alqudimi/AstraBash.git /opt/astrabash
        bash /opt/astrabash/install.sh \
          --prefix /opt/astrabash \
          --no-shell-integration \
          --yes
      fi
    - bash /opt/astrabash/bin/ab generate

test:
  <<: *install_astrabash
  script:
    - bash tests/runner.sh --timeout 60
  cache:
    key: astrabash-v2.3.0
    paths:
      - /opt/astrabash/

deploy:
  <<: *install_astrabash
  script:
    - source /opt/astrabash/astrabash.sh
    - ab::import log
    - ab::log::info "Deploying ${CI_COMMIT_REF_NAME}..."
    - bash scripts/deploy.sh "${CI_ENVIRONMENT_NAME}"
  environment:
    name: production
  only:
    - main
```

---

## Jenkins

```groovy
// Jenkinsfile

pipeline {
    agent { label 'linux' }
    
    environment {
        AB_ROOT_DIR = '/opt/astrabash'
        AB_BOOT_MODE = 'fast'
        AB_PLUGINS_ENABLED = '0'
        AB_LOG_NO_COLOR = '1'
    }
    
    stages {
        stage('Install AstraBash') {
            steps {
                sh '''
                    if [[ ! -f ${AB_ROOT_DIR}/astrabash.sh ]]; then
                        git clone https://github.com/Alqudimi/AstraBash.git ${AB_ROOT_DIR}
                        bash ${AB_ROOT_DIR}/install.sh \
                            --prefix ${AB_ROOT_DIR} \
                            --no-shell-integration \
                            --yes
                    fi
                    bash ${AB_ROOT_DIR}/bin/ab generate
                '''
            }
        }
        
        stage('Test') {
            steps {
                sh 'bash tests/runner.sh --timeout 60'
            }
        }
        
        stage('Deploy') {
            when { branch 'main' }
            steps {
                sh '''
                    source ${AB_ROOT_DIR}/astrabash.sh
                    bash scripts/deploy.sh production
                '''
            }
        }
    }
    
    post {
        failure {
            sh '''
                source ${AB_ROOT_DIR}/astrabash.sh
                ab::import log
                ab::log::fatal "Pipeline failed on ${JOB_NAME}#${BUILD_NUMBER}"
            '''
        }
    }
}
```

---

## Docker-Based CI

### Dockerfile for CI

```dockerfile
FROM ubuntu:22.04

ARG ASTRABASH_VERSION=2.3.0

RUN apt-get update && apt-get install -y \
    bash \
    curl \
    git \
    shellcheck \
    && rm -rf /var/lib/apt/lists/*

# Install shfmt
RUN curl -L "https://github.com/mvdan/sh/releases/download/v3.7.0/shfmt_v3.7.0_linux_amd64" \
    -o /usr/local/bin/shfmt && chmod +x /usr/local/bin/shfmt

# Install AstraBash
RUN curl -L "https://github.com/Alqudimi/AstraBash/releases/download/v${ASTRABASH_VERSION}/astrabash-v${ASTRABASH_VERSION}.tar.gz" \
    -o /tmp/astrabash.tar.gz && \
    mkdir -p /opt/astrabash && \
    tar -xzf /tmp/astrabash.tar.gz -C /opt/astrabash --strip-components=1 && \
    bash /opt/astrabash/bin/ab generate && \
    rm /tmp/astrabash.tar.gz

ENV AB_ROOT_DIR=/opt/astrabash \
    AB_BOOT_MODE=fast \
    AB_PLUGINS_ENABLED=0 \
    AB_LOG_NO_COLOR=1

WORKDIR /workspace
```

```yaml
# docker-compose.ci.yml
services:
  test:
    build:
      context: .
      dockerfile: Dockerfile.ci
    volumes:
      - .:/workspace
    command: bash tests/runner.sh --timeout 60
    environment:
      AB_ROOT_DIR: /opt/astrabash
      AB_BOOT_MODE: fast
      AB_PLUGINS_ENABLED: "0"
```

---

## Best Practices for CI/CD

### 1. Always Disable Plugins

```bash
export AB_PLUGINS_ENABLED=0   # in test/CI environments
```

Plugins may depend on external services or have side effects that break CI.

### 2. Always Set `AB_ROOT_DIR`

CI environments don't source `.bashrc`, so the shell integration block doesn't run:

```bash
export AB_ROOT_DIR="/opt/astrabash"
source "${AB_ROOT_DIR}/astrabash.sh"
```

### 3. Generate Autoload Map Before Tests

```bash
# In your CI setup step
bash bin/ab generate   # or: bash /opt/astrabash/bin/ab generate
```

Without the autoload map, `fast` mode falls back to `scan` mode and tests are slower.

### 4. Use `AB_LOG_NO_COLOR=1`

Log parsers and CI artifact viewers often don't handle ANSI codes:

```bash
export AB_LOG_NO_COLOR=1
```

### 5. Set Appropriate Timeouts

```bash
# In runner.sh
bash tests/runner.sh --timeout 60   # 60s per test file
```

GitHub Actions free tier and similar environments have higher subshell spawn overhead (~50ms vs ~1ms on bare metal).

### 6. Cache AstraBash Between Runs

Installing from git takes 10–30 seconds. Cache the installation to speed up CI:

```yaml
# GitHub Actions
- uses: actions/cache@v4
  with:
    path: /opt/astrabash
    key: astrabash-${{ env.ASTRABASH_VERSION }}-${{ runner.os }}
```

---

## Using AstraBash in Deployment Scripts

### Pattern: Gate on Health Check

```bash
#!/usr/bin/env bash
set -euo pipefail

export AB_ROOT_DIR="/opt/astrabash"
export AB_BOOT_MODE="fast"
export AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"

ab::import log http retry

ENVIRONMENT="${1:?Usage: deploy.sh ENVIRONMENT}"
SERVICE_URL="${2:?Usage: deploy.sh ENVIRONMENT SERVICE_URL}"

ab::log::info "Deploying to ${ENVIRONMENT}..."

# Deploy
kubectl apply -f "k8s/${ENVIRONMENT}/"

# Wait for service to be healthy
ab::log::info "Waiting for ${SERVICE_URL}/health..."
ab::retry::run \
  --attempts 30 \
  --delay 5 \
  --timeout 180 \
  bash -c "ab::http::status_code '${SERVICE_URL}/health' | grep -q '^200$'"

ab::log::success "Deployment to ${ENVIRONMENT} complete"
```
