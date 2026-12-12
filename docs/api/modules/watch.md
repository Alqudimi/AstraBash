# watch — File System Watching | مراقبة الملفات والمجلدات

The `watch` module monitors files and directories for changes and runs your callbacks when events happen. It works in two modes: **inotify** (instant, Linux with `inotifywait` installed) and **polling** (universal fallback, checks every N seconds).

وحدة `watch` تراقب الملفات والمجلدات وتنفّذ دوالك عند حدوث الأحداث. تعمل في وضعين: **inotify** (فوري، لينكس مع `inotifywait`) و**الاستقصاء** (بديل شامل، يفحص كل N ثانية).

```bash
ab::import watch
```

| Function | Signature | What it does |
|---|---|---|
| `ab::watch::file` | `PATH CALLBACK [INTERVAL_SECS]` | Watch one file; callback gets `(path, EVENT)` |
| `ab::watch::dir` | `DIR CALLBACK [EVENTS] [INTERVAL_SECS]` | Watch a directory tree; callback gets `(affected_path, EVENT)` |
| `ab::watch::poll` | `PATH CALLBACK [INTERVAL_SECS]` | Poll-only mtime watcher; callback gets `(path, "MODIFY")` |
| `ab::watch::on_change` | `PATH CALLBACK [INTERVAL]` | Alias of `ab::watch::file` |
| `ab::watch::on_create` | `DIR CALLBACK` | `ab::watch::dir` subscribed to `create` |
| `ab::watch::on_delete` | `PATH CALLBACK` | `ab::watch::dir` subscribed to `delete` |
| `ab::watch::on_modify` | `PATH CALLBACK` | `ab::watch::file` |
| `ab::watch::debounce` | `WATCH_ID [MS]` | Minimum delay between two fires (default 500ms) |
| `ab::watch::stop` | `WATCH_ID` | Stop one watcher |
| `ab::watch::stop_all` | — | Stop every watcher |
| `ab::watch::list` | — | Print the active watcher table |

---

## The two calling contracts | عقدا الاستدعاء

**Contract A — direct call (full control).** Call the function directly, discard its stdout, then read the id from the global `_AB_WATCH_LAST_ID`. The watcher is registered in your shell: you can `ab::watch::stop` it later.

**العقد أ — الاستدعاء المباشر (تحكم كامل).** استدعِ الدالة مباشرة مع إفراغ طباعتها، ثم اقرأ المعرّف من المتغير العام `_AB_WATCH_LAST_ID`. المراقب مسجَّل في شلتك ويمكنك إيقافه لاحقًا بـ `ab::watch::stop`.

```bash
ab::watch::dir "${MON}" on_event "" 1 >/dev/null
WID="${_AB_WATCH_LAST_ID}"      # watch_1, watch_2, ...
# ... later ...
ab::watch::stop "${WID}"
```

**Contract B — `$()` capture (fire-and-forget).** Capturing the printed id also works: `WID="$(ab::watch::file ...)"` returns immediately (a watcher never holds your stdout pipe) and the watcher keeps working as a fire-and-forget handle that self-terminates when your script exits. The trade-off: it is NOT registered in your shell, so you cannot stop it by id — use Contract A when you need `stop`.

**العقد ب — الالتقاط بـ `$()` (إطلاق ونسيان).** التقاط المعرّف المطبوع يعمل أيضًا: `WID="$(ab::watch::file ...)"` يعيد فورًا (المراقب لا يحتجز أنبوب stdout الخاص بك أبدًا) ويستمر المراقب عملًا حتى خروج سكربتك ثم ينهي نفسه. المقايضة: غير مسجَّل في شلتك فلا يمكنك إيقافه بالمعرّف — استخدم العقد أ عند الحاجة للإيقاف.

---

## Watching files | مراقبة الملفات

### `ab::watch::file FILE CALLBACK [INTERVAL_SECS]`

Calls CALLBACK when the file changes. The callback receives `(path, EVENT)` — on the polling fallback the event is always `MODIFY`.

ينفّذ CALLBACK عند تغير الملف. يستقبل الكولباك `(path, EVENT)` — وفي وضع الاستقصاء يكون الحدث دائمًا `MODIFY`.

```bash
#!/usr/bin/env bash
set -euo pipefail
source ./astrabash.sh 2>/dev/null
ab::import watch log

on_config_change() {
  local path="$1" event="$2"
  ab::log::warn "Config changed (${event}) — reloading: ${path}"
  # ... reload your config here ...
}

ab::watch::file "/etc/myapp/config.ini" on_config_change 1 >/dev/null
trap 'ab::watch::stop_all' EXIT          # ALWAYS stop watchers on exit
ab::log::info "Watching config — Ctrl+C to quit"
while sleep 5; do :; done                 # keep the script alive
```

### `ab::watch::poll PATH CALLBACK [INTERVAL_SECS]`

Pure mtime polling (no inotify, no directory scanning). Callback receives `(path, "MODIFY")`. Use it when you explicitly want polling semantics.

استقصاء mtime صرف (بدون inotify وبدون مسح مجلدات). الكولباك يستقبل `(path, "MODIFY")`. استخدمه عندما تريد دلالات الاستقصاء صراحةً.

```bash
ab::watch::poll "/var/log/app.log" on_log_rotation 5 >/dev/null
```

---

## Watching directories | مراقبة المجلدات

### `ab::watch::dir DIR CALLBACK [EVENTS] [INTERVAL_SECS]`

- **With inotifywait**: `EVENTS` is the comma-separated `-e` list (default `modify,create,delete,move`); the callback receives the inotify event name.
- **Polling fallback**: `EVENTS` is ignored — every event kind is reported. The watcher diffs a path+mtime+size listing every `INTERVAL_SECS` (default 1) and calls the callback once per changed file with `CREATE`, `MODIFY` or `DELETE` and the affected file's path. **Filter on `$2` inside the callback.**

- **مع inotifywait**: `EVENTS` قائمة `-e` مفصولة بفواصل (الافتراضي `modify,create,delete,move`) ويستقبل الكولباك اسم حدث inotify.
- **وضع الاستقصاء**: يُتجاهل `EVENTS` — تُبلَّغ كل أنواع الأحداث. يقارن المراقب قائمة مسار+زمن+حجم كل `INTERVAL_SECS` (الافتراضي 1) وينفّذ الكولباك مرة لكل ملف متغير مع `CREATE` أو `MODIFY` أو `DELETE` ومسار الملف المتأثر. **رشِّح على `$2` داخل الكولباك.**

```bash
on_upload() {
  local path="$1" event="$2"
  case "${event}" in
    CREATE) ab::log::info "New upload: ${path}" ;;
    MODIFY) ab::log::info "Upload updated: ${path}" ;;
    DELETE) ab::log::warn "Upload removed: ${path}" ;;
  esac
}

ab::watch::dir "/var/data/uploads" on_upload "" 1 >/dev/null
```

> **Snapshot guarantee | ضمانة اللقطة:** the initial listing is taken in *your* shell, synchronously, before the watcher forks — a file that exists when you subscribe is never reported as `CREATE`.
> **ضمانة اللقطة:** تُؤخذ القائمة الأولى في شلتك *أنت* تزامنيًا قبل تفريع المراقب — الملف الموجود عند الاشتراك لا يُبلَّغ أبدًا كـ `CREATE`.

### `ab::watch::on_create DIR CALLBACK` / `ab::watch::on_delete PATH CALLBACK`

Convenience wrappers around `ab::watch::dir` with a single event. On the polling fallback ALL events are still delivered — filter on the callback's second argument. Event filtering by subscription requires inotify.

غلافان ملائمان حول `ab::watch::dir` بحدث واحد. في وضع الاستقصاء تبقى كل الأحداث تصل — رشِّح على الوسيط الثاني للكولباك. تصفية الأحداث بالاشتراك تتطلب inotify.

---

## Controlling watchers | التحكم بالمراقبين

### `ab::watch::stop WATCH_ID`

Stop one watcher and drop its registry entry (id, PID, callback, debounce).

يوقف مراقبًا واحدًا ويحذف سجلّه (المعرّف، PID، الكولباك، الديباونس).

### `ab::watch::stop_all`

Stop every watcher. **Always call it in your EXIT trap** — the module deliberately installs no trap of its own so it stays safe inside test harnesses and command substitutions.

يوقف كل المراقبين. **استدعِه دائمًا في فخ EXIT** — الوحدة لا تُثبّت فخًا خاصًا بها عمدًا لتبقى آمنة داخل منظومات الاختبار واستبدالات الأوامر.

```bash
trap 'ab::watch::stop_all' EXIT
```

### `ab::watch::list`

```
WATCH_ID        PID      CALLBACK
-----------------------------------------------
watch_1         4123     on_upload
watch_2         4155     on_config_change
```

---

## Debouncing | إزالة التكرار السريع

### `ab::watch::debounce WATCH_ID [MS]`

Minimum delay (milliseconds) between two callback firings of the same watcher — rapid bursts collapse into one fire. **Call it BEFORE starting the watcher** (the loop reads the value at boot) and key it by the id the watcher will receive. Without `[MS]` the default is 500; `0` disables. Events inside the window are dropped (not queued).

الحد الأدنى للفاصل (بالمللي ثانية) بين تنفيذين متتاليين للكولباك نفسه — التدفقات السريعة تنهار إلى تنفيذ واحد. **استدعِه قبل بدء المراقب** (تقرأه الحلقة عند الإقلاع) ومفتاحه هو المعرّف الذي سيتلقاه المراقب. بدون `[MS]` الافتراضي 500؛ و`0` يعطّله. الأحداث داخل النافذة تُهمَل (لا تُصفّ).

```bash
# The id sequence is a counter: predict the next id, then subscribe
ab::watch::debounce "watch_1" 1000
ab::watch::dir "${MON}" on_event "" 1 >/dev/null   # this gets watch_1
```

---

## Callback rules | قواعد الكولباك

1. **The callback runs in a background subshell.** It cannot modify your shell's variables — communicate through files.
   **الكولباك يعمل في subshell خلفي.** لا يستطيع تعديل متغيرات شلتك — تواصل عبر الملفات.
2. **Callback stdout is discarded BY DESIGN** (a watcher must never hold your stdout pipe). Use `ab::log::warn`/`ab::log::error` (stderr) or write files.
   **خرج الكولباك مُهمَل عمدًا** (المراقب يجب ألا يحتجز أنبوب stdout). استخدم `ab::log::warn`/`ab::log::error` (stderr) أو اكتب ملفات.
3. **A watcher dies with the script that created it.** Even if you forget `stop_all`, the poll loops self-terminate when the creating script's process dies (zombie-aware: a terminated-but-unreaped owner counts as dead). `stop_all` in an EXIT trap remains the clean way.
   **المراقب يموت بموت السكربت الذي أنشأه.** حتى لو نسيت `stop_all` تنتهي حلقات الاستقصاء ذاتيًا عند موت عملية السكربت المنشئ (مع وعي بالزومبي: المالك المنهَك غير المحصود يُعد ميتًا). ويبقى `stop_all` في فخ EXIT هو الطريقة النظيفة.
4. **Paths with spaces**: the polling fallback splits event lines on the first space — file names containing spaces lose the suffix. The inotify path has the same split. Keep watched trees space-free when possible.
   **المسارات ذات المسافات**: وضع الاستقصاء يقسم سطر الحدث على أول فراغ — أسماء الملفات ذات المسافات تفقد ذيلها. مسار inotify يقسمه أيضًا. اجعل الأشجار المراقبة خالية من المسافات إن أمكن.

---

## Troubleshooting quick reference | مرجع سريع للمشاكل

| Symptom | Cause | Fix |
|---|---|---|
| Callback never fires on content change | inotifywait missing + old behavior | Fixed in 2.3.7; upgrade. Fallback now diffs mtime+size |
| `WID` looks like `watch_1watch_1` | pre-2.3.7 double print | Fixed in 2.3.7 — captures are clean ids |
| Script hangs after `WID=$(ab::watch::file ...)` | pre-2.3.7 pipe hold | Fixed in 2.3.7 — watcher stdout is /dev/null |
| Watcher fires after the script exited | pre-2.3.7 zombie-blind liveness | Fixed in 2.3.7 — zombie owners count as dead |
| Debounce has no effect | set after the watcher started | Call `ab::watch::debounce` BEFORE the watcher starts |
| Callback can't set my variables | callbacks run in subshells | Communicate via files (see Callback rules) |

| العَرَض | السبب | الإصلاح |
|---|---|---|
| الكولباك لا ينفَّذ عند تغيير المحتوى | غياب inotifywait + السلوك القديم | أُصلح في 2.3.7؛ رقِّ. الاستقصاء يقارن الآن الزمن والحجم |
| `WID` يبدو `watch_1watch_1` | طباعة مزدوجة قبل 2.3.7 | أُصلح في 2.3.7 — الالتقاطات معرّفات نظيفة |
| السكربت يعلق بعد `WID=$(ab::watch::file ...)` | احتجاز الأنبوب قبل 2.3.7 | أُصلح في 2.3.7 — خرج المراقب إلى /dev/null |
| المراقب ينفَّذ بعد خروج السكربت | وعي الزومبي المفقود قبل 2.3.7 | أُصلح في 2.3.7 — مالك الزومبي يُعد ميتًا |
| الديباونس بلا أثر | ضُبط بعد بدء المراقب | استدعِ `ab::watch::debounce` قبل بدء المراقب |
| الكولباك لا يستطيع ضبط متغيراتي | الكولباكات في subshells | تواصل عبر الملفات (انظر قواعد الكولباك) |
