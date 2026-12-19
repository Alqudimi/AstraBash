# config — مخزن الإعدادات في الذاكرة

**[English](config.md) | العربية**

وحدة `config` تمنح السكربت مكانًا واحدًا مشتركًا للإعدادات: تحلل ملفات
`.env` و`.ini` و`key=value` المسطحة إلى مخزن واحد في الذاكرة، وتتيح قراءة
القيم وتجاوزها زمن التشغيل (مع *أقسام* اختيارية لعزل المجموعات)، وتكتب
المخزن مجددًا إلى القرص.

كل شيء **باش خالص** — المخزن مصفوفة ترابطية واحدة، فالقراءات والكتابات
بحث مصفوفات مباشر بلا subprocess ولا قفل. القيم سلاسل نصية دائمًا؛ لا
تحويل أنواع، ولا ترميز نقاطي، ولا دعم JSON (انظر [وحدة json](json.md)
للـJSON، و[وحدة dotenv](dotenv.md) لتداول `.env` المستقل، و[وحدة ini](ini.md)
لتحليل INI المستقل).

```bash
ab::import config
```

> **ملاحظة الدقة (2026-12-20، AstraBash 2.3.28).** الصفحة أُعيد بناؤها
> كليًا على الـAPI الحقيقي: كل الدوال الثمانية عشر المصدَّرة في
> `modules/config/config.sh` موثقة بعقودها، وكل مثال نُفِّذ فعليًا قبل
> النشر (`scripts/verify_config_doc.sh` يتحقق من وجود الدوال والعقود
> وتطابق كود التوأمين حرفيًا). الصفحة القديمة كانت توثق 13 دالة شبحية
> (`load_file`، `get_int`، `get_bool`، `get_list`، `get_required`،
> `set_default`، `is_set`، `is_default`، `validate`، `require_keys`،
> `section`، `diff`، `load_defaults`) ونظام أولويات وترميزاً نقاطياً
> ودعم JSON كلها لا وجود لها في الكود.

---

## بداية سريعة

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import config

# Load files — both land in the same store
ab::config::load "app.env"      # KEY=VALUE lines
ab::config::load "db.ini"       # [section] key=value blocks

# Read (missing key → rc=1, no output)
APP_PORT="$(ab::config::get APP_PORT)"                # → 8080
DB_HOST="$(ab::config::get host)"                     # → db.internal (flat key)
REPL_DB="$(ab::config::get host replica)"             # → replica.internal (section key)

# Override at runtime without touching what the file said
ab::config::set port 9999 override
ab::config::get port override   # → 9999
ab::config::get port            # → 5432 (unchanged)

# Persist the whole store back
ab::config::write_ini "snapshot.ini"
```

---

## نموذج التخزين

كل القيم تعيش في مصفوفة ترابطية واحدة. داخليًا كل مدخل هو
`SECTION · KEY`؛ والمنطقة المسطحة (المفاتيح المحملة من ملفات `.env`
أو المضبوطة بلا قسم) تُخزن تحت اسم القسم المحجوز `_`.

ثلاث قواعد تنبع من هذا النموذج وتطبق في كل مكان:

1. **الأقسام تعزل.** `ab::config::get host` و`ab::config::get host replica`
   يقرآن مدخلين مختلفين. المفتاح لا يوجد إلا في القسم الذي حُمل أو ضُبط فيه.
2. **المحللات تتراكم.** كل استدعاء `load*` يضيف إلى / يكتب فوق المخزن
   المشترك نفسه — لا شيء يُمسح أولًا. استدعِ `ab::config::clear` بنفسك
   عندما تحتاج بداية نظيفة.
3. **القسم المسطح اسمه `_`.** لا يمكنك استخدام `_` كاسم قسم عادي؛ و
   `ab::config::sections` لا تعرضه أبدًا.

---

## تحميل الملفات

### `ab::config::load FILE`

المحلل الآلي الكشف. ترتيب الكشف:

| الشرط | النتيجة |
|---|---|
| أول سطر غير تعليق وغير فارغ يطابق `[section]` | يُحلل كـINI |
| وإلا كانت الامتداد `.ini` أو `.cfg` أو `.conf` | يُحلل كـINI |
| وإلا | يُحلل كـ`.env` |

ملف باسم `app.env` أول سطر محتوى فيه `[main]` يُحلل كـINI؛ وملف باسم
`service.conf` بأسطر `key=value` مسطحة يُحلل كـINI (الامتداد حاكم بعد
فشل فحص المحتوى). تعيد `load` كود خروج المحلل المرجعي إليه.

```bash
ab::config::load "app.env"        # KEY=VALUE lines
ab::config::load "db.ini"         # [section] blocks
ab::config::load "service.conf"   # .conf extension → INI parser
```

### `ab::config::load_env FILE`

تحلل أسطر بأسلوب `.env` إلى **القسم المسطح**:

- `KEY=VALUE` — المفتاح يجب أن يطابق `[A-Za-z_][A-Za-z0-9_]*`.
- البادئة `export ` تُشطب (`export APP_DEBUG=true` كأنها `APP_DEBUG=true`).
- أسطر التعليق `#` الكاملة والأسطر الفارغة تُتخطى.
- القيم تُقلَّم ثم تُنزع اقتباساتها: قيمة `"مقتبسة بمزدوجة"` تفهم هروبات
  `\"` و`\n` و`\t`؛ وقيمة `'مقتبسة بمفردة'` تؤخذ حرفيًا.
- `KEY=` بلا شيء بعدها تخزن **سلسلة فارغة** (`has` تعيد 0 رغم ذلك).

```bash
# app.env
# APP_NAME=myapp
# export APP_DEBUG=true
# APP_EMPTY=
ab::config::load_env "app.env"
ab::config::get APP_NAME     # → myapp
ab::config::get APP_DEBUG    # → true
ab::config::get APP_EMPTY    # → "" (rc=0 — the key exists)
```

### `ab::config::load_ini FILE`

تحلل ملفات INI. ترويسة `[section]` تنقل القسم الحالي؛ والمفاتيح قبل أي
ترويسة تهبط في القسم المسطح.

- الفاصل `=` **أو** `:` (`enabled: true` يعمل).
- المفاتيح تسمح بالأحرف والأرقام و`_` و`.` و`-` والمسافات (`db.host`
  و`old-key` و`my key` كلها مفاتيح صالحة — والمفتاح يُقلَّم).
- تعليقات `#` و`;` الكاملة تُتخطى.
- القيم تُقلَّم ثم تُنزع اقتباساتها تمامًا كـ`load_env`.

```bash
# db.ini
# host = db.internal
# port = 5432
#
# [replica]
# host = replica.internal
# port = 5433
# enabled: true
ab::config::load_ini "db.ini"
ab::config::sections            # → replica
ab::config::get host            # → db.internal (flat)
ab::config::get host replica    # → replica.internal
ab::config::get enabled replica # → true
ab::config::count replica       # → 3
```

### `ab::config::load_kv FILE [SEPARATOR]`

تحلل ملف `key<SEP>value` مسطحًا. `SEPARATOR` افتراضه `=`؛ وأول ظهور
يقسم السطر. **القيم لا تُقلَّم** — مع `name: astrabash` القيمة المخزنة
هي ` astrabash` (مسافة بادئة محفوظة)؛ اكتب `name:astrabash` أو قلّم
القيمة بنفسك. لا شطب تعليقات وراء تعليقات الأسطر الكاملة `#`.

```bash
# pairs.txt
# name:astrabash
# lang:bash
ab::config::load_kv "pairs.txt" ":"
ab::config::get name    # → astrabash
```

### التعليقات اللسفية: ملاصقة للمسافة ومُدركة للاقتباسات (أُصلحت في 2.3.29)

تبدأ `#` اللسفية (في `.env` و INI) أو `;` (في INI فقط) تعليقًا فقط عندما تكون
**المسافة ملاصقة لها مباشرة**، وفقط **خارج نطاق الاقتباس** لقيمة تبدأ بعلامة
اقتباس. قبل 2.3.29 كان الشطب يقطع من **أول مسافة** في القيمة متى وُجدت `#`
أو `;` في أي مكان لاحق في السطر — `title = hello world # note` كانت تخزّن
`hello`، و`"hello world"  # note` تخزّن `"hello` بعلامة اقتباس معلقة.
أُصلحت في 2.3.29:

```bash
# title = hello world # note      → hello world            (comment stripped, value kept)
# APP_TAG = "hello world"  # note → hello world            (quotes honored, then unquoted)
# APP_TAG2 = "my #tag"            → my #tag                ('#' inside quotes is data)
# APP_URL = http://x.com/#anchor  → http://x.com/#anchor   (no whitespace before '#')
```

إدراك الاقتباسات يتبع قاعدة unquote: فقط القيمة التي **تبدأ** بعلامة اقتباس
تُعامل كمقتبسة — الفاصلة العليا وسط القيمة (`it's a # test` → `it's a`) لا
تحمي التعليق اللسفي، والاقتباس غير المغلق (`"open # value`) يجعل القيمة كلها
حرفية. داخل الاقتباس المزدوج لا يُغلق النطاق بـ `\"` المهرَّب. هذا يطابق
توقعات `dotenv` ومغطى بكتلة `Regression 2.3.29` في `tests/modules/test_config.sh`.

---

## قراءة القيم

### `ab::config::get KEY [SECTION]`

تطبع القيمة وتعيد 0، أو لا تطبع شيئًا وتعيد **1** عندما لا يوجد المفتاح
في ذلك القسم. **لا وسيط قيمة افتراضية** — وفّر بديلك بنفسك:

```bash
PORT="$(ab::config::get APP_PORT || echo 8080)"
LOG_LEVEL="$(ab::config::get log_level override || echo info)"
```

وسيط `KEY` الفارغ يرمي `ERR_CONFIG_MISSING_ARG` (انظر
[نموذج الأخطاء](#نموذج-الأخطاء)).

### `ab::config::has KEY [SECTION]`

اختبار وجود فقط — بلا مخرجات. `0` إذا وُجد المفتاح (حتى بقيمة فارغة)،
و`1` غير ذلك.

```bash
ab::config::has APP_PORT && echo "configured"
ab::config::has NOPE          # rc=1
```

### `ab::config::keys [SECTION]`

تطبع المفاتيح سطرًا لكل واحد مرتبة. بلا وسيط تطبع المفاتيح الخام لـ**كل**
الأقسام مدموجة (‏`host` من المنطقة المسطحة و`host` من `[replica]` يظهران
معًا)؛ وبقسم تطبع مفاتيح ذلك القسم فقط.

```bash
ab::config::keys              # all keys, all sections, sorted
ab::config::keys replica      # → enabled / host / port
```

### `ab::config::sections`

تطبع أسماء كل الأقسام غير المسطحة سطرًا لكل واحد مرتبة. لا تطبع `_` أبدًا.

### `ab::config::count [SECTION]`

تطبع عدد المفاتيح المخزنة — كل الأقسام بلا وسيط، وقسمًا واحدًا بخلافه.

```bash
ab::config::count             # → 10
ab::config::count replica     # → 3
```

### `ab::config::dump [SECTION]`

تطبع أسطر `KEY=VALUE` مرتبة. **القيم تُطبع خامًا — بما فيها قيمة ما زالت
تحمل اقتباسات.** بلا وسيط يُسطَّح المخزن كله: مفاتيح خامة من كل الأقسام
تختلط، فيمكن لقسمين أن يطبعا `host=` مرتين بقيمتين مختلفتين بصورة مشروعة.
استخدم وسيط قسم أو `write_ini` عندما تحتاج بنية.

```bash
ab::config::dump replica
# enabled=true
# host=replica.internal
# port=5433
```

---

## كتابة القيم

### `ab::config::set KEY VALUE [SECTION]`

تخزن `VALUE` تحت `KEY`. تكتب فوق صامتة. `VALUE` الفارغة تخزن سلسلة فارغة؛
و`KEY` الفارغ يرمي `ERR_CONFIG_MISSING_ARG`.

```bash
ab::config::set port 9999 override   # section "override"
ab::config::set app_name demo        # flat
```

### `ab::config::unset KEY [SECTION]`

تزيل المفتاح. المفتاح المفقود أو الفارغ **لا عملية صامت** (rc=0) — لا
خطأ لحذف ما ليس موجودًا.

```bash
ab::config::unset APP_EMPTY
ab::config::unset never_existed   # rc=0
```

### `ab::config::clear [SECTION]`

بلا وسيط تفرغ المخزن كله. وبقسم تزيل مفاتيح ذلك القسم فقط. تعيد 0 دائمًا
— بما في ذلك عندما لا مفتاح في القسم (استدعاء `ab::config::clear nosuchsec`
العاري لا يجهض المستدعي تحت `set -e` أبدًا).

```bash
ab::config::clear            # fresh store
ab::config::clear override   # drop one section
```

---

## دمج الأقسام

### `ab::config::merge SOURCE_SECTION [TARGET_SECTION]`

تنسخ كل مفتاح من `SOURCE_SECTION` إلى `TARGET_SECTION` بالكتابة فوق
المنتصدم. كلا الوسيطين افتراضه القسم المسطح. الأقسام تحتفظ باستقلالها —
الدمج لا ينقل، بل ينسخ فقط.

```bash
ab::config::clear
ab::config::set replicas 3 prod
ab::config::set timeout 30 prod
ab::config::merge prod replica       # replica now has replicas=3, timeout=30
ab::config::get replicas replica     # → 3
ab::config::get replicas prod        # → 3 (prod unchanged)
```

---

## جسر البيئة

### `ab::config::export [SECTION] [PREFIX]`

تصدر المفاتيح المخزنة كـ**متغيرات بيئة** للعمليات الابنة. اسم المتغير هو
تلاحق `${PREFIX}${KEY}` الخام — لا تحويل حروف كبيرة ولا تحويل إطلاقًا:

```bash
ab::config::set name myapp
ab::config::set port 8080
ab::config::export "" APP_
printf '%s\n' "${APP_name}"   # → myapp   (prefix + verbatim key)
printf '%s\n' "${APP_port}"   # → 8080
```

المفاتيح غير الصالحة كمعرفات شل (`my-key`، `db.host`) لا يمكن تصديرها:
كل واحد يحصل على سطر `[config] WARN: cannot export invalid identifier: KEY`
على stderr ويُتخطى — والاستدعاء يعيد 0 رغم ذلك.

### `ab::config::from_env [PREFIX]`

العكس: تقرأ **البيئة الحالية** إلى القسم المسطح. أسماء المعرفات الصالحة
فقط تُستورد؛ وبـ`PREFIX` تُخزن المتغيرات المطابقة **بدون** البادئة.

```bash
export APP_NAME=roundtripped
ab::config::clear
ab::config::from_env APP_
ab::config::get NAME     # → roundtripped
ab::config::get APP_NAME # rc=1 (prefix was stripped)
```

---

## الحفظ إلى القرص

### `ab::config::write_env FILE [SECTION]`

تكتب بصيغة `.env` **مرتبة بالمفتاح**. القيم المحتوية على مسافات أو أحد
المحارف `"` و`'` والاقتباس الخلفي و`$` و`\` تُقتبس بمزدوجة مع هروب `"`
الداخلية، فتعود النتيجة بلا فقدان:

```bash
ab::config::set name myapp
ab::config::set greeting "hello  world  multi"
ab::config::write_env "out.env"
cat out.env
# greeting="hello  world  multi"
# name=myapp
ab::config::clear
ab::config::load_env "out.env"
ab::config::get greeting     # → hello  world  multi (round trip intact)
```

المجلد الأب يُنشأ إن كان مفقودًا. المسار غير القابل للكتابة يعيد 1 مع سطر
`[config] ERROR: cannot write file: …` على stderr بدل إجهاض المستدعي
تحت `set -e`.

### `ab::config::write_ini FILE`

تكتب المخزن كله بصيغة INI: المفاتيح المسطحة أولًا (بلا ترويسة)، ثم كتلة
`[section]` مرتبة لكل قسم بصيغة `key = value`. المفاتيح **داخل** كل كتلة
تُكتب بترتيب الهاش لا مرتبة — آمنة للعودة ذهابًا وإيابًا، لكنها غير مستقرة
عبر التشغيلات إن قارنت الملف بـdiff. أعد التحميل بـ`ab::config::load` أو
`ab::config::load_ini`:

```bash
ab::config::write_ini "snapshot.ini"
ab::config::clear
ab::config::load "snapshot.ini"
ab::config::get host replica   # → replica.internal (round trip intact)
```

---

## نموذج الأخطاء

الأخطاء تُبلَّغ عبر اتفاقية زمن التشغيل المشتركة: سطر `[ERROR] CODE: message`
على **stderr** مع كود خروج غير صفري. **تحت `set -e` الاستدعاء الفاشل العاري
يجهض المستدعي** — حرّك أي استدعاء مدخلاته غير مسيطر عليها:

```bash
ab::config::load "optional.env" || echo "no optional config"   # guarded — caller survives
if ! ab::config::load_env "${CFG:-/dev/null}"; then exit 1; fi # explicit policy
```

(مُعاد إنتاجه تحت `set -euo pipefail`: استدعاء `ab::config::load /nonexistent.env`
العاري يُنهي السكربت فورًا بعد طباعة سطر الخطأ.)

| الرمز | ترميه | المعنى |
|---|---|---|
| `ERR_CONFIG_MISSING_ARG` | `load`، `load_env`، `load_ini`، `load_kv`، `write_env`، `write_ini` (FILE فارغ)، `get`/`set` (KEY فارغ) | وسيط مطلوب مفقود |
| `ERR_CONFIG_NOT_FOUND` | `load`، `load_env`، `load_ini`، `load_kv` | ملف FILE غير موجود |

كل ما عدا ذلك يشير بكود الخروج فقط صامتًا: `get`/`has` → 1 عند الغياب،
`unset`/`clear` → 0 دائمًا، `export` → 0 مع WARN على stderr للأسماء غير
القابلة للتصدير، `write_env`/`write_ini` → 1 مع `[config] ERROR` عند فشل
الإدخال/الإخراج.

---

## مثال إنتاجي: إقلاع بطبقات

إقلاع واقعي: الافتراضيات → الملف → التجاوز الزمني، كلها في مخزن واحد، ثم
حفظ. نُفِّذ حرفيًا (2026-12-20، v2.3.28):

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import config

WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT

# 0) Fixtures (normally these files already exist on disk)
printf '# Application settings\nAPP_NAME=myapp\nAPP_PORT=8080\n' > "${WORK}/app.env"
printf 'host = db.internal\nport = 5432\n\n[replica]\nhost = replica.internal\n' > "${WORK}/db.ini"

# 1) File layer — flat settings and sectioned database config
ab::config::load "${WORK}/app.env"
ab::config::load "${WORK}/db.ini"

# 2) Runtime layer — compute what the file could not know
ab::config::set port "${PORT:-8080}" override
ab::config::set log_level info override

# 3) Guarded reads with fallbacks
APP_NAME="$(ab::config::get APP_NAME || echo unnamed)"
DB_HOST="$(ab::config::get host || echo localhost)"
DB_REPL="$(ab::config::get host replica || echo none)"
LOG_LEVEL="$(ab::config::get log_level override || echo info)"

printf 'app=%s db=%s replica=%s log=%s port=%s\n' \
  "${APP_NAME}" "${DB_HOST}" "${DB_REPL}" "${LOG_LEVEL}" \
  "$(ab::config::get port override)"

# 4) Hand the settings to child processes
ab::config::export "" APP_

# 5) Snapshot for the next run
ab::config::write_ini "${WORK}/snapshot.ini"
ab::config::clear
ab::config::load "${WORK}/snapshot.ini"
echo "snapshot reload: replica db = $(ab::config::get host replica)"
```

```text
$ ./bootstrap.sh
app=myapp db=db.internal replica=replica.internal log=info port=8080
snapshot reload: replica db = replica.internal
```

---

## انظر أيضًا

- [وحدة dotenv](dotenv.md) — تحميل `.env` مستقل إلى متغيرات بيئة حقيقية
- [وحدة ini](ini.md) — تحليل INI بوصول مكتوب النوع ونموذج تخزين مختلف
- [وحدة env](env.md) — مساعدات متغيرات البيئة (`is_set`، `namespace`، …)
- [وحدة json](json.md) — عندما تكون إعداداتك JSON فعلًا
- [أنماط store المتقدمة](store_advanced.md) — تخزين مفتاح/قيمة دائم مع TTL ومشاركة بين السكربتات
- [التوأم الإنجليزي](config.md) — English original of this page
