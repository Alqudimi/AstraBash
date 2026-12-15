# Troubleshooting

> Systematic guide to diagnosing and fixing AstraBash issues. Start with diagnostics,
> then find your specific symptom below.

---

## Table of Contents

- [First Steps — Diagnostics](#first-steps--diagnostics)
- [Installation Issues](#installation-issues)
- [Boot & Startup Issues](#boot--startup-issues)
- [Module Import Issues](#module-import-issues)
- [Async Task Issues](#async-task-issues)
- [Lock & Concurrency Issues](#lock--concurrency-issues)
- [Shell Compatibility Issues](#shell-compatibility-issues)
- [Performance Issues](#performance-issues)
- [Plugin Issues](#plugin-issues)
- [Test Suite Issues](#test-suite-issues)
- [Generated Files Issues](#generated-files-issues)
- [Error Handling Issues](#error-handling-issues)
- [Getting More Help](#getting-more-help)

---

## First Steps — Diagnostics

**Always run these first before digging into specific issues:**

```bash
# 1. Full diagnostic check (160+ tests)
bash bin/ab doctor

# 2. Quick health check
bash bin/ab health --verbose

# 3. Runtime info
bash bin/ab info

# 4. Minimal boot test (bypasses most variables)
AB_BOOT_MODE=minimal AB_PLUGINS_ENABLED=0 bash -c '
  source astrabash.sh
  echo "OK: version=${AB_VERSION} shell=${AB_SHELL}"
'

# 5. Check module registry
bash -c '
  source astrabash.sh
  count=$(ab::registry::list_modules | wc -w)
  echo "Registered modules: ${count}"
'
```

---

## Installation Issues

### ❌ `source astrabash.sh: No such file or directory`

```
bash: source: astrabash.sh: No such file or directory
```

**Causes and fixes:**

```bash
# Check install location
ls ~/.local/share/astrabash/astrabash.sh    # standard install path

# Check if installed globally
ls /usr/local/share/astrabash/astrabash.sh

# Re-run installer
bash <(curl -fsSL https://raw.githubusercontent.com/Alqudimi/AstraBash/main/install.sh)

# Or set AB_ROOT_DIR explicitly
export AB_ROOT_DIR="/path/to/your/AstraBash"
source "${AB_ROOT_DIR}/astrabash.sh"
```

### ❌ `Cannot find runtime/compat.sh`

```
[AstraBash] FATAL: Cannot find runtime/compat.sh at /some/path
```

**Cause:** `AB_ROOT_DIR` points to the wrong directory.

```bash
# Check what AB_ROOT_DIR is set to
echo "AB_ROOT_DIR=${AB_ROOT_DIR}"

# Verify the directory structure
ls "${AB_ROOT_DIR}/runtime/"    # should contain compat.sh, kernel.sh, etc.

# Reset AB_ROOT_DIR
unset AB_ROOT_DIR
source /path/to/correct/astrabash.sh
```

### ❌ `bash: declare: -A: invalid option` (Bash < 4.0)

```bash
# Check Bash version
bash --version   # must be 4.4+

# On macOS with system Bash 3.2:
brew install bash
echo '/usr/local/bin/bash' | sudo tee -a /etc/shells
chsh -s /usr/local/bin/bash

# Use newer bash explicitly:
#!/usr/local/bin/bash   # instead of /bin/bash
```

---

## Boot & Startup Issues

### ❌ Boot takes 2-4 seconds in CI/GitHub Actions

**Cause:** `fast` mode spawns ~200 subshells to parse `autoload.map`. Each costs ~50ms in CI.

```bash
# Fix 1: Use ultra mode (zero subshells)
export AB_BOOT_MODE=ultra

# But first, ensure generated files exist:
bash bin/ab generate    # run locally + commit generated/

# Fix 2: Use minimal mode if you only use 1-2 modules
export AB_BOOT_MODE=minimal

# Fix 3: Cache the installation in CI
# .github/workflows/ci.yml:
- uses: actions/cache@v3
  with:
    path: |
      ~/.local/share/astrabash
    key: astrabash-${{ hashFiles('generated/*') }}
```

### ❌ `_AB_LOADED: unbound variable`

```
bash: _AB_LOADED: unbound variable
```

**Cause:** The load guard in `astrabash.sh` is missing the `:-` suffix.

```bash
# This is a bug in the installation. Check the entry guard:
head -5 astrabash.sh
# Should be: [[ -n "${_AB_LOADED:-}" ]] && return 0

# Fix: re-install or update
git -C ~/.local/share/astrabash pull origin main
```

### ❌ `source astrabash.sh` runs twice and hangs

**Cause:** A plugin imports a module that sources `astrabash.sh` again. The double-source guard
should prevent this, but if `_AB_LOADED` is not set at that point, it re-runs.

```bash
# Check for re-sourcing
grep -r 'source.*astrabash.sh' plugins/ modules/   # should find nothing

# Disable plugins to test if a plugin is the cause:
AB_PLUGINS_ENABLED=0 source astrabash.sh
```

---

## Module Import Issues

### ❌ `ab::import mymodule: module not found`

```bash
# Step 1: Check if module directory exists
ls modules/mymodule/

# Step 2: Verify manifest exists and has correct ID
source modules/mymodule/manifest.sh
echo "Module ID: ${AB_MODULE_ID}"   # must match directory name

# Step 3: Regenerate the autoload map
bash bin/ab generate

# Step 4: Verify registration after regeneration
bash -c '
  source astrabash.sh
  ab::registry::list_modules | tr " " "\n" | grep mymodule
'

# Step 5: Test with scan mode (always reads from filesystem)
AB_BOOT_MODE=scan bash -c '
  source astrabash.sh
  ab::import mymodule
  echo "Import OK"
'
```

### ❌ `ab::import task: circular dependency detected`

```
[resolver] FATAL: Circular dependency: task → log → task
```

**Fix:** Remove the circular dependency. Module A should not depend on B if B depends on A.
If both need shared functionality, extract it into a third module C that neither depends on.

```bash
# Visualize the dependency tree
bash bin/ab deps task
bash bin/ab deps log
```

### ❌ Functions not available after `ab::import`

**Symptom:** `ab::mymodule::hello: command not found` even after `ab::import mymodule`.

```bash
# Check 1: Is the function in AB_MODULE_EXPORTS?
source modules/mymodule/manifest.sh
printf '%s\n' "${AB_MODULE_EXPORTS[@]}"
# Must include "ab::mymodule::hello"

# Check 2: Is the load guard working?
bash -c '
  source astrabash.sh
  ab::import mymodule
  declare -f ab::mymodule::hello   # if empty: function not defined
  ab::registry::get_exports mymodule   # should list all exports
'

# Check 3: Does the function name match the manifest?
grep 'ab::mymodule::hello' modules/mymodule/mymodule.sh
grep 'ab::mymodule::hello' modules/mymodule/manifest.sh
```

### ❌ `AB_MODULE_REQUIRES: command curl not found`

```
[ab::import] FATAL: module http requires 'curl' but it is not available
```

**Fix:**

```bash
# Install the required command
# Ubuntu/Debian:
sudo apt-get install -y curl

# macOS:
brew install curl

# Or check capability availability:
ab::capability::has http
ab::capability::backend http   # → curl or wget
```

---

## Async Task Issues

### ❌ `ab::task::run_async` blocks instead of returning immediately

**Cause (MOST COMMON):** Using `$()` to capture the task ID.

```bash
# ❌ WRONG — $() creates a subshell that waits for the background job
TID="$(ab::task::run_async sleep 10)"   # blocks for 10 seconds!

# ✅ CORRECT — direct call, task ID in _AB_TASK_LAST_ID
ab::task::run_async sleep 10
TID="${_AB_TASK_LAST_ID}"              # returns immediately
```

**Why:** `$()` creates a subshell. The shell waits for all its background jobs before the subshell
exits (even after `disown`). This effectively serializes the async task.

### ❌ `ab::task::is_running` returns false immediately

Same root cause as above — using `$()`.

```bash
# ❌ WRONG
TID="$(ab::task::run_async sleep 5)"
ab::task::is_running "${TID}"   # false — task already finished in $() subshell

# ✅ CORRECT
ab::task::run_async sleep 5
TID="${_AB_TASK_LAST_ID}"
ab::task::is_running "${TID}"   # true — task is running asynchronously
```

### ❌ Task output is empty

```bash
ab::task::run_async my_function
TID="${_AB_TASK_LAST_ID}"
ab::task::wait "${TID}"
ab::task::output "${TID}"   # empty!
```

**Causes:**

1. **Function writes to stderr instead of stdout:**

```bash
# Wrong: goes to stderr, not captured by run_async
my_function() { echo "result" >&2; }

# Right: write to stdout
my_function() { echo "result"; }
```

2. **Function exits non-zero (task marked failed):**

```bash
ab::task::status "${TID}"   # check: done or failed?
ab::task::stderr "${TID}"   # check stderr for error message
```

3. **Task state directory was cleaned up:**

```bash
# Check if state files exist
ls /tmp/astrabash.tasks.$$/   # $$ must be the parent PID
```

### ❌ `_AB_TASK_LAST_ID` has the wrong task ID

**Cause:** Multiple `run_async` calls without saving the ID after each one.

```bash
# ❌ WRONG — loses T1 after the second run_async
ab::task::run_async job1
ab::task::run_async job2
T1="${_AB_TASK_LAST_ID}"   # gets job2's ID, not job1's!

# ✅ CORRECT — capture immediately after each run_async
ab::task::run_async job1; T1="${_AB_TASK_LAST_ID}"
ab::task::run_async job2; T2="${_AB_TASK_LAST_ID}"
```

---

## Lock & Concurrency Issues

### ❌ Lock not working across processes

**Cause:** `AB_LOCK_DIR` is not exported — each process uses its own directory.

```bash
# ❌ WRONG — each process sees a different lock
AB_LOCK_DIR=/tmp/my-locks   # not exported
source astrabash.sh

# ✅ CORRECT — export so child processes inherit it
export AB_LOCK_DIR=/var/run/myapp/locks
mkdir -p "${AB_LOCK_DIR}"
source astrabash.sh
```

### ❌ `ab::lock::acquire` waits forever

**Cause:** Holder process died without releasing the lock; stale lock not detected.

```bash
# Auto-recovery: the NEXT ab::lock::acquire on this name removes it for
# you (holder verified dead + lock dir >= 2 s old). There is no
# ab::lock::force_release in the API — a live holder's lock is never
# torn down behind its back; coordinate with the holder instead.

# Or manually:
rm -rf "${AB_LOCK_DIR}/resource_name.lock"
```

**Prevention:**

```bash
# Always release in EXIT trap
cleanup() {
  ab::lock::release "resource_name" 2>/dev/null || true
}
ab::signal::on EXIT cleanup

# Or use the 'with' helper (auto-releases on any exit):
ab::lock::with_timeout 30 "resource_name" do_work
```

### ❌ `mkdir: cannot create directory: Permission denied`

```bash
# Fix: use a directory your user owns
export AB_LOCK_DIR="${HOME}/.local/run/astrabash/locks"
mkdir -p "${AB_LOCK_DIR}"
```

---

## Shell Compatibility Issues

### ❌ `${var^^}` fails on Zsh

```
zsh: bad substitution: ${var^^}
```

**Cause:** `${var^^}` (uppercase) is Bash 4+ syntax. Zsh uses `${(U)var}`.

```bash
# ❌ WRONG — Bash-only
upper="${name^^}"

# ✅ CORRECT — portable
upper="$(ab::compat::upper "${name}")"
# Or:
ab::import str
upper="$(ab::str::upper "${name}")"
```

### ❌ `declare -A: not found` on Zsh

```bash
# ❌ WRONG — Bash-specific
declare -A my_map

# ✅ CORRECT — portable
ab::compat::declare_assoc my_map
ab::compat::assoc_set my_map "key" "value"
ab::compat::assoc_get my_map "key"
```

### ❌ `${#assoc[@]}: unbound variable` on Bash 4.x

```
bash: _AB_CACHE_L1: unbound variable
```

**Cause:** Bash 4.x raises "unbound variable" for `${#assoc[@]}` on empty associative arrays
under `set -u`. Fixed in AstraBash v2.3.0.

```bash
# Update to latest version
cd ~/.local/share/astrabash
git pull origin main
bash bin/ab generate
```

### ❌ Scripts work in Bash but fail in Zsh with glob errors

```
zsh: no matches found: *.log
```

**Cause:** Zsh globbing is stricter — unmatched patterns error by default.

```bash
# Option 1: use arrays properly
declare -a logs
logs=( *.log )   # safe in both shells when files exist

# Option 2: null-glob (Zsh)
setopt NULL_GLOB 2>/dev/null || true

# Option 3: check before expanding
if ls *.log 2>/dev/null | grep -q .; then
  process_logs *.log
fi
```

---

## Performance Issues

### ❌ Slow boot in CI (2-4 seconds)

See [Boot Performance by Mode](Performance-Guide#boot-performance-by-mode).

**Quick fix:**

```bash
export AB_BOOT_MODE=ultra
# Requires: bash bin/ab generate && git add generated/ && git commit
```

### ❌ Script is slow — where is the time going?

```bash
# Enable the profiler
AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1 | grep '\[profiler\]'

# Or add manual checkpoints:
ab::profiler::checkpoint "after_boot"
ab::import task
ab::profiler::checkpoint "after_import"
# ... your work ...
ab::profiler::checkpoint "after_work"
ab::profiler::summary
```

### ❌ `ab::task::run_async` seems slow

**Check:** Are you using `$()` to capture the ID? That blocks execution.

```bash
# Time it correctly:
SECONDS=0
ab::task::run_async sleep 1
TID="${_AB_TASK_LAST_ID}"
echo "run_async took: ${SECONDS}s"   # should be ~0.002s
```

---

## Plugin Issues

### ❌ Plugin not activating

```bash
# Check AB_PLUGINS_ENABLED
echo "AB_PLUGINS_ENABLED=${AB_PLUGINS_ENABLED}"   # must be 1

# Check individual plugin disabled
echo "AB_PLUGIN_MYPLUGIN_ENABLED=${AB_PLUGIN_MYPLUGIN_ENABLED:-1}"

# Check plugin directory structure
ls plugins/myplugin/plugin.sh
ls plugins/myplugin/plugin.manifest

# Check plugin is registered
bash -c '
  source astrabash.sh
  ab::plugin::list
'

# Check version compatibility
source plugins/myplugin/plugin.manifest
echo "Plugin requires AstraBash >= ${AB_PLUGIN_MIN_RUNTIME}"
echo "Current: ${AB_VERSION}"
```

### ❌ Plugin causes unexpected behavior or extra log output in tests

**Always disable plugins in test files:**

```bash
# At the TOP of every test file, before source
AB_PLUGINS_ENABLED=0    # ← MUST come before source
source "${AB_ROOT_DIR}/astrabash.sh"
```

### ❌ Plugin event handlers fire multiple times

**Cause:** Forgetting to `off` in `on_deactivate`.

```bash
# ❌ WRONG — handler accumulates on each activation
ab::plugin::myplugin::on_deactivate() {
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  # Missing: ab::events::off "ERROR_THROWN" ab::plugin::myplugin::_on_error
}

# ✅ CORRECT
ab::plugin::myplugin::on_deactivate() {
  _AB_PLUGIN_MYPLUGIN_ACTIVE=0
  ab::events::off "BOOT_COMPLETE" ab::plugin::myplugin::_on_boot
  ab::events::off "ERROR_THROWN"  ab::plugin::myplugin::_on_error
}
```

---

## Test Suite Issues

### ❌ `(( counter++ ))` causes test suite to exit

```bash
# ❌ WRONG — exits with code 0 when counter=0 under set -e
(( counter++ ))

# ✅ CORRECT
counter=$(( counter + 1 ))
# Or:
(( counter++ )) || true
```

### ❌ Tests interfere with each other

```bash
# Use mktemp for lock directories
export AB_LOCK_DIR; AB_LOCK_DIR="$(mktemp -d)"
trap 'rm -rf "${AB_LOCK_DIR}"' EXIT

# Use AB_CACHE_DIR per test
export AB_CACHE_DIR; AB_CACHE_DIR="$(mktemp -d)"
trap 'rm -rf "${AB_CACHE_DIR}"' EXIT
```

### ❌ `make test` hangs

**Cause:** A test file has a blocking `ab::task::wait` without a timeout.

```bash
# Add timeout to task wait
ab::task::wait "${TID}" 10   # 10-second timeout

# Or run tests with timeout
timeout 120 bash tests/modules/test_task.sh
```

---

## Generated Files Issues

### ❌ `autoload.map not found — falling back to scan mode`

```bash
# Generate the files
bash bin/ab generate

# Verify
ls -la generated/
wc -l generated/autoload.map         # ≥ 200 lines
wc -l generated/manifests.cache      # ≥ 29 lines
```

### ❌ Stale `autoload.map` after adding a module

**Symptom:** Module added but `ab::import mymodule` fails in `fast` mode but works in `scan` mode.

```bash
# Regenerate
bash bin/ab generate

# Or: re-run full build
bash bin/ab build
```

---

## Error Handling Issues

### ❌ Script exits at `(( counter++ ))` when counter=0

**Cause:** Under `set -e`, `(( expr ))` exits non-zero if the expression evaluates to 0 (falsy).

```bash
# ❌ EXITS when counter is 0
(( counter++ ))     # evaluates to 0 (the old value) → set -e exits

# ✅ SAFE alternatives
counter=$(( counter + 1 ))    # assignment never exits
(( counter++ )) || true       # explicit suppress
(( counter += 1 ))            # always non-zero result when count was 0
```

### ❌ `printf` interprets `%` or `-` in user input

```bash
# ❌ DANGEROUS
printf "${user_input}"         # %s, %n can crash/exploit
printf "${user_input}\n"       # still dangerous

# ✅ SAFE
printf '%s\n' "${user_input}"  # format string is fixed; user_input is an argument
```

---

## Getting More Help

1. **Run `bash bin/ab doctor`** — 160+ checks covering the full installation
2. **Check [FAQ](FAQ)** — most common questions answered
3. **Enable verbose logging:**
   ```bash
   export AB_LOG_LEVEL=DEBUG
   source astrabash.sh
   ```
4. **Enable profiler for timing issues:**
   ```bash
   AB_PROFILER_ENABLED=1 bash my-script.sh 2>&1
   ```
5. **Search [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues)** — similar issues may already be solved
6. **Ask in [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions)** — community support
7. **Report a bug:** [New Issue → Bug Report](https://github.com/Alqudimi/AstraBash/issues/new?template=bug_report.md)

When reporting a bug, include:

```bash
# Run this and paste the output
bash bin/ab doctor 2>&1 | head -50
bash -c '
  source astrabash.sh
  echo "AB_VERSION=${AB_VERSION}"
  echo "AB_SHELL=${AB_SHELL} ${AB_SHELL_VERSION}"
  echo "AB_BOOT_MODE=${AB_BOOT_MODE}"
  echo "Modules: $(ab::registry::list_modules | wc -w)"
'
```
