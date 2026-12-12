# Troubleshooting Guide

Systematic diagnostics for every common AstraBash issue. Each entry includes the symptom, root cause, diagnostic commands, and the fix.

---

## Quick Diagnostics

Run these first when something goes wrong:

```bash
# Runtime health check
ab doctor

# Full version info
ab version
ab info

# Verify module registry
ab::registry::list_modules

# Check the autoload map
cat generated/autoload.map | head -20

# Boot with verbose output
AB_LOG_LEVEL=debug AB_BOOT_MODE=fast bash -c 'source astrabash.sh; echo OK'
```

---

## Installation Issues

### `ab: command not found`

**Symptom:** After install, running `ab` gives "command not found".

**Root cause:** `~/.local/bin` is not in `$PATH`.

**Fix:**
```bash
# Check current PATH
echo $PATH | tr ':' '\n' | grep local

# Add to PATH permanently
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

# Or install CLI to a path that's already in PATH
bash install.sh --bin-dir /usr/local/bin
```

**Verify:**
```bash
which ab
ab version
```

---

### Shell integration block appears twice in `.bashrc`

**Symptom:** Two `# AstraBash shell integration` blocks in `.bashrc`/`.zshrc`.

**Root cause:** `install.sh` was run multiple times without uninstalling.

**Fix:**
```bash
bash install.sh --uninstall
bash install.sh --yes
```

**Manual fix:** Edit `.bashrc` and remove one of the duplicate blocks (everything between `# AstraBash shell integration` and `# end AstraBash`).

---

### Module registry shows fewer than 20 modules

**Symptom:** `ab::registry::list_modules | wc -w` returns < 20.

**Root cause:** `generated/autoload.map` is missing, stale, or failed to generate.

**Diagnostic:**
```bash
ls -la generated/
cat generated/autoload.map | wc -l
```

**Fix:**
```bash
AB_ROOT_DIR=~/.local/share/astrabash
bash "${AB_ROOT_DIR}/bin/ab" generate

# Or from the source directory
bash bin/ab generate
```

---

### `source astrabash.sh` fails silently in Zsh

**Symptom:** Sourcing `astrabash.sh` under Zsh produces no output and functions are unavailable.

**Root cause:** Zsh version < 5.0, or `AB_ROOT_DIR` is not set.

**Diagnostic:**
```bash
zsh --version
echo $AB_ROOT_DIR
```

**Fix:**
```bash
# Upgrade Zsh (Ubuntu/Debian)
sudo apt-get install zsh

# Set AB_ROOT_DIR explicitly
export AB_ROOT_DIR="~/.local/share/astrabash"
source "${AB_ROOT_DIR}/astrabash.sh"
```

---

### `AB_ROOT_DIR` not set in non-interactive scripts

**Symptom:** `source astrabash.sh` works in interactive terminal but fails in cron or CI.

**Root cause:** Shell integration only loads in interactive shells (guarded by `$- == *i*`).

**Fix:** Set `AB_ROOT_DIR` explicitly in your scripts:
```bash
#!/usr/bin/env bash
export AB_ROOT_DIR="/home/user/.local/share/astrabash"
source "${AB_ROOT_DIR}/astrabash.sh"
```

Or use an absolute path in the shebang:
```bash
#!/usr/bin/env bash
source /opt/astrabash/astrabash.sh
```

---

## Boot Issues

### Slow boot times

**Symptom:** Script takes > 5 seconds to start.

**Diagnostic:**
```bash
# Measure boot time
time bash -c 'source astrabash.sh; ab::import log' 2>/dev/null

# Profile module load times
AB_PROFILER_ENABLED=1 source astrabash.sh
```

**Fixes:**
1. Use `AB_BOOT_MODE=minimal` and import only what you need
2. Ensure `generated/autoload.map` is current (`bash bin/ab generate`)
3. Use `AB_PLUGINS_ENABLED=0` in scripts that don't need plugins
4. Batch all `ab::import` calls at the top of the script

---

### `AB_BOOT_MODE=fast` falls back to scan mode

**Symptom:** You set `fast` mode but boot is still slow (scan speed).

**Root cause:** `generated/autoload.map` is missing or empty.

**Diagnostic:**
```bash
ls -la generated/autoload.map
wc -l generated/autoload.map
```

**Fix:**
```bash
bash bin/ab generate
# Verify
head -5 generated/autoload.map
```

---

### Plugin loading errors at boot

**Symptom:** Boot prints `[plugin:xxx] error` or plugin activation fails.

**Diagnostic:**
```bash
# Boot without plugins
AB_PLUGINS_ENABLED=0 source astrabash.sh

# Boot with verbose logging
AB_LOG_LEVEL=debug AB_PLUGINS_ENABLED=1 source astrabash.sh 2>&1 | head -50
```

**Fix:** Identify the failing plugin from the error output, then:
```bash
# Disable the specific plugin
AB_PLUGIN_MYPLUGIN_ENABLED=0 source astrabash.sh

# Or disable all plugins
AB_PLUGINS_ENABLED=0 source astrabash.sh
```

---

## Module Issues

### `ab::import` fails with "module not found"

**Symptom:** `ab::import mymodule` prints "module not found" or is silently skipped.

**Diagnostic:**
```bash
# Check if module is registered
ab::registry::list_modules | grep mymodule

# Check module directory exists
ls modules/mymodule/

# Check manifest
cat modules/mymodule/manifest.sh
```

**Fix:**
```bash
# Module exists but isn't registered — regenerate map
bash bin/ab generate
AB_BOOT_MODE=scan source astrabash.sh   # rescan manifests
```

---

### Function not found after import

**Symptom:** `ab::import mymodule` succeeds but calling `ab::mymodule::func` gives "command not found".

**Diagnostic:**
```bash
# Check the exports list in manifest
grep AB_MODULE_EXPORTS modules/mymodule/manifest.sh

# Verify function is defined in the module file
grep "^ab::mymodule::func" modules/mymodule/mymodule.sh

# Check load guard
grep "_AB_MOD_MYMODULE_LOADED" modules/mymodule/mymodule.sh
```

**Fix:** Ensure the function name exactly matches what's in `AB_MODULE_EXPORTS` (including namespace prefix).

---

### Module loaded twice (state reset)

**Symptom:** Module internal state is reset unexpectedly.

**Root cause:** The load guard is missing or incorrect.

**Fix:** The first two executable lines of every module must be:
```bash
[[ -n "${_AB_MOD_<NAME>_LOADED:-}" ]] && return 0
readonly _AB_MOD_<NAME>_LOADED=1
```

The `:-` default expansion is critical — without it, `set -u` causes an unbound variable error.

---

## Async Task Issues

### `is_running` always returns false immediately

**Symptom:** A task that should be running is immediately reported as done.

**Root cause:** Using `$()` with `run_async` — the subshell blocks until the task finishes.

**Diagnostic:**
```bash
# WRONG — this blocks:
TID="$(ab::task::run_async sleep 10)"

# Check with:
ab::task::status "${TID}"   # will show "done" immediately
```

**Fix:**
```bash
# CORRECT — direct call
ab::task::run_async sleep 10
TID="${_AB_TASK_LAST_ID}"
ab::task::is_running "${TID}"   # now correctly shows "running"
```

---

### `ab::task::wait` hangs indefinitely

**Symptom:** `ab::task::wait "${TID}"` never returns.

**Root cause:** Task crashed before writing its status file, or PID was reused.

**Diagnostic:**
```bash
# Check task state files
ls /tmp/astrabash.tasks.$$/
cat /tmp/astrabash.tasks.$$/task_1.status
cat /tmp/astrabash.tasks.$$/task_1.rc

# Check if process is still alive
ab::task::status "${TID}"
```

**Fix:**
```bash
# Cancel a stuck task
ab::task::cancel "${TID}"

# Or cancel all tasks and clean up
ab::task::cancel_all
ab::task::cleanup
```

---

### Tasks fail with "set -e exits on task counter"

**Symptom:** Script exits unexpectedly when a task completes, with exit code 1.

**Root cause:** `(( counter++ ))` in task internals exits 1 when counter is 0.

**Diagnostic:** This is a known pattern bug — if you see it in your own code:
```bash
# WRONG
(( running_tasks++ ))

# CORRECT
running_tasks=$(( running_tasks + 1 ))
```

This is fixed in AstraBash >= 2.1.0. If you see it, update to the latest version.

---

## Lock Issues

### Lock never times out

**Symptom:** `ab::lock::acquire "name" 5` blocks forever instead of timing out after 5s.

**Root cause:** This was a bug in versions < 2.1.0 (inverted awk condition). Update:
```bash
ab version   # check version
git pull && bash install.sh --yes  # update
```

---

### Cross-process mutex not working (subshells see no contention)

**Symptom:** Two processes acquire the same lock simultaneously.

**Root cause:** `AB_LOCK_DIR` is not exported, so subprocesses use a different path.

**Fix:**
```bash
# WRONG
AB_LOCK_DIR="/tmp/my.locks"
# subshells won't see this

# CORRECT
export AB_LOCK_DIR="/tmp/my.locks"
# now all child processes share the path
```

**Also wrong:** Including `$$` in the lock directory path:
```bash
# WRONG — each process gets a different directory
AB_LOCK_DIR="/tmp/locks.$$"
```

---

### Stale locks after a crash

**Symptom:** Application crashed but the lock directory still exists, preventing new acquisitions.

**Root cause:** Normally auto-resolved. If auto-recovery fails:

**Fix:**
```bash
# Check what locks exist and who holds them
ab::lock::list

# Manually remove a specific stale lock (if holder PID is confirmed dead)
rm -rf /tmp/astrabash.locks/mylock.lock

# Or clean all locks
ab::lock::cleanup
```

---

## Testing Issues

### Tests exit with code 1 at start (before any assertions)

**Symptom:** Test file immediately exits with code 1 or similar.

**Root cause:** `(( TESTS_PASSED++ ))` — counter is 0 at start, arithmetic expression exits 1 under `set -e`.

**Fix:** All test helpers in the official template already use safe arithmetic. If you wrote custom helpers:
```bash
# WRONG
(( TESTS_PASSED++ ))

# CORRECT
TESTS_PASSED=$(( TESTS_PASSED + 1 ))
```

---

### `is_running` assertions are flaky

**Symptom:** Test sometimes passes, sometimes fails for `ab::task::is_running`.

**Root cause:** Task finishes before `is_running` is called — sleep duration too short.

**Fix:** Use at least `sleep 2` for tasks used in `is_running` tests:
```bash
ab::task::run_async sleep 2   # not sleep 0.05
TID="${_AB_TASK_LAST_ID}"
ab::task::is_running "${TID}"  # reliably true
```

---

### Tests pollute each other via shared lock state

**Symptom:** Lock tests fail inconsistently; passing individually but failing in suite.

**Fix:** Use `mktemp -d` for each test run's lock directory:
```bash
export AB_LOCK_DIR
AB_LOCK_DIR="$(mktemp -d)"
source "${AB_ROOT_DIR}/runtime/lock.sh"
# ... tests ...
ab::lock::cleanup
rm -rf "${AB_LOCK_DIR}"
```

---

## Shell Compatibility Issues

### Script works in Bash but fails in Zsh

**Symptom:** `${var^^}` (uppercase) works in Bash but causes Zsh syntax error.

**Root cause:** Bash-specific parameter expansion syntax.

**Fix:** Use the compat layer:
```bash
# WRONG (Bash-only)
upper="${var^^}"

# CORRECT (cross-shell)
ab::import str
upper="$(ab::str::upper "${var}")"

# Or with compat layer directly
if [[ "${AB_SHELL}" == "zsh" ]]; then
  upper="${(U)var}"
else
  upper="${var^^}"
fi
```

---

### `shfmt` fails on certain files

**Symptom:** `make fmt-check` fails on `astrabash.sh`, `runtime/compat.sh`, or similar.

**Root cause:** These files contain Zsh-specific syntax (`${(%):-%x}`) that shfmt cannot parse.

**Fix:** These files are in `SHFMT_EXCLUDE` in the Makefile and should never be passed to shfmt. Do not remove them from `SHFMT_EXCLUDE`.

---

## Performance Issues

### `str::trim` or other string ops are slow

**Symptom:** String operations in a loop take seconds.

**Root cause:** Each operation spawns a subshell via `$()`.

**Fix:** Use built-in Bash parameter expansion for high-frequency operations:
```bash
# SLOW — subshell per iteration
for file in "${files[@]}"; do
  trimmed="$(ab::str::trim "${file}")"
done

# FAST — no subshell
ab::import str
for file in "${files[@]}"; do
  trimmed="${file#"${file%%[![:space:]]*}"}"  # or use builtin
  trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
done
```

For the highest-frequency loops, profile first:
```bash
AB_PROFILER_ENABLED=1 bash my-script.sh
```

---

## HTML / Template Issues

### `escape_html` corrupts output (e.g., `<` becomes `<lt;`)

**Symptom:** HTML escaping produces wrong output on Bash 5.2+.

**Root cause:** Bash 5.2 changed `&` in parameter expansion replacements to be the matched text. This is a known bug fixed in AstraBash >= 2.1.0.

**Fix:** Update to AstraBash 2.3.0+ which uses `sed` for HTML escaping.

---

## Getting More Help

If you can't find your issue here:

1. **Check the FAQ:** [FAQ.md](FAQ.md)
2. **Run health check:** `bash tests/integration/test_health_check.sh`
3. **Search issues:** [GitHub Issues](https://github.com/Alqudimi/AstraBash/issues)
4. **Open a new issue** with the [Bug Report Template](https://github.com/Alqudimi/AstraBash/issues/new?template=bug_report.md)
5. **Ask in Discussions:** [GitHub Discussions](https://github.com/Alqudimi/AstraBash/discussions)

When reporting, always include:
```bash
ab version
bash --version
zsh --version 2>/dev/null || echo "zsh not installed"
ab doctor
```

---

## رسائل الأخطاء الشائعة → السبب → الحل | Common Error Messages → Cause → Fix

كل رسالة في هذا الجدول **أُعيد إنتاجها فعليًا** على الإصدار 2.3.7 قبل كتابة سطرها — النص الحرفي للخطأ مأخوذ من التنفيذ لا من الذاكرة. Every message below was **actually reproduced** on 2.3.7 before this table was written.

### المتصفح السريع | Quick triage

ابدأ دائمًا بـ `ab doctor` ثم `ab health --verbose` — يكشفان غالبية الأسباب في هذا الجدول آليًا.

### الجدول | The table

| الرسالة (حرفيًا) | السبب الجذري | الحل |
|---|---|---|
| `✖ Unknown command: X`<br>`Run 'ab help' for usage.` | أمر غير موجود في `bin/ab` — خطأ إملائي غالبًا | `bash bin/ab help` لعرض الأوامر؛ `ab info` يلخص الحالة |
| `[plugin:example] Error caught: [ERR_MODULE_NOT_FOUND] Module not registered: X` | `ab::import X` على وحدة غير منشورة — أو اسم وحدة صحيح لكن registry لم يُبنَ | `bash bin/ab build` ثم `ab list modules` للتأكد من الاسم الحرفي |
| `✖ Module not found: X` (من `ab deps`/`ab inspect`) | نفس الجذر — الاسم غير موجود في manifests | نفس الحل: `ab build` ثم تحقق من `modules/<name>/manifest.sh` |
| `[dotenv] WARN: file not found: PATH` | مسار .env خاطئ أو الملف لم يُنشأ بعد — لا يُجهض السكربت (تحذير) | تحقق من المسار النسبي لـ CWD؛ استخدم `ab::dotenv::get FILE KEY DEFAULT` بقيمة افتراضية |
| `[plugin:example] Error caught: [ERR_TIMEOUT] Could not acquire lock for: PATH` | قفل `file::lock` محتفوظ (مثيل آخر يعمل أو قفل متروك من عملية ماتت) | انتظر المالك أو احذف `PATH.lock` المتروك بعد التأكد أن المالك مات؛ استخدم مهلة قصيرة `ab::file::lock P 1` للفشل السريع |
| `[plugin:example] Error caught: [ERR_TIMEOUT] Command timed out after Ns: CMD` | `ab::proc::run_with_timeout` أجهض الأمر بعد المهلة — سلوك مقصود | زد المهلة أو قسّم العمل؛ رمز الخروج غير الصفري مقصود ليعالجه `if` |
| `[queue] WARN: to_array rejected unsafe array name: NAME` | اسم مصفوفة لا يطابق `^[A-Za-z_][A-Za-z0-9_]*$` — بوابة حقن (2.3.6) | مرر اسمًا معرفيًا نظيفًا؛ الرفض مقصود ويمنع تنفيذ أوامر |
| `[semver] invalid version: X` | صيغة إصدار تخالف semver | استخدم `MAJOR.MINOR.PATCH` (بإضافات اختيارية `-pre+build`) |
| `ab::json::get '{broken' key` يُرجع فارغًا بصمت | JSON مكسور — المدقق `ab::json::validate` هو الحكم | افحص بـ `ab::json::validate` أولًا؛ `json::get` لا يرشّح الأخطاء |
| الكولباك في watch لا يعدّل متغيراتي | الكولباك يعمل في subshell خلفي — بالتصميم | تواصل عبر ملفات (انظر docs/api/modules/watch.md قواعد الكولباك) |
| `STATUS` بعد `body=$(ab::http::get ...)` يقرأ 0 | قبل 2.3.7: الحالة تُضبط داخل subshell الاستبدال وتموت معه | رقِّ إلى 2.3.7 واقرأ `ab::http::status_code` (ملاحظة 2.3.7) |
| `wid=$(ab::watch::file ...)` يعطي `watch_1watch_1` أو يعلّق السكربت | قبل 2.3.7: طباعة مزدوجة للمعرف + احتجاز أنبوب stdout | رقِّ إلى 2.3.7 — الالتقاط يعيد معرفًا نظيفًا ويعيد فورًا |
| `set -e` يُجهض سكربتي داخل `ab::table::render` أو fmt | قبل 2.3.7: أنماط `((cond)) && action` يفشل مسارها الخاطئ برمز 1 | رقِّ إلى 2.3.7 (34 موقعًا حُولت إلى if) — أو غلّف النداء بـ `set +e ... set -e` مؤقتًا |
| `ab::math::median 1 2 3 4 5` يعطي قيمة خطأ | قبل 2.3.7: `read -ra` كان يقرأ أول سطر فقط من المدخلات | رقِّ إلى 2.3.7 — mapfile يجمع كل القيم |
| وصفة/دالة موثقة تعطي خطأ `command not found` | اسم دالة من توثيق قديم مزوّر — أو الوحدة غير مستوردة | تحقق بالوجود أولًا: `bash -c 'source astrabash.sh; ab::import X; type ab::X::fn'` |

### خط الأساس عند فشل كل شيء | Baseline when everything fails

```bash
bash bin/ab build        # يعيد بناء generated/ من الصفر (حتمي بايتًا-لبايت)
ab doctor                # فحص صحة البيئة
bash tests/runner.sh     # 69/69 يجب أن تكون خضراء على مستودع سليم
```
إن فشل runner على نسختك: انسخ آخر commit خضراء من CHANGELOG.md — الإصدار المعني حرفيًا هو آخر إصدار في أعلى الملف.

