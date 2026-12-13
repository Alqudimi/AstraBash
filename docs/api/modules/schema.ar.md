# schema — مخططات التحقق من البيانات

توفر وحدة `schema` تحققًا تصريحيًا للمصفوفات الترابطية ومتغيرات البيئة: عرّف
مخططًا مسمّى مرة واحدة ثم تحقق من مدخلات كثيرة ضده. القواعد تُربط لكل حقل، والأخطاء
تتراكم وتُبلَّغ مجتمعة.

```bash
ab::import schema
```

**[English](schema.md) | العربية**

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.10).** هذه الصفحة توثق واجهة
> `schema` **الحقيقية** — كل الدوال المصدّرة الـ**9**. كل مثال أدناه نُفِّذ قبل
> النشر والتُقطت مخرجاته حرفيًا. كانت النسخة السابقة من هذه الصفحة توثق واجهة
> خيالية (`ab::schema::define` و`ab::schema::validate_strict` و`ab::schema::extend`
> و`ab::schema::apply_defaults`) غير موجودة إطلاقًا في الإطار، ووصفت `validate`
> وكأنها تأخذ نصوص JSON — بينما تأخذ **اسم مصفوفة ترابطية**. انظر
> [تقرير تدقيق الدقة](../accuracy-audit.md).
>
> ملاحظة الإقلاع: sourcing ملف `astrabash.sh` بإعداده الافتراضي يطبع أيضًا
> لافتة من أربعة أسطر من الإضافة النموذجية المرفقة. السكربتات الكاملة أدناه تضبط
> `AB_PLUGINS_ENABLED=0` لخرج مقروء — العلم اختياري.

---

## البداية السريعة (سكربت كامل قابل للتشغيل)

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # اختياري: إسكات لافتة الإضافة النموذجية
source astrabash.sh
ab::import schema

# 1. أنشئ مخططًا مسمّى
ab::schema::new "user"

# 2. أرفق الحقول بالقواعد
ab::schema::field "user" "name"  "required" "type:string" "minlen:2" "maxlen:50"
ab::schema::field "user" "age"   "type:int" "min:0" "max:150"
ab::schema::field "user" "email" "type:email"
ab::schema::field "user" "role"  "default:viewer"

# 3. تحقق من مصفوفة ترابطية (بالاسم، لا بالقيمة)
declare -A alice=([name]="Alice" [age]="30" [email]="alice@example.com")
if ab::schema::validate "user" alice; then
  echo "alice: valid"
else
  echo "alice: invalid"
fi

declare -A bob=([name]="B" [age]="200" [email]="not-an-email")
if ab::schema::validate "user" bob; then
  echo "bob: valid"
else
  ab::schema::errors "user" | sed "s/^/  error: /"
  echo "bob: invalid"
fi
echo "bob role default applied: [${bob[role]}]"
```

المخرجات (منفّذة):

```text
alice: valid
  error: name: length 1 < minlen 2
  error: age: 200 > max 150
  error: email: expected email, got 'not-an-email'
bob: invalid
bob role default applied: [viewer]
```

---

## مرجع الواجهة

### `ab::schema::new NAME`

ينشئ مخططًا مسمّى فارغًا. الاسم إلزامي؛ الاستدعاء الثانيمعه يعيد ضبط المخطط.

### `ab::schema::field NAME FIELD_NAME [RULES...]`

يربط حقلاً بالمخطط مع صفر قاعدة أو أكثر (انظر جدول القواعد أدناه).
`default:VAL` قاعدة كأي قاعدة. يجب أن يطابق اسم الحقل
`^[A-Za-z_][A-Za-z0-9_.-]*$` — النقاط والشرطات مسموحة (`db.host` اسم حقل
صحيح)، ومحارف الشل الخاصة تُرفض بتحذير وrc=1.

```bash
ab::schema::new "r2"
ab::schema::field "r2" "code" "required" "minlen:3" "maxlen:6" "pattern:^[A-Z]{3}[0-9]{3}$"

declare -A good=([code]="ABC123") bad=([code]="abc1")
ab::schema::validate "r2" good && echo "ABC123: accepted"
ab::schema::validate "r2" bad || ab::schema::errors "r2" | sed "s/^/abc1 rejected → /"
```

المخرجات (منفّذة):

```text
ABC123: accepted
abc1 rejected → code: 'abc1' does not match '^[A-Z]{3}[0-9]{3}$'
```

### `ab::schema::validate SCHEMA_NAME ARRAY_NAME`

يتحقق من كل حقل في المخطط مقابل **المصفوفة الترابطية** للمستدعي (مرِّر *اسم*
المتغير، لا قيمته). السلوك:

- الحقول الغائبة ذات قاعدة `default:VAL` تُملأ **في المكان** داخل مصفوفة
  المستدعي.
- كل خرق قاعدة يُضاف إلى مخزن أخطاء المخطط.
- يعيد 0 عند نجاح كل الحقول، و1 غير ذلك (لا يُجهض المستدعي أبدًا تحت `set -e`).

```bash
ab::schema::new "r1"
ab::schema::field "r1" "port" "type:int" "min:1" "max:65535"
declare -A ok=([port]="5432") bad=([port]="70000")
ab::schema::validate "r1" ok && echo "5432: accepted"
ab::schema::validate "r1" bad || ab::schema::errors "r1" | sed "s/^/70000 rejected → /"
```

المخرجات (منفّذة):

```text
5432: accepted
70000 rejected → port: 70000 > max 65535
```

### `ab::schema::validate_env SCHEMA_NAME`

يتحقق من **متغيرات البيئة** التي تطابق أسماؤها أسماء الحقول. الحقول الغائبة
ذات `default:VAL` تُصدَّر بـ `export`. أسماء متغيرات البيئة لا تكون إلا معرفات
شل صارمة — الحقل المنقّط مثل `db.host` لا يمكنه الوجود كمتغير بيئة أصلًا:
يُعامل كغير مضبوط (فتنطلق `required`)، وأي تصدير `default:` يُتخطى مع
`[schema] WARN` على stderr بدلًا من إجهض المستدعي تحت `set -e`.

```bash
ab::schema::new "app_env"
ab::schema::field "app_env" "APP_MODE"  "required"
ab::schema::field "app_env" "APP_DEBUG" "default:0" "type:bool"
export APP_MODE=production
if ab::schema::validate_env "app_env"; then echo "env valid"; fi
echo "APP_DEBUG default exported: [${APP_DEBUG}]"
```

المخرجات (منفّذة):

```text
env valid
APP_DEBUG default exported: [0]
```

```bash
# متغير مطلوب غائب + اسم حقل منقّط — المستدعي ينجو من set -e:
ab::schema::new "env2"
ab::schema::field "env2" "REQUIRED_VAR" "required"
ab::schema::field "env2" "db.host" "default:localhost"
ab::schema::validate_env "env2" || true
ab::schema::errors "env2"
```

المخرجات (منفّذة؛ التحذير يذهب إلى stderr):

```text
[schema] WARN: cannot export invalid identifier: db.host
REQUIRED_VAR: required but empty
```

### `ab::schema::errors SCHEMA_NAME`

يطبع الأخطاء المتراكمة لآخر `validate` / `validate_env` (سطرًا لكل خطأ، وفارغًا
عند الصحة). الأخطاء تتراكم عبر القواعد والحقول:

```bash
ab::schema::new "multi"
ab::schema::field "multi" "a" "required" "type:int"
ab::schema::field "multi" "b" "type:email"
declare -A bad=([a]="not-a-number" [b]="also-not")
ab::schema::validate "multi" bad || true
ab::schema::errors "multi"
```

المخرجات (منفّذة):

```text
a: expected integer, got 'not-a-number'
b: expected email, got 'also-not'
```

### `ab::schema::is_valid SCHEMA_NAME`

يعيد 0 عندما يكون مخزن الأخطاء فارغًا و1 غير ذلك. استخدمه بعد
`validate ... || true` للتفرع دون إثارة `set -e`.

### `ab::schema::coerce SCHEMA_NAME ARRAY_NAME`

يحوّل قيم الحقول **في المكان** داخل مصفوفة المستدعي بحسب قاعدة النوع:
`type:int` يقطع عند أول محرف غير رقمي (`"3.7"` → `"3"`)؛ و`type:bool` يربط
`true|1|yes|on|TRUE|YES` → `"true"` وكل ما سواها → `"false"`. القيم الفارغة
تُترك كما هي. كل حقل يُعالج، بما فيه الأخير.

```bash
ab::schema::new "types"
ab::schema::field "types" "count"   "type:int"
ab::schema::field "types" "enabled" "type:bool"
declare -A raw=([count]="3.7" [enabled]="yes")
ab::schema::coerce "types" raw
echo "count=[${raw[count]}] enabled=[${raw[enabled]}]"
```

المخرجات (منفّذة):

```text
count=[3] enabled=[true]
```

### `ab::schema::describe SCHEMA_NAME`

يطبع تعريف المخطط (أسماء الحقول + القواعد) لأغراض التشخيص:

```bash
ab::schema::new "conf"
ab::schema::field "conf" "host" "required" "type:string"
ab::schema::field "conf" "port" "default:8080" "type:int"
ab::schema::describe "conf"
```

المخرجات (منفّذة؛ ألوان ANSI مُزالة هنا):

```text
Schema: conf
  host                  required  type:string
  port                  default:8080  type:int
```

### `ab::schema::destroy NAME`

يزيل المخطط وكل حقوله/قواعده/أخطائه من الذاكرة.

---

## قواعد الحقول

| القاعدة | مثال | الوصف |
|---|---|---|
| `required` | `required` | يجب أن تكون القيمة غير فارغة |
| `type:string` | `type:string` | أي قيمة غير فارغة (لا فحص) |
| `type:int` | `type:int` | `^-?[0-9]+$` |
| `type:float` | `type:float` | `^-?[0-9]+(\.[0-9]+)?$` |
| `type:bool` | `type:bool` | `true` أو `false` أو `1` أو `0` أو `yes` أو `no` |
| `type:email` | `type:email` | `@` واحدة بالضبط مع نقطة بعدها |
| `type:url` | `type:url` | يبدأ بـ `http://` أو `https://` |
| `type:ip` | `type:ip` | أربع مجموعات رقمية تفصلها نقاط |
| `min:N` | `min:0` | حد أدنى رقمي (للقيم الرقمية فقط) |
| `max:N` | `max:65535` | حد أقصى رقمي (للقيم الرقمية فقط) |
| `minlen:N` | `minlen:2` | أدنى طول للسلسلة |
| `maxlen:N` | `maxlen:50` | أقصى طول للسلسلة |
| `pattern:REGEX` | `pattern:^[A-Z]{3}[0-9]{3}$` | مطابقة تعبير نمطي موسّع |
| `default:VAL` | `default:viewer` | يملأ الحقول الغائبة أثناء validate |

---

## عقود الأمان (منذ 2.3.10)

1. **أسماء الحقول بيانات، لا كود.** يجب أن يطابق اسم الحقل
   `^[A-Za-z_][A-Za-z0-9_.-]*$`. قبل 2.3.10 كان اسم مثل
   `evil[$(touch canary)]` يُقحم في أعماق المُتحقِّق وكانت الاستبدال
   الأمرية **تُنفَّذ** فعليًا (مؤكد بالكاناري). الآن يُرفض مع `[schema] WARN`
   وrc=1.

   ```bash
   ab::schema::new "sec1"
   ab::schema::field "sec1" "evil[\$(touch /tmp/ab_doc_canary)]" required && echo accepted || echo rejected
   ```

   المخرجات (منفّذة؛ التحذير يذهب إلى stderr):

   ```text
   [schema] WARN: field name rejected (allowed: [A-Za-z_][A-Za-z0-9_.-]): evil[$(touch /tmp/ab_doc_canary)]
   rejected
   ```

2. **القيم الافتراضية تُخزَّن حرفيًا، ولا تُقيَّم أبدًا.** قبل 2.3.10 كان
   افتراضي مثل `default:$(echo PWNED)` ينفّذ الاستبدال الأمرية أثناء
   `validate` (مؤكد بالكاناري). الآن يُخزَّن كنص مجرد.

   ```bash
   ab::schema::new "sec2"
   ab::schema::field "sec2" "greeting" "default:\$(echo PWNED)"
   declare -A d=()
   ab::schema::validate "sec2" d
   echo "stored literally: [${d[greeting]}]"
   ```

   المخرجات (منفّذة):

   ```text
   stored literally: [$(echo PWNED)]
   ```

3. **وسائط أسماء المصفوفات مسيّجة.** تأخذ `validate` و`coerce` *اسم* مصفوفة
   المستدعي؛ يجب أن يكون معرف شل صارم (`^[A-Za-z_][A-Za-z0-9_]*$`، العقد نفسه
   كـ `ab::queue::to_array`). أي شكل آخر يفشل بصوت مسموع مع rc=1 بدلًا من خطأ
   "bad substitution" المُجهض تحت `set -e`.

   ```bash
   ab::schema::new "sec3"
   ab::schema::field "sec3" "k" required
   declare -A data=([k]="v")
   ab::schema::validate "sec3" "not a name" && echo accepted || echo "rc=$? (clean failure, caller alive)"
   ```

   المخرجات (منفّذة؛ التحذير يذهب إلى stderr):

   ```text
   [schema] WARN: validate rejected unsafe array name: not a name
   rc=1 (clean failure, caller alive)
   ```

---

## مثال إنتاجي: التحقق من مدخلات CLI

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # اختياري: إسكات لافتة الإضافة النموذجية
source astrabash.sh
ab::import schema log

ab::schema::new "deploy_params"
ab::schema::field "deploy_params" "env"      "required" "pattern:^(production|staging|dev)$"
ab::schema::field "deploy_params" "version"  "required" "pattern:^v[0-9]+\.[0-9]+\.[0-9]+$"
ab::schema::field "deploy_params" "replicas" "default:3" "type:int" "min:1" "max:20"
ab::schema::field "deploy_params" "dry_run"  "default:false" "type:bool"

declare -A params=([env]="production" [version]="v1.4.2")
if ab::schema::validate "deploy_params" params; then
  ab::log::info "Parameters valid — replicas default: ${params[replicas]}, dry_run: ${params[dry_run]}"
else
  ab::schema::errors "deploy_params" | while IFS= read -r e; do
    ab::log::error "  - ${e}"
  done
  exit 1
fi
```

المخرجات (منفّذة):

```text
2026-12-13T21:18:52 INFO Parameters valid — replicas default: 3, dry_run: false
```

المدخل غير الصالح يطبع كل خطأ متراكم ويتيح لك الخروج برمز 1:

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_PLUGINS_ENABLED=0        # اختياري: إسكات لافتة الإضافة النموذجية
source astrabash.sh
ab::import schema log

ab::schema::new "deploy_params"
ab::schema::field "deploy_params" "env"     "required" "pattern:^(production|staging|dev)$"
ab::schema::field "deploy_params" "version" "required" "pattern:^v[0-9]+\.[0-9]+\.[0-9]+$"

declare -A params=([env]="production" [version]="1.4.2")   # حرف v الافتتاحي مفقود
if ab::schema::validate "deploy_params" params; then
  ab::log::info "valid"
else
  ab::schema::errors "deploy_params" | while IFS= read -r e; do
    ab::log::error "  - ${e}"
  done
  exit 1
fi
```

المخرجات (منفّذة):

```text
2026-12-13T21:23:37 ERROR   - version: '1.4.2' does not match '^v[0-9]+\.[0-9]+\.[0-9]+$'
```

---

## أسئلة متكررة / فخاخ

- **لماذا تأخذ `validate` *اسم* المصفوفة؟** بيش لا يمكنه تمرير المصفوفات
  الترابطية بالقيمة. مرِّر الاسم (`ab::schema::validate "user" alice`) وستكتب
  الدالة الافتراضات **داخل مصفوفتك** عبر `printf -v`.
- **لماذا لم يُعالَج حقلي الأخير في coerce/describe؟** كان خللًا حقيقيًا قبل
  2.3.10: الـ`printf '%s'` الداخلي كان يُسقط السطر الأخير من قائمة الحقول.
  أُصلح — كل حقل يُعالج الآن (مُختبر بانحدار).
- **لماذا كسرت مصفوفة اسمها `ok` الـ`validate` تحت `set -u`؟** حقيقية أيضًا،
  وأُصلحت في 2.3.10 أيضًا: المlocals الداخلية كانت تسمى `ok`/`val`/`fname`
  وظلّت المتغيرات الخاصة بالمستدعي. الأسماء الداخلية أصبحت مسبوقة بـ`_ab_sch_`.
- **`min`/`max` تُهمل للقيم غير الرقمية.** المقارنة تنطلق فقط عندما تطابق
  القيمة `^-?[0-9]+$`؛ ادمج مع `type:int` أو `pattern:` لفرض الرقمية.
- **أين `ab::schema::define`؟** في لا مكان — لم تكن موجودة أبدًا. الحقول تُنشأ
  بـ`ab::schema::new` + `ab::schema::field`. وكذلك `validate_strict`
  و`extend` و`apply_defaults` (الافتراضات يطبّقها `validate` بنفسه).

---

## انظر أيضًا

- [وحدة validate](validate.ar.md) — مساعدات التحقق من القيم المفردة
- [وحدة env](env.md) — إدارة متغيرات البيئة (تنسجم مع `validate_env`)
- [وحدة json](json.md) — تحليل JSON (حوّل JSON إلى مصفوفة ترابطية ثم تحقق)
- [تدقيق الدقة](../accuracy-audit.md) — كيف تم التحقق من هذه الصفحة
