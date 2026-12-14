# log — التسجيل المهيكل

**[English](log.md) | العربية**

وحدة `log` هي نظام التسجيل في الإطار: خمسة مستويات خطورة مع ترشيح رقمي
سريع، ثلاثة صيغ إخراج (`text` و`json` و`structured`)، إخراج إلى ملف مع
تدوير، مسار تدقيق (`audit`) يتجاوز ترشيح المستويات، و`trace` لسلسلة
الاستدعاء. كل شيء مدمجات bash خالصة — المسار الساخن بلا أي عمليات فرعية،
فالتسجيل داخل الحلقات الضيقة آمن.

```bash
ab::import log
```

> **ملاحظة الدقة (2026-12-15، AstraBash 2.3.12).** هذه الصفحة توثق واجهة
> `log` **الحقيقية** — كل الدوال الـ**18**، وكل مثال نُفِّذ قبل النشر
> (`scripts/verify_log_doc.sh`، 56 تأكيدًا). كانت النسخة السابقة من هذه
> الصفحة توثق واجهة خيالية (`ab::log::success` و`ab::log::section`
> و`ab::log::step` و`ab::log::field` و`ab::log::push_context`
> و`ab::log::pop_context` و`ab::log::is_debug` و`ab::log::at_level`)
> **ومتغيري بيئة** لا يقرأهما أي كود (`AB_LOG_LEVEL` و`AB_LOG_FILE`).
> لا شيء منها موجود — انظر قسم [«ما لا وجود له»](#ما-لا-وجود-له)
> و[تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** الدالتان `debug`/`info` تكتبان على **stdout**؛
> أما `warn`/`error`/`fatal` فتكتب على **stderr**. الرسائل دون المستوى
> الحالي تُرشَّح قبل أي عمل — لا يُطبع شيء ولا يصل شيء إلى الملف أيضًا.
> كل دالة مستوى تأخذ الرسالة كوسائط موضعية تُضم بمسافات (`"$*"`) — اقتبس
> الرسالة دائمًا. الألوان تُطبق تلقائيًا على الطرفية (TTY) وتُكتم عند
> التوجيه إلى أنبوب؛ والطوابع الزمنية مفعّلة افتراضيًا.

---

## البداية السريعة

سكربت كامل قابل للنسخ والتشغيل مباشرة:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh              # عدّل المسار حسب تثبيتك
ab::import log

ab::log::set_level INFO                    # أخفِ ضجيج DEBUG
ab::log::set_file "/tmp/myapp.log"         # إخراج ملف نصي عادي
ab::log::info "Service starting"           # ← إلى stdout + الملف
ab::log::warn "Disk usage at 78%"          # ← إلى stderr + الملف
ab::log::error "Connection refused"        # ← إلى stderr + الملف
ab::log::structured INFO "Backup done" bytes=34359738368 duration=41s
ab::log::audit "config_changed key=timeout"
```

عند تنفيذه على 2.3.12 (المسارات مدمجة للعرض؛ لافتة الإقلاع وأسطر الإضافات
التي يطبعها `source astrabash.sh` على stderr محذوفة هنا — الطوابع الزمنية
هي الوقت المحلي لآلة التنفيذ):

```
2026-12-14T19:08:34 INFO Service starting
2026-12-14T19:08:34 WARN Disk usage at 78%
2026-12-14T19:08:34 ERROR Connection refused
2026-12-14T19:08:34 INFO Backup done bytes=34359738368 duration=41s
AUDIT 2026-12-14T19:08:34 user=z config_changed key=timeout
```

(ذهبت `warn`/`error` إلى stderr — إن وجّهت stdout فقط فستظهر خارج الترتيب
أو لا تظهر إطلاقًا؛ هذا عمد حتى تستطيع أدوات التجميع فصل المسارات.
`user=z` هو اسم مستخدم آلة التنفيذ — على جهازك سيكون اسمك أنت.)

---

## المستويات والترشيح

خمسة مستويات، تُفحص ببوابة رقمية قبل أي عمل:

| المستوى | الرقم | يُطبع عندما يكون المستوى الحالي … | المسار |
|---|---|---|---|
| `DEBUG` | 0 | `DEBUG` | stdout |
| `INFO` | 1 | `DEBUG`، `INFO` | stdout |
| `WARN` | 2 | `DEBUG`، `INFO`، `WARN` | stderr |
| `ERROR` | 3 | `DEBUG`، `INFO`، `WARN`، `ERROR` | stderr |
| `FATAL` | 4 | دائمًا | stderr |

### `ab::log::set_level LEVEL`

يضبط الحد الأدنى للمستوى الذي سيصدر. يقبل أي حالة أحرف (`debug` و`DEBUG`
كلاهما يعمل). المستوى المجهول يطبع تحذيرًا على stderr ويترك المستوى الحالي
بلا تغيير.

```bash
ab::log::set_level DEBUG   # أظهر كل شيء
ab::log::set_level warn    # الأحرف الصغيرة مقبولة
ab::log::set_level bogus   # ← stderr: [log] WARN: invalid log level: bogus
                           # (المستوى يبقى WARN)
```

### `ab::log::get_level`

يطبع اسم المستوى الحالي (`DEBUG` … `FATAL`) — مفيد للتأكيدات والتشخيص.

```bash
ab::log::set_level WARN
echo "$(ab::log::get_level)"   # ← WARN
```

> **لا يوجد متغير بيئة `AB_LOG_LEVEL`.** الوحدة لا تقرأ أي متغير بيئة
> إطلاقًا؛ اضبطها حصريًا عبر `ab::log::set_level` بعد الاستيراد. (وثائق
> أقدم ادعت أن `export AB_LOG_LEVEL=debug` تعمل — هي لا تعمل؛ تُحقق
> 2026-12-15.)

---

## طباعة الرسائل

### `ab::log::debug MESSAGE…` / `ab::log::info MESSAGE…`

رسائل على stdout. الدالة `debug` تعود فورًا (بلا أي عمل إخراج) إلا إذا كان
المستوى `DEBUG`.

```bash
ab::log::set_level DEBUG
ab::log::debug "connecting to ${DB_HOST}:${DB_PORT}"   # يظهر
ab::log::set_level INFO
ab::log::debug "hidden now"                            # مُرشَّح، لا يطبع شيئًا
```

### `ab::log::warn MESSAGE…` / `ab::log::error MESSAGE…`

رسائل على stderr — يبقى stdout المستدعي نظيفًا للأنابيب.

```bash
ab::log::warn "Disk usage at 78%"    # stderr
ab::log::error "Connection refused"  # stderr
```

### `ab::log::fatal MESSAGE…`

يصدر سجل `FATAL` على stderr ثم **يخرج من الشل برمز 1**. يقتل السكربت
المستدعي — هذا العقد نفسه، كونطاق `die`/`exit 1`. إذا كان
`AB_RUNTIME_DEBUG=1` مصدّرًا يُطبع تتبع مكدس (حتى 20 إطارًا) قبل الخروج.

```bash
ab::log::fatal "Cannot continue: no write access"   # يطبع سطر FATAL، خروج 1
```

```bash
# مُوضح في سكربت ابن:
$ bash -c 'source astrabash.sh; ab::import log;
           ab::log::info "before"; ab::log::fatal "cannot continue"'
2026-12-14T19:09:07 INFO before
2026-12-14T19:09:07 FATAL cannot continue          # رمز الخروج: 1
```

### `ab::log::trace MESSAGE…`

سجل بمستوى DEBUG يسبقه **سلسلة استدعاء الدوال** — سلسلة المستدعيين المبنية
من `FUNCNAME` في bash. صامت إلا إذا كان المستوى `DEBUG`.

```bash
my_func() { ab::log::trace "inside"; }
ab::log::set_level DEBUG
my_func
# ← 2026-12-14T19:12:04 DEBUG TRACE → my_func → main: inside
ab::log::set_level INFO
my_func
# ← (لا شيء)
```

السلسلة هي قائمة المستدعيين المبنية من `FUNCNAME` في bash: الدالة المباشرة،
ثم مستدعيها، وهكذا حتى `main` (النطاق العام للسكربت، يظهر عندما يعمل
السكربت كملف). في أعلى السكربت مباشرة تكون السلسلة `TRACE → main: <args>`
فقط.

---

## صيغ الإخراج

ثلاث صيغ تُختار بـ `ab::log::set_format`. تُطبق الصيغة على كل سجل مُصدر
(لكن ليس على `audit` — انظر أدناه).

### `ab::log::set_format FORMAT`

`text` (الافتراضي) | `json` | `structured`. أي قيمة أخرى تتصرف كـ`text`.

### text (الافتراضي)

```
<الطابع الزمني> <المستوى> <البادئة><الرسالة>
```

مثال بلا لون داخل أنبوب:

```
2026-12-14T19:09:26 INFO Backup complete
```

على الطرفية يُلوَّن المستوى (والطابع الزمني) بـANSI لكل مستوى — DEBUG رمادي،
INFO أبيض، WARN أصفر، ERROR أحمر، FATAL أحمر عريض. الدالة
`ab::log::enable_color` تفرض اللون حتى داخل الأنبوب؛ و`ab::log::disable_color`
تفرض النص العادي.

### json

سطر واحد، لأدوات تجميع السجلات:

```bash
ab::log::set_format json
ab::log::info "Backup complete"
# ← {"ts":"2026-12-14T19:09:26","level":"INFO","msg":"Backup complete"}
```

مفتاح `ts` موجود دائمًا — سلسلة فارغة عند تعطيل الطوابع الزمنية. المحارف
`\` وعلامات الاقتباس المزدوجة في الرسالة تُهرَّب (`\` ← `\\` و`"` ← `\"`)
والمرسل لم يعد يعيد تفسيرها (أُصلح في 2.3.12 — الرسائل المحتوية على `\`
كانت تصدر JSON غير صالح):

```bash
ab::log::info 'path=C:\Users temp'
# ← {"ts":"2026-12-14T19:09:26","level":"INFO","msg":"path=C:\\Users temp"}
```

السطر JSON حقيقي — مُتحقق بإعادة تمريره عبر محلل. تنبيه: المهرِّب يعالج
المحارف `\` وعلامات الاقتباس، لا الأسطر الجديدة — أبقِ رسائل السجل سطرًا
واحدًا إذا كان محلل سيستهلكها.

### structured

نمط `key=value` لأنابيب grep أولًا:

```bash
ab::log::set_format structured
ab::log::info "Backup complete"
# ← ts=2026-12-14T19:09:26 level=INFO msg="Backup complete"
```

---

## الحقول المهيكلة

### `ab::log::structured LEVEL MESSAGE [KEY=VALUE…]`

دالة مستوى تُلحق حقول `key=value` يوفرها المستدعي إلى الرسالة. الحقول نص
عادي يُلحق كما هو (بلا تحقق ولا اقتباس) — هي بيانات لا يفككها كود الوحدة.

```bash
ab::log::set_format text
ab::log::structured INFO "Backup done" bytes=34359738368 duration=41s
# ← 2026-12-14T19:09:26 INFO Backup done bytes=34359738368 duration=41s

ab::log::set_format structured
ab::log::structured INFO "Backup done" bytes=1024
# ← ts=2026-12-14T19:09:26 level=INFO msg="Backup done bytes=1024"
```

---

## الإخراج إلى ملف

### `ab::log::set_file PATH`

يوجّه كل سجل مُصدر (INFO فأعلى حسب المستوى الحالي، وأسطر `AUDIT` المرتبطة
بالملف) إلى `PATH` **بنص عادي — بلا رموز ANSI** — مع الحفاظ على سلوك
stdout/stderr المعتاد. يُنشأ المجلد الأب إن كان مفقودًا. استدعها بسلسلة
فارغة لتعطيل الإخراج إلى الملف.

```bash
ab::log::set_file "/var/log/myapp/deploy.log"   # المجلد يُنشأ تلقائيًا
ab::log::info "Deploy started"                  # ← stdout والملف معًا
ab::log::warn "Disk usage at 78%"               # ← stderr والملف معًا
ab::log::debug "not emitted"                    # ← دون المستوى: لا شيء في أي مكان
ab::log::set_file ""                            # تعطيل التسجيل إلى ملف
```

كل سطر ملف له شكل صيغة text نفسه بلا ألوان:
`<ts> <LEVEL> <PREFIX><MESSAGE>`.

### `ab::log::rotate [MAX_BYTES]`

يدوّر ملف السجل الحالي عندما يبلغ `MAX_BYTES`
(الافتراضي `10485760` = 10 ميغابايت). يُعاد تسمية الملف إلى
`<file>.<YYYYMMDDHHMMSS>.bak` ويُعلن سجل `INFO` عن التدوير. تحت الحد، أو
بلا ملف مضبوط، لا تعمل صامتة.

```bash
dd if=/dev/zero of=/tmp/rot/app.log bs=1 count=2000 2>/dev/null
ab::log::set_file "/tmp/rot/app.log"
ab::log::rotate 1000
# ← 2026-12-14T19:09:26 INFO Log rotated: /tmp/rot/app.log.20261214190926.bak
ab::log::rotate 10485760
# ← (لا شيء — الملف الجديد أقل من الحد بكثير)
```

### `ab::log::flush`

عملية متعمَّدة بلا عمل تعيد 0 — كتابات الشل متزامنة فلا شيء يُفرغ. هي موجودة
حتى تستدعيها السكربتات المكتوبة على أساس مسجلات مخزَّنة بلا قلق.

---

## مسار التدقيق

### `ab::log::audit MESSAGE`

سجل امتثال **يتجاوز ترشيح المستويات كليًا**: يُطبع دائمًا على stdout (بغض
النظر عن المستوى الحالي) ويُلحق بالملف إذا كان مضبوطًا. شكل السجل:
`AUDIT <ts> user=<اسم المستخدم> <msg>` (يهبط `user` إلى `unknown` إذا فشل
`id -un`). لاحظ أنه يستخدم شكل `AUDIT` العادي دائمًا حتى لو كانت الصيغة
`json`.

```bash
ab::log::set_level FATAL          # اكتم كل شيء آخر
ab::log::audit "config_changed key=timeout"
# ← AUDIT 2026-12-14T19:08:34 user=z config_changed key=timeout
```

---

## المفاتيح

### `ab::log::enable_color` / `ab::log::disable_color`

يُكتشف اللون تلقائيًا عند الاستيراد: مفعَّل على الطرفية، معطَّل عندما يكون
stdout أنبوبًا أو ملفًا. هاتان الدالتان تتجاوزان الحالة بالاتجاهين —
`enable_color` يفرض رموز ANSI حتى داخل الأنبوب؛ و`disable_color` يفرض النص
العادي حتى على الطرفية.

```bash
ab::log::disable_color                 # عادي دائمًا
ab::log::enable_color                  # ملون دائمًا (رموز ANSI حتى داخل $(…))
```

### `ab::log::enable_timestamps` / `ab::log::disable_timestamps`

الطوابع الزمنية (الوقت المحلي، `%Y-%m-%dT%H:%M:%S`) مفعّلة افتراضيًا في كل
الصيغ. عطّلها لإخراج اختبارات أنظف.

```bash
ab::log::disable_timestamps
ab::log::info "no timestamp"    # ← INFO no timestamp
ab::log::enable_timestamps
ab::log::info "with timestamp"  # ← 2026-12-14T19:12:04 INFO with timestamp
```

---

## بادئة الرسالة

تكشف الوحدة متغيرًا عامًا واحدًا قابلًا للضبط: **`_AB_LOG_PREFIX`**. اضبطه
بعد الاستيراد وستسبق كل سجل مُصدر (وكل سطر ملف) — مفيد لوسم العمليات
أو البيئات.

```bash
_AB_LOG_PREFIX="[deploy] "
ab::log::info "starting"    # ← 2026-12-14T19:09:26 INFO [deploy] starting
```

---

## مثال إنتاجي

سكربت أنابيب كامل قابل للنسخ والتشغيل بواجهة مُتحقق منها فقط:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh              # عدّل المسار حسب تثبيتك
ab::import log time

ab::log::set_level INFO                    # أخفِ ضجيج DEBUG
ab::log::set_file "/tmp/deploy-$(date +%Y%m%d).log"
ab::log::rotate 10485760                   # دوّر إذا بلغ الملف 10 ميغابايت

ab::time::timer_start "deploy"

STEPS=("lint" "test" "build" "push" "deploy")
for step in "${STEPS[@]}"; do
  ab::log::info "▶ ${step}"
  ab::log::structured INFO "${step} completed" step="${step}"
done

MS="$(ab::time::timer_stop "deploy")"
ab::log::info "All steps passed in ${MS}ms"
ab::log::audit "deploy completed steps=5"
```

عند تنفيذه على 2.3.12 (رمز الخروج 0؛ لافتة الإقلاع محذوفة، الطوابع الزمنية
محلية):

```
2026-12-14T19:09:07 INFO ▶ lint
2026-12-14T19:09:07 INFO lint completed step=lint
2026-12-14T19:09:07 INFO ▶ test
2026-12-14T19:09:07 INFO test completed step=test
2026-12-14T19:09:07 INFO ▶ build
2026-12-14T19:09:07 INFO build completed step=build
2026-12-14T19:09:07 INFO ▶ push
2026-12-14T19:09:07 INFO push completed step=push
2026-12-14T19:09:07 INFO ▶ deploy
2026-12-14T19:09:07 INFO deploy completed step=deploy
2026-12-14T19:09:07 INFO All steps passed in 4ms
AUDIT 2026-12-14T19:09:07 user=z deploy completed steps=5
```

يستقبل الملف `/tmp/deploy-<التاريخ>.log` الأسطر نفسها بنص عادي، بما فيها
سطر `AUDIT`.

---

## ما لا وجود له

هذه الأسماء تظهر في أمثلة أقدم ولقطات مولدة من نماذج الذكاء الاصطناعي. هي
**ليست جزءًا من الإطار** — استدعاء أي منها يفشل. البدائل المُتحقق منها في
الأقواس:

| الشبح | الواقع |
|---|---|
| `ab::log::success MSG` | `ab::log::info MSG` (لا يوجد مستوى success) |
| `ab::log::section TITLE` | `ab::log::info "── TITLE ──"` (اطبع الترويسة بنفسك) |
| `ab::log::step N TOTAL MSG` | `ab::log::info "[${N}/${TOTAL}] ${MSG}"` |
| `ab::log::field KEY VALUE` | `ab::log::structured INFO MSG "${KEY}=${VALUE}"` |
| `ab::log::push_context` / `ab::log::pop_context` | `_AB_LOG_PREFIX="[ctx] "` (بادئة عامة واحدة) |
| `ab::log::is_debug` | `[[ "$(ab::log::get_level)" == "DEBUG" ]]` |
| `ab::log::at_level LEVEL` | `ab::log::get_level` + مقارنتك الخاصة |
| `export AB_LOG_LEVEL=…` | `ab::log::set_level …` (لا يُقرأ أي متغير بيئة) |
| `export AB_LOG_FILE=…` | `ab::log::set_file …` (لا يُقرأ أي متغير بيئة) |
| `export AB_LOG_NO_COLOR=1` | `ab::log::disable_color` (لا يُقرأ أي متغير بيئة) |

انظر [تقرير تدقيق الدقة](../accuracy-audit.md) للمنهجية.

---

## انظر أيضًا

- [وحدة color](color.md) — دوال ألوان ANSI الخام
- [وحدة ansi](ansi.md) — تسلسلات الهروب للطرفية
- [وحدة progress](progress.md) — أشرطة التقدم
- [وحدة time](time.md) — `timer_start`/`timer_elapsed`/`timer_stop`
  المستخدمة في المثال الإنتاجي
