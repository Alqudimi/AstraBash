# Autoloading System

The autoloading engine (`runtime/autoload.sh`) provides lazy loading for modules — installing stub functions at import time and sourcing the real module only when a stub is first called.

---

## How It Works

### Phase 1: Import (`ab::import task`)

```bash
ab::import task
```

1. Resolver computes topological load order: `[log, str, task]`
2. For each module (in order):
   a. Read `autoload.map` entry for each export
   b. Install a stub function for each export

The stub function:
```bash
ab::task::run_async() {
  # One-time lazy loader
  unset -f ab::task::run_async   # remove this stub
  source "${AB_ROOT_DIR}/modules/task/task.sh"  # load real module
  ab::task::run_async "$@"        # call the real function
}
```

### Phase 2: First Call

```bash
ab::task::run_async sleep 5
```

1. Stub function is invoked
2. Stub removes itself: `unset -f ab::task::run_async`
3. Stub sources `modules/task/task.sh` (all real functions defined)
4. Stub calls the real `ab::task::run_async sleep 5`
5. Call completes normally

### Phase 3: Subsequent Calls

```bash
ab::task::run_async sleep 3   # real function (stub is gone)
```

- The stub no longer exists
- The real function is called directly
- No overhead from stub lookup

---

## Autoload Map Format

The map file (`generated/autoload.map`) has one entry per line:

```
function_name=relative/path/to/module.sh
```

Example:
```
ab::str::trim=modules/str/str.sh
ab::str::upper=modules/str/str.sh
ab::str::lower=modules/str/str.sh
ab::task::run_async=modules/task/task.sh
ab::task::wait=modules/task/task.sh
```

The map is read once at import time — not at each call. This makes the lookup O(1) after the initial map read.

---

## Boot Mode Differences

| Mode | How Autoload Works |
|---|---|
| `fast` | Read `generated/autoload.map` — O(1) lookup per function |
| `ultra` | Read `generated/manifests.cache` — derive function list without `autoload.map` |
| `scan` | Scan all `manifest.sh` files — slower, but no pre-built map needed |
| `minimal` | No autoload — `ab::import` triggers on-demand manifest read |
| `preload` | `fast` + eager source all non-lazy modules (no stubs used for them) |

---

## Generating the Autoload Map

```bash
# After adding, removing, or changing module exports:
bash bin/ab generate

# What it does:
# 1. Scan all modules/*/manifest.sh
# 2. For each module, read AB_MODULE_EXPORTS
# 3. Write "export=module_path" to generated/autoload.map
# 4. Also write generated/manifests.cache (8-field pipe-separated)
```

**Always commit the generated files.** CI uses them and they are not regenerated automatically.

---

## Manual Autoload Map Inspection

```bash
# Count entries
wc -l generated/autoload.map
# → 250 (approximately)

# Find all functions for a module
grep '^ab::str::' generated/autoload.map

# Verify a specific function
grep '^ab::task::run_async=' generated/autoload.map
# → ab::task::run_async=modules/task/task.sh

# List modules with lazy loading
grep '|1|' generated/manifests.cache | cut -d'|' -f1
```

---

## Debugging Autoload Issues

### Function Not Found After Import

```bash
# Check if the function is in the map
grep "ab::mymodule::myfunc" generated/autoload.map

# If missing — check the manifest
grep "myfunc" modules/mymodule/manifest.sh

# If manifest is correct — regenerate
bash bin/ab generate
```

### Module Sources but Functions Undefined

```bash
# Manually source the module and check for syntax errors
bash -n modules/mymodule/mymodule.sh

# Source interactively
source modules/mymodule/mymodule.sh
declare -f ab::mymodule::myfunc   # should print the function
```

### Stub Not Replaced (Function Still a Stub After First Call)

This means the module file failed to define the function:
1. Check the module file syntax: `bash -n modules/mymodule/mymodule.sh`
2. Check the load guard doesn't prevent sourcing when it shouldn't
3. Check the function name exactly matches the export in the manifest

---

## Advanced: Custom Autoload Hooks

```bash
# Called before each stub replacement
ab::autoload::on_load() {
  local module_id="$1"
  ab::profiler::checkpoint "autoload:${module_id}"
}

# Called after each stub replacement
ab::autoload::on_loaded() {
  local module_id="$1"
  ab::events::emit "MODULE_LOADED" "${module_id}"
}
```
