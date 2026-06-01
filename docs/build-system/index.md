# Build System

AstraBash uses a GNU Makefile for all build, test, lint, and release tasks.

---

## Available Targets

```bash
make help          # list all targets with descriptions
```

### Quality Assurance

| Target | Description |
|---|---|
| `make qa` | Full QA pipeline (all 4 stages: fmt + lint + test + health) |
| `make fmt` | Format all shell files with shfmt |
| `make fmt-check` | Check formatting (non-destructive) |
| `make shellcheck` | Run shellcheck on all .sh files |
| `make lint` | Alias for shellcheck |
| `make test` | Run full test suite |
| `make test-health` | Run 162-assertion health gate |
| `make test-runtime` | Runtime subsystem tests only |
| `make test-integration` | Integration tests only |
| `make test-lock` | Lock subsystem tests |
| `make test-task` | Task/async tests |

### Build

| Target | Description |
|---|---|
| `make generate` | Regenerate autoload.map and manifests.cache |
| `make build` | Full build (generate + validate) |
| `make validate` | Validate all manifests |
| `make clean` | Remove generated files |

### Benchmarks

| Target | Description |
|---|---|
| `make benchmark` | Core benchmark suite |
| `make bench-advanced` | Full advanced benchmark suite |
| `make bench-str` | String module benchmarks |
| `make bench-task` | Task/async benchmarks |

### Release

| Target | Description |
|---|---|
| `make release` | Build release archive |
| `make release-check` | Verify release prerequisites |
| `make dist` | Create distribution packages |

---

## The 4-Stage QA Pipeline

```
make qa
 │
 ├── [1/4] make fmt-check
 │    └── shfmt -d -i 2 -ci **/*.sh (excluding Zsh-syntax files)
 │
 ├── [2/4] make shellcheck
 │    └── shellcheck -S warning -e SC1090,SC1091,SC2034,SC2155 **/*.sh
 │
 ├── [3/4] make test
 │    └── bash tests/runner.sh --timeout 30
 │    └── Discovers all tests/*/test_*.sh
 │    └── Runs each with 30s timeout
 │
 └── [4/4] make test-health
      └── bash tests/integration/test_health_check.sh
      └── 162 assertions covering all subsystems + modules
```

All 4 stages must pass for a PR to merge.

---

## Format Rules (shfmt)

Configuration (all via command-line flags, not a config file):
- Indent: 2 spaces (`-i 2`)
- Case indentation: relative (`-ci`)
- Language: Bash (`-ln bash`)

Excluded from formatting (contain Zsh syntax):
```makefile
SHFMT_EXCLUDE = astrabash.sh runtime/compat.sh runtime/kernel.sh \
                modules/env/env.sh modules/str/str.sh
```

---

## ShellCheck Configuration

Run with:
```bash
shellcheck \
  -S warning \                     # minimum severity: warning
  -e SC1090,SC1091 \               # can't follow non-constant source
  -e SC2034 \                      # variable unused (expected for manifests)
  -e SC2155 \                      # local var with command substitution
  **/*.sh
```

Inline suppressions for justified cases:
```bash
# shellcheck disable=SC2296  # Zsh-specific parameter expansion
# shellcheck disable=SC2064  # intentional early expansion in trap
# shellcheck disable=SC2154  # output parameter (printf -v pattern)
# shellcheck disable=SC2229  # read-by-name pattern
```

---

## Makefile PATH Fix

The Makefile includes a PATH fix for Nix-managed tools:

```makefile
# Ensure nix-managed tools are found
export PATH := $(HOME)/.nix-profile/bin:$(PATH)

# Tool variables
SHELLCHECK := $(shell command -v shellcheck 2>/dev/null)
SHFMT      := $(shell command -v shfmt 2>/dev/null)
BATS       := $(shell command -v bats 2>/dev/null)
```

---

## Tab vs Space in Makefile

Makefile recipe lines **must use tabs**, not spaces. This is a common source of errors:

```makefile
test:            # target — spaces OK
	bash tests/runner.sh  # recipe — MUST be tab, not spaces

# The Makefile in AstraBash uses tab characters exclusively
# If you edit it, ensure your editor doesn't convert tabs to spaces
```

To verify:
```bash
cat -A Makefile | grep '^I'   # '^I' = tab character
```

---

## Adding a New Makefile Target

```makefile
## my-target: Run my custom build step
.PHONY: my-target
my-target:
	@echo "Running my custom step..."
	bash my-script.sh
```

The `## comment` format is used by `make help` to generate the help output.
