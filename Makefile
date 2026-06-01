SHELL := bash
.PHONY: test test-parallel test-lock test-task test-store test-assert test-runtime \
	test-integration test-new test-health test-format test-mutex test-clipboard \
	test-notify test-bench-core lint shellcheck fmt-check fmt qa \
	ci ci-quick ci-lint ci-validate ci-security ci-bench \
	install-hooks \
	benchmark bench-advanced bench-core release clean-dist clean clean-cache \
	generate help

# Ensure nix-profile tools (shfmt, shellcheck) are on PATH
export PATH := $(HOME)/.nix-profile/bin:$(PATH)

SHELLCHECK_FLAGS := -S warning -e SC1090,SC1091,SC2034,SC2155
SHFMT_FLAGS      := -i 2 -ci

# All shell files (used for shellcheck)
SH_SOURCES := astrabash.sh install.sh $(wildcard runtime/*.sh) $(shell find modules -name '*.sh')

# Files that intentionally contain Zsh-specific parameter expansion syntax
# (e.g. ${(%):-%x}, ${(U)key}) — shfmt 3.3.1 cannot parse these.
# They are still checked by shellcheck; excluded only from shfmt.
SHFMT_EXCLUDE := astrabash.sh runtime/compat.sh runtime/kernel.sh \
		runtime/context.sh \
		modules/env/env.sh modules/str/str.sh

# Sources safe to pass through shfmt
SHFMT_SOURCES := install.sh \
		$(filter-out $(SHFMT_EXCLUDE), $(wildcard runtime/*.sh)) \
		$(filter-out $(SHFMT_EXCLUDE), $(shell find modules -name '*.sh'))

TEST_TIMEOUT  := 35
PARALLEL_JOBS := 4

# ─── Default ────────────────────────────────────────────────────────────────
all: lint test

# ─── QA Pipeline ────────────────────────────────────────────────────────────
# Full quality gate: format-check → shellcheck → test suite → health check
# Exits non-zero on first stage failure.
qa:
	@printf '\033[1;35m╔══════════════════════════════════════════════════════╗\033[0m\n'
	@printf '\033[1;35m║        AstraBash QA Pipeline                         ║\033[0m\n'
	@printf '\033[1;35m╚══════════════════════════════════════════════════════╝\033[0m\n'
	@printf '\n\033[1;36m[1/4] Format check (shfmt)\033[0m\n'
	@shfmt -d $(SHFMT_FLAGS) $(SHFMT_SOURCES) \
		&& printf '  \033[0;32m✔ shfmt: OK\033[0m\n' \
		|| { printf '  \033[0;31m✖ shfmt: formatting issues (run: make fmt)\033[0m\n'; exit 1; }
	@printf '\n\033[1;36m[2/4] Static analysis (shellcheck)\033[0m\n'
	@FAILED=0; \
	for f in $(SH_SOURCES); do \
	shellcheck $(SHELLCHECK_FLAGS) "$$f" 2>/dev/null || FAILED=1; \
	done; \
	if [ "$$FAILED" -eq 0 ]; then \
	printf '  \033[0;32m✔ shellcheck: no issues\033[0m\n'; \
	else \
	printf '  \033[0;31m✖ shellcheck: issues found\033[0m\n'; exit 1; \
	fi
	@printf '\n\033[1;36m[3/4] Test suite\033[0m\n'
	@bash tests/runner.sh --timeout $(TEST_TIMEOUT) || { \
	printf '\n  \033[0;31m✖ tests failed — aborting QA\033[0m\n'; exit 1; \
	}
	@printf '\n\033[1;36m[4/4] Health check\033[0m\n'
	@bash tests/integration/test_health_check.sh 2>/dev/null \
		&& printf '  \033[0;32m✔ health check: OK\033[0m\n' \
		|| { printf '  \033[0;31m✖ health check: failed\033[0m\n'; exit 1; }
	@printf '\n\033[1;32m╔══════════════════════════════════════════════════════╗\033[0m\n'
	@printf '\033[1;32m║  ✔  QA PIPELINE PASSED                               ║\033[0m\n'
	@printf '\033[1;32m╚══════════════════════════════════════════════════════╝\033[0m\n\n'

# ─── CI Pipeline (mirrors GitHub Actions) ───────────────────────────────────
# make ci        → full pipeline (lint → validate → generate → test → health → security)
# make ci-quick  → fast < 30s check (lint + generate + smoke)
# make ci-lint   → lint only (shfmt + shellcheck) via CI script
# make ci-validate → manifests + namespaces + docs validation
# make ci-security → security scan
# make ci-bench  → benchmarks with JSON metrics output
ci:
	@bash .github/tooling/local-ci.sh

ci-quick:
	@bash .github/tooling/dev-check.sh

ci-lint:
	@bash .github/scripts/ci-lint.sh --mode all

ci-validate:
	@printf '\033[1;36m══ Validating manifests, namespaces, docs ══\033[0m\n'
	@bash .github/scripts/validate-manifests.sh
	@bash .github/scripts/validate-namespaces.sh
	@bash .github/scripts/validate-docs.sh --mode changelog

ci-security:
	@bash .github/scripts/ci-security.sh --mode all

ci-bench:
	@bash .github/scripts/ci-bench.sh --runs 3 --output /tmp/astrabash-bench.json
	@bash .github/scripts/ci-bench.sh --mode thresholds --input /tmp/astrabash-bench.json

install-hooks:
	@bash .github/hooks/install-hooks.sh

# make compat  → local shell compatibility tests (bash; zsh skipped if not installed)
compat:
	@bash .github/scripts/ci-compat.sh --shell bash --mode boot-minimal
	@bash .github/scripts/ci-compat.sh --shell bash --mode boot-fast
	@bash .github/scripts/ci-compat.sh --shell bash --mode assoc-arrays
	@bash .github/scripts/ci-compat.sh --shell bash --mode modules
	@bash .github/scripts/ci-compat.sh --shell bash --mode runtime
	@bash .github/scripts/ci-compat.sh --shell bash --mode hrtime
	@bash .github/scripts/ci-compat.sh --shell bash --mode events
	@if command -v zsh >/dev/null 2>&1; then \
		bash .github/scripts/ci-compat.sh --shell zsh --mode boot-minimal && \
		bash .github/scripts/ci-compat.sh --shell zsh --mode assoc-arrays; \
	else \
		printf '\033[0;33m  ⊘ zsh not installed — skipping zsh compat tests\033[0m\n'; \
	fi


# ─── Testing ────────────────────────────────────────────────────────────────
test:
	@printf '\033[1;36m══ Running test suite ══\033[0m\n'
	@bash tests/runner.sh --timeout $(TEST_TIMEOUT)

# Parallel test execution — much faster on multi-core
test-parallel:
	@printf '\033[1;36m══ Running test suite (parallel, $(PARALLEL_JOBS) jobs) ══\033[0m\n'
	@bash tests/runner.sh --parallel --jobs $(PARALLEL_JOBS) --timeout $(TEST_TIMEOUT)

test-lock:
	@printf '\033[1;36m══ Running lock tests ══\033[0m\n'
	@bash tests/runtime/test_lock.sh

test-task:
	@bash tests/modules/test_task.sh

test-store:
	@bash tests/modules/test_store.sh

test-assert:
	@bash tests/modules/test_assert.sh

# New module tests
test-format:
	@printf '\033[1;36m══ Format module tests ══\033[0m\n'
	@bash tests/modules/test_format.sh

test-mutex:
	@printf '\033[1;36m══ Mutex module tests ══\033[0m\n'
	@bash tests/modules/test_mutex.sh

test-clipboard:
	@printf '\033[1;36m══ Clipboard module tests ══\033[0m\n'
	@bash tests/modules/test_clipboard.sh

test-notify:
	@printf '\033[1;36m══ Notify module tests ══\033[0m\n'
	@bash tests/modules/test_notify.sh

# Core benchmark as a test (validates performance thresholds)
test-bench-core:
	@printf '\033[1;36m══ Core benchmark tests ══\033[0m\n'
	@bash tests/bench_core.sh --runs 3

# Run only the runtime-subsystem tests
test-runtime:
	@printf '\033[1;36m══ Runtime subsystem tests ══\033[0m\n'
	@for f in tests/runtime/test_events.sh tests/runtime/test_signal.sh \
		tests/runtime/test_resolver.sh tests/runtime/test_capability.sh \
		tests/runtime/test_manifest.sh tests/runtime/test_kernel.sh \
		tests/runtime/test_context.sh tests/runtime/test_lock.sh \
		tests/runtime/test_format.sh tests/runtime/test_mutex.sh \
		tests/runtime/test_runtime_perf.sh; do \
	printf '  \033[0;90m%s\033[0m\n' "$$f"; \
	timeout $(TEST_TIMEOUT) bash "$$f" || exit 1; \
	done

# Run only the integration tests
test-integration:
	@printf '\033[1;36m══ Integration tests ══\033[0m\n'
	@for f in tests/integration/test_boot_modes.sh \
		tests/integration/test_error_handling.sh \
		tests/integration/test_health_check.sh \
		tests/integration/test_integration.sh \
		tests/integration/test_stress.sh; do \
	printf '  \033[0;90m%s\033[0m\n' "$$f"; \
	timeout $(TEST_TIMEOUT) bash "$$f" || exit 1; \
	done

# Run newly-added module + runtime tests
test-new: test-format test-mutex test-clipboard test-notify test-runtime

# Health check only
test-health:
	@printf '\033[1;36m══ Health check ══\033[0m\n'
	@bash tests/integration/test_health_check.sh

# ─── Static Analysis ────────────────────────────────────────────────────────
lint: shellcheck fmt-check

shellcheck:
	@printf '\033[1;36m══ shellcheck ══\033[0m\n'
	@FAILED=0; \
	for f in $(SH_SOURCES); do \
	shellcheck $(SHELLCHECK_FLAGS) "$$f" 2>/dev/null || FAILED=1; \
	done; \
	if [ "$$FAILED" -eq 0 ]; then \
	printf '  \033[0;32m✔ shellcheck: no issues\033[0m\n'; \
	else \
	printf '  \033[0;31m✖ shellcheck: issues found\033[0m\n'; exit 1; \
	fi

fmt-check:
	@printf '\033[1;36m══ shfmt (check) ══\033[0m\n'
	@printf '  \033[0;90m(Zsh-syntax files excluded: see SHFMT_EXCLUDE)\033[0m\n'
	@shfmt -d $(SHFMT_FLAGS) $(SHFMT_SOURCES) \
		&& printf '  \033[0;32m✔ shfmt: formatting OK\033[0m\n' \
		|| { printf '  \033[0;31m✖ shfmt: formatting issues (run: make fmt)\033[0m\n'; exit 1; }

fmt:
	@printf '\033[1;36m══ shfmt (fix) ══\033[0m\n'
	@printf '  \033[0;90m(Zsh-syntax files excluded: see SHFMT_EXCLUDE)\033[0m\n'
	@shfmt -w $(SHFMT_FLAGS) $(SHFMT_SOURCES)
	@printf '  \033[0;32m✔ shfmt: files reformatted\033[0m\n'

# ─── Benchmarks ─────────────────────────────────────────────────────────────
benchmark:
	@printf '\033[1;36m══ Boot Benchmarks ══\033[0m\n'
	@printf 'Minimal boot (5 runs):\n'
	@for i in 1 2 3 4 5; do \
	{ time bash -c 'AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 source astrabash.sh' 2>/dev/null; } 2>&1 \
	| awk '/real/{printf "  run %d: %s\n", ENVIRON["i"], $$2}'; \
	done
	@printf 'Ultra boot (5 runs):\n'
	@for i in 1 2 3 4 5; do \
	{ time bash -c 'AB_BOOT_MODE=ultra AB_PLUGINS_ENABLED=0 source astrabash.sh' 2>/dev/null; } 2>&1 \
	| awk '/real/{printf "  run %d: %s\n", ENVIRON["i"], $$2}'; \
	done
	@printf 'Fast boot (5 runs):\n'
	@for i in 1 2 3 4 5; do \
	{ time bash -c 'AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 source astrabash.sh' 2>/dev/null; } 2>&1 \
	| awk '/real/{printf "  run %d: %s\n", ENVIRON["i"], $$2}'; \
	done
	@printf 'Scan boot (5 runs):\n'
	@for i in 1 2 3 4 5; do \
	{ time bash -c 'AB_BOOT_MODE=scan AB_PLUGINS_ENABLED=0 source astrabash.sh' 2>/dev/null; } 2>&1 \
	| awk '/real/{printf "  run %d: %s\n", ENVIRON["i"], $$2}'; \
	done

bench-core:
	@printf '\033[1;36m══ Core Benchmarks ══\033[0m\n'
	@bash tests/bench_core.sh

bench-advanced:
	@printf '\033[1;36m══ Advanced Benchmarks ══\033[0m\n'
	@bash tests/bench_advanced.sh

# ─── Release ─────────────────────────────────────────────────────────────────
# Build a versioned distributable archive with SHA256 checksum + manifest.
# Output: dist/astrabash-v<VERSION>.{tar.gz,MANIFEST.txt,sha256}
release:
	@VERSION=$$(grep -m1 'export AB_VERSION=' runtime/kernel.sh | cut -d'"' -f2); \
	DIST_DIR="dist"; \
	ARCHIVE="$$DIST_DIR/astrabash-v$${VERSION}.tar.gz"; \
	MANIFEST_FILE="$$DIST_DIR/astrabash-v$${VERSION}.MANIFEST.txt"; \
	CHECKSUM="$$DIST_DIR/astrabash-v$${VERSION}.sha256"; \
	printf '\033[1;36m══ Release: v%s ══\033[0m\n' "$$VERSION"; \
	mkdir -p "$$DIST_DIR"; \
	EXTRAS=""; \
	[ -f README.md ]    && EXTRAS="$$EXTRAS README.md"; \
	[ -f CHANGELOG.md ] && EXTRAS="$$EXTRAS CHANGELOG.md"; \
	[ -f LICENSE ]      && EXTRAS="$$EXTRAS LICENSE"; \
	printf '  → Building archive: %s\n' "$$ARCHIVE"; \
	tar -czf "$$ARCHIVE" \
	--exclude='.git' --exclude='*.DS_Store' --exclude='dist' --exclude='__pycache__' \
	astrabash.sh install.sh Makefile \
	runtime/ modules/ plugins/ generated/ bin/ \
	$${EXTRAS}; \
	printf '  → Generating MANIFEST\n'; \
	tar -tzf "$$ARCHIVE" > "$$MANIFEST_FILE"; \
	printf '  → Computing SHA256 checksum\n'; \
	sha256sum "$$ARCHIVE" > "$$CHECKSUM" 2>/dev/null \
	|| shasum -a 256 "$$ARCHIVE" > "$$CHECKSUM"; \
	SIZE=$$(du -sh "$$ARCHIVE" | cut -f1); \
	HASH=$$(awk '{print $$1}' "$$CHECKSUM" | cut -c1-24); \
	printf '\n\033[0;32m  ╔════════════════════════════════════════════════════════╗\033[0m\n'; \
	printf '\033[0;32m  ║  ✔  Release v%-42s║\033[0m\n' "$$VERSION "; \
	printf '\033[0;32m  ╚════════════════════════════════════════════════════════╝\033[0m\n\n'; \
	printf '    Archive  : %s  (%s)\n' "$$ARCHIVE" "$$SIZE"; \
	printf '    Manifest : %s\n' "$$MANIFEST_FILE"; \
	printf '    SHA256   : %s...\n' "$$HASH"; \
	printf '\n  Install from archive:\n'; \
	printf '    tar -xzf %s && bash install.sh\n' "$$ARCHIVE"; \
	printf '  Verify integrity:\n'; \
	printf '    sha256sum -c %s\n\n' "$$CHECKSUM"

clean-dist:
	@rm -rf dist/
	@printf '  \033[0;32m✔ dist/ cleaned\033[0m\n'

# ─── Housekeeping ───────────────────────────────────────────────────────────
generate:
	@printf '\033[1;36m══ Generating autoload.map + manifests.cache ══\033[0m\n'
	@bash bin/ab generate
	@printf '  \033[0;32m✔ generated/autoload.map and generated/manifests.cache updated\033[0m\n'

clean:
	@rm -rf /tmp/astrabash.tasks.* /tmp/astrabash.locks* /tmp/ab_test_mutex_* \
	generated/autoload.map generated/manifests.cache generated/index.sh
	@printf '  \033[0;32m✔ cleaned\033[0m\n'

clean-cache:
	@rm -rf cache/store cache/memo_test cache/memo_test_key \
	/tmp/astrabash.tasks.* /tmp/astrabash.locks* /tmp/ab_test_mutex_*
	@printf '  \033[0;32m✔ cache cleaned\033[0m\n'

help:
	@printf '\033[1mAstraBash — available make targets:\033[0m\n\n'
	@printf '\033[1;36mCI Pipeline (mirrors GitHub Actions):\033[0m\n'
	@printf '  make ci              Full CI: lint → validate → generate → test → health → security\n'
	@printf '  make ci-quick        Fast < 30s check: lint + generate + smoke test\n'
	@printf '  make ci-lint         shfmt + shellcheck via CI script\n'
	@printf '  make ci-validate     Manifest + namespace + docs validation\n'
	@printf '  make ci-security     Security scan (secrets, injection, permissions)\n'
	@printf '  make ci-bench        Benchmarks with JSON output + threshold check\n'
	@printf '  make install-hooks   Install pre-commit + pre-push git hooks\n'
	@printf '\n\033[1;36mQA Pipeline:\033[0m\n'
	@printf '  make qa              Full pipeline: fmt-check + shellcheck + test + health\n'
	@printf '\n\033[1;36mTesting:\033[0m\n'
	@printf '  make test            Run full test suite (all test_*.sh)\n'
	@printf '  make test-parallel   Run full test suite in parallel (faster)\n'
	@printf '  make test-runtime    Run runtime subsystem tests only\n'
	@printf '  make test-integration Run integration tests only\n'
	@printf '  make test-new        Run newly-added module tests + runtime\n'
	@printf '  make test-health     Run health check only\n'
	@printf '  make test-lock       Run lock tests\n'
	@printf '  make test-task       Run task/async tests\n'
	@printf '  make test-store      Run store tests\n'
	@printf '  make test-format     Run format module tests\n'
	@printf '  make test-mutex      Run mutex module tests\n'
	@printf '  make test-clipboard  Run clipboard module tests\n'
	@printf '  make test-notify     Run notify module tests\n'
	@printf '  make test-bench-core Run core benchmarks as tests\n'
	@printf '\n\033[1;36mStatic Analysis:\033[0m\n'
	@printf '  make lint            shellcheck + shfmt check\n'
	@printf '  make shellcheck      shellcheck only\n'
	@printf '  make fmt-check       shfmt dry-run check\n'
	@printf '  make fmt             Auto-format all shell files\n'
	@printf '\n\033[1;36mBenchmarks:\033[0m\n'
	@printf '  make benchmark       Boot-time benchmarks (all 4 modes)\n'
	@printf '  make bench-core      Core runtime benchmarks\n'
	@printf '  make bench-advanced  Full advanced benchmark suite\n'
	@printf '\n\033[1;36mRelease:\033[0m\n'
	@printf '  make release         Build dist/astrabash-v<ver>.tar.gz + SHA256 + MANIFEST\n'
	@printf '  make clean-dist      Delete dist/ directory\n'
	@printf '\n\033[1;36mGeneration:\033[0m\n'
	@printf '  make generate        Fast-generate autoload.map + manifests.cache\n'
	@printf '\n\033[1;36mHousekeeping:\033[0m\n'
	@printf '  make clean           Remove temp files and generated assets\n'
	@printf '  make clean-cache     Remove cache/ and /tmp/astrabash.* artifacts\n'
	@printf '  make help            Show this help\n'
	@printf '\n\033[1;36mVariables:\033[0m\n'
	@printf '  TEST_TIMEOUT=N       Per-test timeout in seconds (default: 25)\n'
	@printf '  PARALLEL_JOBS=N      Max parallel jobs for test-parallel (default: 4)\n'
