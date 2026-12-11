# hello — the smallest useful AstraBash program | أصغر برنامج مفيد

One file, three modules, zero configuration.
ملف واحد، ثلاث وحدات، صفر إعدادات.

## Run | التشغيل

```bash
bash examples/hello/hello.sh
```

## Expected output | الناتج المتوقع

```
2026-12-11T03:11:29 INFO Hello from AstraBash!
2026-12-11T03:11:29 INFO Uppercase:     ASTRABASH
2026-12-11T03:11:29 INFO 1536 bytes is: 1.0 KB
Done.
```

(The timestamp prefix is produced by the `log` module; `Done.` is the script's own `echo`.)

(بادئة الطابع الزمني من وحدة `log`؛ و`Done.` هي `echo` السكربت نفسه.)

## Line by line | سطرًا بسطر

| Line | Code | Why | السبب |
|---|---|---|---|
| 1 | `set -euo pipefail` | Fail fast: undefined variables and failed pipelines stop the script | فشل سريع: المتغيرات غير المعرفة والأنابيب الفاشلة توقف السكربت |
| 2 | `AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"` | Resolve the repo root relative to the script — works from any clone path | حساب جذر المستودع نسبة للسكربت — يعمل من أي مسار |
| 3 | `source "${AB_ROOT}/astrabash.sh" 2>/dev/null` | Boot the runtime; banner goes to stderr and is hidden | إقلاع بيئة التشغيل؛ اللافتة إلى stderr وهي مخفية |
| 4 | `ab::import str fmt log` | Lazy-load the three modules used below | تحميل الوحدات الثلاث المستخدمة أدناه |
| 5 | `NAME="$(ab::str::trim "   AstraBash   ")"` | `ab::str::trim STRING` strips leading/trailing whitespace | إزالة الفراغات الطرفية |
| 6 | `UPPER="$(ab::str::upper "${NAME}")"` | `ab::str::upper STRING` — ASCII uppercase | تحويل لأحرف كبيرة |
| 7 | `SIZE="$(ab::fmt::bytes 1536)"` | `ab::fmt::bytes N` → `1.0 KB` (1024-based, decimal labels, truncating) | تنسيق بايتات مقروء |
| 8 | `ab::log::info "..."` | Leveled logging — INFO/DEBUG go to **stdout**, WARN/ERROR/FATAL to **stderr** | سجلات بمستويات — INFO إلى stdout وWARN/ERROR/FATAL إلى stderr |

## Try next | جرّب بعدها

- Change `"   AstraBash   "` to your own name.
- Add `ab::log::warn "this goes to stderr"` and observe the stream difference with `1>/dev/null`.
- غيّر الاسم إلى اسمك، ثم أضف سطر `ab::log::warn` ولاحظ الفرق بين المجريين.
