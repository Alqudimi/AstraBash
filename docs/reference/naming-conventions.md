# Naming Conventions

AstraBash enforces strict naming conventions across all code. Consistency is non-negotiable — it's what makes the namespace system work.

---

## Function Names

| Type | Pattern | Example |
|---|---|---|
| Public module function | `ab::<module>::<verb>` | `ab::str::trim` |
| Public plugin function | `ab::plugin::<name>::<verb>` | `ab::plugin::notify::send` |
| Internal module function | `_ab_<module>_<name>` | `_ab_str_expand_tabs` |
| Internal plugin function | `_ab_plugin_<name>_<fn>` | `_ab_plugin_notify_check_backend` |
| Runtime subsystem function | `ab::<subsystem>::<verb>` | `ab::registry::mark_loaded` |
| Internal runtime function | `_ab_<subsystem>_<name>` | `_ab_registry_rebuild` |

### Rules

1. **Public** = documented, stable across minor versions, in `AB_MODULE_EXPORTS`
2. **Internal** = undocumented, may change without notice, prefix `_`
3. **Module verbs** should be simple English words: `get`, `set`, `trim`, `upper`, `run`, `wait`
4. **Multi-word verbs** use underscore: `run_async`, `index_of`, `pad_left`
5. **Never** mix camelCase — use `snake_case` always

---

## Variable Names

| Type | Pattern | Example |
|---|---|---|
| Public env var | `AB_<NAME>` | `AB_BOOT_MODE` |
| Module internal var | `_AB_<MODULE>_<NAME>` | `_AB_LOG_LEVEL` |
| Plugin internal var | `_AB_PLUGIN_<NAME>_<VAR>` | `_AB_PLUGIN_NOTIFY_ACTIVE` |
| Module load guard | `_AB_MOD_<NAME>_LOADED` | `_AB_MOD_STR_LOADED` |
| Plugin load guard | `_AB_PLUGIN_<NAME>_LOADED` | `_AB_PLUGIN_EXAMPLE_LOADED` |
| Runtime internal | `_AB_<SUBSYSTEM>_<NAME>` | `_AB_REG_LOADED_COUNT` |
| Task ID (special) | `_AB_TASK_LAST_ID` | Set by `run_async` |

### Rules

1. `AB_*` variables are part of the public contract — document them
2. `_AB_*` variables are internal — never reference from outside the module
3. `<NAME>` and `<MODULE>` are ALWAYS UPPERCASE in variable names
4. `<name>` and `<module>` are ALWAYS lowercase in function names

---

## File Names

| Type | Pattern |
|---|---|
| Module implementation | `modules/<name>/<name>.sh` |
| Module manifest | `modules/<name>/manifest.sh` |
| Plugin implementation | `plugins/<name>/plugin.sh` |
| Plugin manifest | `plugins/<name>/plugin.manifest` |
| Module test | `tests/modules/test_<name>.sh` |
| Runtime test | `tests/runtime/test_<name>.sh` |
| Integration test | `tests/integration/test_<name>.sh` |
| Runtime subsystem | `runtime/<name>.sh` |

### Rules

1. Module name = directory name = `AB_MODULE_ID` in manifest
2. Plugin name = directory name = `AB_PLUGIN_ID` in manifest
3. Test files must be named `test_*.sh` — the runner discovers by this pattern
4. Never use hyphens in module/plugin names — use underscores

---

## Module IDs

Module IDs are lowercase, short, and unambiguous:

```
str     ← string manipulation
arr     ← array operations
math    ← integer arithmetic
log     ← structured logging
task    ← async task engine
store   ← key-value persistence
mutex   ← named mutexes
format  ← human-readable formatting
```

**NOT:**
```
stringUtils   ← camelCase — wrong
string-utils  ← hyphenated — wrong
strutils      ← unclear abbreviation — avoid
String        ← capitalized — wrong
```

---

## Event Names

Events are SCREAMING_SNAKE_CASE:

```bash
BOOT_START
BOOT_COMPLETE
MODULE_LOADED
ERROR_THROWN
PLUGIN_ACTIVATED
DEPLOYMENT_STARTED     # custom events follow same pattern
DATA_PROCESSED
```

---

## Environment Variable Naming

User-configurable:
```bash
AB_BOOT_MODE=fast
AB_LOG_LEVEL=info
AB_PLUGINS_ENABLED=1
AB_LOCK_DIR=/tmp/astrabash.locks
AB_LOG_FILE=/var/log/myapp.log
AB_PROFILER_ENABLED=0
AB_MUTEX_DIR=/tmp/astrabash.mutex
```

Per-plugin control:
```bash
AB_PLUGIN_MYPLUGIN_ENABLED=0    # disable single plugin
```

---

## Test Variable Names

```bash
TESTS_PASSED=0      # count of passed assertions
TESTS_FAILED=0      # count of failed assertions
```

Helper functions:
```bash
_t_ok()    # unconditional pass
_t_fail()  # unconditional fail
_t_eq()    # string equality
_t_ne()    # string inequality
_t_true()  # command exits 0
_t_false() # command exits non-0
_t_hdr()   # section header
```

The `_t_` prefix is reserved for the test infrastructure — do not use it for test helper functions you add.

---

## Consistency Checklist

Before submitting code, verify:

```
[ ] Functions in modules use ab::<name>::<verb> (public) or _ab_<name>_<fn> (internal)
[ ] Variables in modules use _AB_<NAME>_<VAR> (internal) or AB_<VAR> (public env)
[ ] Module directory name = AB_MODULE_ID = lowercase module name
[ ] Load guard uses _AB_MOD_<UPPERCASE_NAME>_LOADED
[ ] All public functions are listed in AB_MODULE_EXPORTS
[ ] No camelCase anywhere
[ ] No hyphens in identifiers (underscores only)
[ ] Event names are SCREAMING_SNAKE_CASE
[ ] Test helpers use _t_ prefix, test file variables use TESTS_PASSED/FAILED
```
