# Diagnostics

Tools and commands for diagnosing AstraBash installation and runtime issues.

---

## Built-In Diagnostics

### `ab doctor`

Comprehensive health check:

```bash
ab doctor
ab doctor --verbose
```

Checks:
- Shell version (Bash 4.4+ or Zsh 5.0+)
- `AB_ROOT_DIR` exists and contains expected files
- `generated/autoload.map` exists and is current
- `generated/manifests.cache` exists and is current
- All 14 runtime subsystems are loadable
- All 29+ modules are importable
- Lock subsystem works (creates and releases a test lock)
- Cache subsystem works (L1 and L2)
- Event system works (emit and receive a test event)

### `ab info`

Runtime state summary:

```bash
ab info
```

Output:
```
AstraBash Runtime Information
───────────────────────────
Version:      2.3.0
Shell:        bash (5.2.15)
Root dir:     /home/user/.local/share/astrabash
Boot mode:    fast
Plugins:      enabled (0 active)
Modules:      29 registered, 3 loaded
Lock dir:     /tmp/astrabash.locks
Cache dir:    ~/.cache/astrabash
Store dir:    ~/.local/share/astrabash/store
```

### `ab validate`

Validate all module manifests:

```bash
ab validate
ab validate --module str    # single module
```

Checks:
- All required manifest fields present
- `AB_MODULE_EXPORTS` functions exist in the module file
- Dependencies declared in `AB_MODULE_DEPS` exist
- No circular dependencies
- Load guard present in module file

---

## LSP Diagnostics

AstraBash has a skill for LSP diagnostics — see `.local/skills/diagnostics/SKILL.md`.

Run shellcheck diagnostics:

```bash
# All files
make shellcheck

# Single file
shellcheck modules/str/str.sh

# Specific rules
shellcheck --include=SC2034,SC2155 modules/task/task.sh
```

---

## Runtime Inspection

```bash
# What modules are currently loaded?
ab::registry::list_modules

# Registry statistics
ab::registry::stats
# → Modules registered: 29, loaded: 5

# Is a specific module loaded?
ab::registry::is_loaded "task" && echo "task is loaded"

# What functions does a module export?
ab inspect str
# → ID: str, Version: 1.0.0, Exports: ab::str::trim, ab::str::upper, ...

# Current lock state
ab::lock::list

# Current context state
ab::context::dump

# Active event handlers
ab::events::list   # print all EVENT → HANDLER mappings
```

---

## Performance Diagnostics

```bash
# Time boot in each mode
for mode in ultra minimal fast; do
  printf '%-10s: ' "${mode}"
  time AB_BOOT_MODE="${mode}" AB_PLUGINS_ENABLED=0 bash -c 'source astrabash.sh' 2>&1
done

# Profile module import times
AB_PROFILER_ENABLED=1 bash -c '
  source astrabash.sh
  ab::import task
  ab::import http
  ab::profiler::top_n 5
' 2>&1 | grep profiler

# Benchmark a module
ab bench str      # 10 rounds of str operations
```

---

## File System Check

```bash
# Verify installation structure
ls -la "${AB_ROOT_DIR}/"
ls -la "${AB_ROOT_DIR}/runtime/"
ls -la "${AB_ROOT_DIR}/modules/" | wc -l   # should be > 30
ls -la "${AB_ROOT_DIR}/generated/"          # autoload.map + manifests.cache

# Check map is current
wc -l "${AB_ROOT_DIR}/generated/autoload.map"   # should be > 200
head -3 "${AB_ROOT_DIR}/generated/manifests.cache"

# Find modules without tests
for mod in "${AB_ROOT_DIR}/modules"/*/; do
  name="$(basename "${mod}")"
  [[ -f "${AB_ROOT_DIR}/tests/modules/test_${name}.sh" ]] || \
    echo "Missing test: ${name}"
done

# Find modules without docs
for mod in "${AB_ROOT_DIR}/modules"/*/; do
  name="$(basename "${mod}")"
  grep -q "^## ${name}" "${AB_ROOT_DIR}/docs/api/index.md" 2>/dev/null || \
    echo "Missing docs: ${name}"
done
```

---

## Rollback

If an update breaks your installation, AstraBash checkpoints (via Replit) allow rolling back. Via git:

```bash
cd "${AB_ROOT_DIR}"
git log --oneline -10    # find last good commit
git checkout <commit>    # restore that state
bash bin/ab generate     # rebuild maps
```
