# assert — إطار الاختبار والتأكيدات

**[English](assert.md) | العربية**

وحدة `assert` إطار اختبار كامل يدعم TAP بـbash خالص: 14 تأكيد قيم، و7
تأكيدات أوامر/ملفات، وأجنحة متداخلة، وعلامات تخطٍ وTODO، وتقرير بشري
وتقرير TAP v13، ووضعا bail وverbose. هي نفسها تشغّل أجنحة اختبار الإطار.

```bash
ab::import assert
```

> **ملاحظة الدقة (2026-12-16، AstraBash 2.3.20).** هذه الصفحة توثق واجهة
> `assert` **الحقيقية** — كل الدوال الـ**36**، وكل مثال نُفِّذ قبل النشر
> (`scripts/verify_ansi_assert_docs.sh`، 114 تأكيدًا). كانت النسخة السابقة
> من هذه الصفحة توثق واجهة خيالية (`ab::assert::arr_contains`
> و`ab::assert::arr_length` و`ab::assert::between` و`ab::assert::exit_code`
> و`ab::assert::fail` و`ab::assert::file_not_exists` و`ab::assert::ge`
> و`ab::assert::le` و`ab::assert::match` و`ab::assert::not_match`
> و`ab::assert::section` و`ab::assert::summary`) — لا واحدة منها موجودة.
> انظر قسم [«ما لا وجود له»](#ما-لا-وجود-له)
> و[تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة — نموذج العدّ.** كل تأكيد يأخذ **الاسم كوسيط أول**
> (يظهر عند الفشل). التأكيد الناجح يزيد العدّاد الداخلي ويطبع **لا شيء**
> في الوضع الافتراضي (غير المطوَّل). التأكيد الفاشل يزيد عدّاد الفشل،
> ويطبع كتلة `✖ FAIL` على stdout، **ويعيد 1** — لذا تحت `set -e` عليك
> حماية الفشل المتوقع (`... || true`) أو تشغيله في subshell. الدالة
> `report` تطبع كتلة الملخص **وتعيد عدد الإخفاقات**، وهي الطريقة القياسية
> لإنهاء سكربت اختبار.

---

## البداية السريعة

سكربت اختبار كامل قابل للنسخ والتشغيل مباشرة:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # عدّل المسار حسب نسختك
ab::import assert

tmpdir="$(mktemp -d)"
printf 'port=8080\n' > "${tmpdir}/config.ini"

ab::assert::suite_begin "اختبارات تطبيقي"

# --- تأكيدات القيم ------------------------------------------------------
ab::assert::eq "التحية" "hello" "$(echo hello)"
ab::assert::ne "معرفات مختلفة" "a" "b"
ab::assert::contains "الإعدادات تذكر المنفذ" "$(cat "${tmpdir}/config.ini")" "8080"
ab::assert::matches "صيغة المعرف" "user_123" '^[a-z]+_[0-9]+$'
ab::assert::gt "ميزانية كافية" 500 100

# --- تأكيدات الأوامر -----------------------------------------------------
ab::assert::exits_ok "الإعدادات قابلة للقراءة" cat "${tmpdir}/config.ini"
ab::assert::output_eq "محتوى الملف" "port=8080" cat "${tmpdir}/config.ini"
ab::assert::file_exists "التجربة أُنتجت" "${tmpdir}/config.ini"

# --- الفشل المتوقع يجب حمايته تحت set -e ---------------------------------
(ab::assert::eq "فشل مقصود" "a" "b") || true

ab::assert::suite_end

rm -rf "${tmpdir}"
ab::assert::report          # يطبع الكتلة أدناه ويعيد عدد الإخفاقات
# ══ Test Results ══
#   Passed:  8
#   Failed:  1
#
#   Failed tests:
#     ✖ 9: فشل مقصود
```

```bash
# وضع CI — إخراج TAP لمشغّل الاختبارات:
ab::assert::tap_report
# TAP version 13
# 1..9
# # passed: 8
# # failed: 1
# # skipped: 0
```

---

## الواجهة الأساسية

### تأكيدات القيم — مقارنة، فراغ، تعابير نمطية، أرقام

كلها تأخذ اسم الاختبار أولًا ثم القيم. كل واحدة تعيد 0 عند النجاح و1 عند
الفشل (بعد طباعة كتلة `✖ FAIL` بخطي Expected/Got).

| الدالة | تنجح عندما |
|---|---|
| `ab::assert::eq NAME EXPECTED ACTUAL` | `EXPECTED == ACTUAL` (مساواة نصية دقيقة) |
| `ab::assert::ne NAME EXPECTED ACTUAL` | النصان مختلفان |
| `ab::assert::null NAME VALUE` | `VALUE` فارغ (`-z`) |
| `ab::assert::not_null NAME VALUE` | `VALUE` غير فارغ (`-n`) |
| `ab::assert::empty NAME VALUE` | اسم بديل لـ`null` |
| `ab::assert::not_empty NAME VALUE` | اسم بديل لـ`not_null` |
| `ab::assert::contains NAME HAYSTACK NEEDLE` | `HAYSTACK` يحوي `NEEDLE` (نمط `*NEEDLE*`) |
| `ab::assert::not_contains NAME HAYSTACK NEEDLE` | `HAYSTACK` لا يحوي `NEEDLE` |
| `ab::assert::matches NAME STR PATTERN` | `STR` يطابق التعبير النمطي الممتد `PATTERN` (`=~`) |
| `ab::assert::not_matches NAME STR PATTERN` | `STR` لا يطابق `PATTERN` |
| `ab::assert::gt NAME A B` | مقارنة حسابية `A > B` |
| `ab::assert::lt NAME A B` | مقارنة حسابية `A < B` |
| `ab::assert::gte NAME A B` | مقارنة حسابية `A >= B` (المساواة تنجح) |
| `ab::assert::lte NAME A B` | مقارنة حسابية `A <= B` (المساواة تنجح) |

```bash
ab::assert::reset
ab::assert::eq "اثنان يساوي اثنين" "2" "2"      # صامت، rc 0
echo "$(ab::assert::passed)"                     # → 1

ab::assert::eq "عدم تطابق" "a" "b"               # rc 1 ويطبع:
#   ✖ FAIL  عدم تطابق
#          Expected: a
#          Got:      b

ab::assert::ne "مختلفان" "a" "b"                 # rc 0
ab::assert::null "فارغ" ""                       # rc 0
ab::assert::not_null "قيمة" "hello"              # rc 0
ab::assert::empty "فارغ2" ""                     # rc 0 (بديل)
ab::assert::not_empty "قيمة2" "hello"            # rc 0 (بديل)
ab::assert::contains "فيه world" "hello world" "world"      # rc 0
ab::assert::not_contains "بلا xyz" "hello world" "xyz"      # rc 0
ab::assert::matches "معرف" "user_123" '^[a-z]+_[0-9]+$'     # rc 0
ab::assert::not_matches "بلا أرقام" "hello" '^[0-9]+$'      # rc 0
ab::assert::gt "10>5" 10 5                       # rc 0
ab::assert::lt "3<7" 3 7                         # rc 0
ab::assert::gte "5>=5" 5 5                       # rc 0
ab::assert::lte "5<=5" 5 5                       # rc 0
```

> **اقتباس التعبير النمطي.** دالة `matches` توسّع `PATTERN` بلا اقتباس داخل
> `[[ str =~ pattern ]]` — مرّر النمط ككلمة واحدة مقتبسة:
> `ab::assert::matches "معرف" "user_123" '^[a-z]+_[0-9]+$'`.

### تأكيدات الأوامر — `true` / `false`

`ab::assert::true NAME CMD…` تنجح عندما يخرج CMD بـ0؛
`ab::assert::false NAME CMD…` تنجح عندما يخرج CMD بغير صفر. stderr للأمر
يُهمَل في كلتيهما.

```bash
ab::assert::true  "ملف المضيف موجود"      test -f /etc/hostname
ab::assert::false "ملف مفقود"             test -f /nonexistent-file-xyz
ab::assert::true  "bash متاح"             command -v bash
```

### تأكيدات الملفات والأوامر

| الدالة | تنجح عندما |
|---|---|
| `ab::assert::file_exists NAME PATH` | `PATH` موجود وملف اعتيادي |
| `ab::assert::dir_exists NAME PATH` | `PATH` موجود ومجلد |
| `ab::assert::cmd_exists NAME CMD` | `CMD` موجود في `PATH` (`command -v`) |
| `ab::assert::exits_ok NAME CMD…` | CMD يخرج بـ0 (كل المخرجات تُهمَل) |
| `ab::assert::exits_fail NAME CMD…` | CMD يخرج بغير صفر (كل المخرجات تُهمَل) |
| `ab::assert::output_eq NAME EXPECTED CMD…` | stdout الخاص بـCMD يساوي `EXPECTED` تمامًا |
| `ab::assert::output_contains NAME NEEDLE CMD…` | stdout الخاص بـCMD يحوي `NEEDLE` |

```bash
touch /tmp/artifact.txt; mkdir -p /tmp/build
ab::assert::file_exists "الناتج" /tmp/artifact.txt      # rc 0
ab::assert::dir_exists "مجلد البناء" /tmp/build         # rc 0
ab::assert::cmd_exists "bash" bash                      # rc 0
ab::assert::cmd_exists "لا وجود" nosuchcmd-xyz          # rc 1 ويطبع:
#   ✖ FAIL  لا وجود
#          Expected: command exists: nosuchcmd-xyz
#          Got:      not found in PATH

ab::assert::exits_ok "true" true                        # rc 0
ab::assert::exits_fail "false" false                    # rc 0
ab::assert::output_eq "echo hello" "hello" echo hello   # rc 0
ab::assert::output_contains "ell" ell echo hello        # rc 0
```

```bash
# الميزة الأقوى: أكِّد على مخرجات سكربتك أنت.
ab::assert::output_eq "علم الإصدار" "2.3.20" ./myapp --version
ab::assert::output_contains "فيه ملخص" "TOTAL" ./myapp report
```

### الأجنحة — `ab::assert::suite_begin NAME` / `ab::assert::suite_end`

`suite_begin` تدفع الاسم إلى مكدس الأجنحة وتطبع الاسم **عريضًا وبإزاحة
بحسب عمق التداخل** (مسافتان لكل مستوى، والعمود الأول للعمق 1).
`suite_end` تفرقع المكدس ولا تطبع شيئًا.

```bash
ab::assert::suite_begin "اختبارات قاعدة البيانات"
ab::assert::suite_begin "جدول users"
ab::assert::eq "عدد الصفوف" "5" "5"
ab::assert::suite_end
ab::assert::suite_end
```

بايتات الإخراج (مُتحقق منها بـ`od -c` — إصلاح 2.3.20 عالج ترويسات
الأجنحة التي كانت تطبع نص `\033[1m` حرفيًا بدل بايتات ESC الحقيقية):

```
\n ESC[1m DB tests ESC[0m \n
\n␣␣ESC[1m users table ESC[0m \n
```

### كتل الاختبارات المسماة — `ab::assert::test NAME CMD…`

تشغّل CMD (أمرًا أو استدعاء دالة **في نفس الصدفة**)، وتنشر رمز خروج CMD،
وفي الوضع المطوَّل تطبع `▶ NAME` أولًا. لا تسجّل **شيئًا بذاتها**: التأكيدات
التي تستدعيها داخلها هي التي تُحدّث العدّادات.

```bash
ab::assert::test "العدّاد يتزايد" check_counter
ab::assert::test "تأكيدات داخلية" ab::assert::eq "داخلي" x x   # الداخلية هي التي تُعدّ
(ab::assert::test "كتلة فاشلة" false) >/dev/null 2>&1 || true     # rc 1 ينتشر
```

> **الدوال تُستدعى مباشرة** — `ab::assert::test "t" ab::assert::eq inner x x`
> يعمل، لكن التغليف في `bash -c '…'` يطلق صدفة ابنًا **لا تملك دوال
> الوحدة** ويفشل بـrc 127.

### علامتا التخطي وTODO

```bash
ab::assert::skip "اختبار شبكة بطيء" "غير جاهز بعد"
#   ○ SKIP  اختبار شبكة بطيء (غير جاهز بعد)

ab::assert::todo "ميزة مخطط لها"
#   ◌ TODO  ميزة مخطط لها
```

`skip` تزيد عدّاد التخطي؛ و`todo` تزيد عدّاد TODO الداخلي؛ وكلتاهما تزيد
رقم الاختبار الكلي الذي يبني عليه `tap_report` خطته (`1..N`).

### التقارير

`ab::assert::report` تطبع الملخص البشري **وتعيد عدد الإخفاقات** (إشارة
الخروج القياسية لسكربت اختبار):

```
══ Test Results ══
  Passed:  2
  Failed:  0
  Skipped: 1
  TODO:    1
```

```bash
# الخاتمة القياسية:
ab::assert::report
# rc == عدد الإخفاقات — تحت set -e تتوقف الجنحة الفاشلة هنا.
```

`ab::assert::tap_report` تطبع ترويسة TAP v13 وسطر الخطة `1..N`
(حيث N = الناجح + الفاشل + المتخطى + TODO) وتعليقات
`# passed/failed/skipped`:

```
TAP version 13
1..4
# passed: 2
# failed: 0
# skipped: 1
```

> تقرير `tap_report` **لا** يطبع أسطر `ok`/`not ok` لكل اختبار ولا يتضمن
> تعليق TODO — إنه مُلخِّص، لا تدفق TAP كامل.

### العدّادات — `ab::assert::passed` / `ab::assert::failed` / `ab::assert::skipped`

تطبع العدّادات (مفيدة لملخصات مخصصة):

```bash
echo "passed=$(ab::assert::passed) failed=$(ab::assert::failed) skipped=$(ab::assert::skipped)"
```

### الإعداد — `ab::assert::set_bail N` / `ab::assert::set_verbose N`

| الاستدعاء | الأثر |
|---|---|
| `ab::assert::set_bail 1` | عند **أول فشل**، اطبع التقرير على stderr و`exit 1` — العملية كلها تتوقف |
| `ab::assert::set_bail 0` | الافتراضي — الإخفاقات تُسجَّل والسكربت يكمل |
| `ab::assert::set_verbose 1` | التأكيدات الناجحة تطبع `✔ PASS name`؛ وكتل الاختبار تطبع `▶ name` |
| `ab::assert::set_verbose 0` | الافتراضي — النجاح صامت |

```bash
# وضع bail يقتل العملية عند أول فشل (تشغيل عبر subshell هنا):
(ab::assert::set_bail 1; ab::assert::eq "أولًا" a b)   # → يطبع التقرير ويخرج بـ1

# النجاحات في الوضع المطوَّل:
ab::assert::set_verbose 1
ab::assert::eq "مرئي" x x           #   ✔ PASS  مرئي
ab::assert::set_verbose 0
ab::assert::eq "غير مرئي" x x       # (لا يطبع شيئًا)
```

### `ab::assert::reset`

تصفير كل العدّادات وتفريغ قائمة الإخفاقات ومكدس الأجنحة. استدعِها بين
مجموعات الاختبار المستقلة:

```bash
ab::assert::reset   # passed=0 failed=0 skipped=0 todo=0 test_num=0
```

---

## مثال كامل قابل للتشغيل — اختبار سكربت حقيقي

```bash
#!/usr/bin/env bash
# test_myapp.sh — شغّله بـ: bash test_myapp.sh
# يبني تطبيقًا وهميًا صغيرًا في مجلد مؤقت ثم يختبر عقد CLI الخاص به.
set -euo pipefail
source /path/to/astrabash.sh
ab::import assert

appdir="$(mktemp -d)"
cat > "${appdir}/myapp" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --help)    echo "usage: myapp [--help] [--version]" ;;
  --version) echo "1.4.2" ;;
  stats)     echo "records: 42" ;;
  init)      mkdir -p "${MYAPP_HOME:-$HOME/.myapp}" && printf '{}' > "${MYAPP_HOME:-$HOME/.myapp}/config.json" ;;
  *)         exit 2 ;;
esac
EOF
chmod +x "${appdir}/myapp"

ab::assert::suite_begin "myapp CLI"

# --help يخرج بـ0 ويذكر usage
ab::assert::exits_ok "علم المساعدة" "${appdir}/myapp" --help
ab::assert::output_contains "نص المساعدة" "usage" "${appdir}/myapp" --help

# صيغة الإصدار X.Y.Z
ver="$("${appdir}/myapp" --version)"
ab::assert::matches "صيغة الإصدار" "$ver" '^[0-9]+\.[0-9]+\.[0-9]+$'

# ملف الإعدادات أُنتج وبه أقواس JSON
export MYAPP_HOME="${appdir}/home"          # نُبقي الاختبار معزولًا
"${appdir}/myapp" init >/dev/null
ab::assert::file_exists "الإعدادات أُنشئت" "${MYAPP_HOME}/config.json"
ab::assert::output_contains "أقواس JSON" "{" cat "${MYAPP_HOME}/config.json"

# سلامة عددية
ab::assert::output_contains "سجلات محمّلة" "42" "${appdir}/myapp" stats

ab::assert::suite_end
ab::assert::report
rm -rf "${appdir}"
```

## مثال كامل قابل للتشغيل — وضع CI صارم

```bash
#!/usr/bin/env bash
# ci_tests.sh — توقف عند أول فشل، تقدم مطوَّل، TAP في النهاية
set -euo pipefail
source /path/to/astrabash.sh
ab::import assert

ab::assert::set_bail 1       # أول فشل = تقرير على stderr + خروج بـ1
ab::assert::set_verbose 1    # أظهر كل سطر PASS

ab::assert::suite_begin "ci"
ab::assert::cmd_exists "bash متاح" bash
ab::assert::exits_ok "true يعمل" true
ab::assert::output_eq "مخرجات الدخان" "OK" echo OK
ab::assert::suite_end
# في خط CI حقيقي، استبدل الأوامر أعلاه بأوامرك:
#   ab::assert::exits_ok "اختبارات الوحدة" bash tests/unit.sh
```

---

## القواعد الذهبية

1. **سمِّ كل تأكيد** — الاسم هو الوسيط الأول والشيء الوحيد الذي ستراه عندما
   تفشل جنحة بعد ثلاثة أيام.
2. **احمِ الفشل المتوقع تحت `set -e`** — لُفّه في subshell مع `|| true`، وإلا
   فأول `rc 1` يقتل سكربت اختبارك.
3. **اختم بـ`ab::assert::report`** — قيمتها المعادة هي رمز خروجك؛ لا تكتب
   `exit 0` يدويًا بعد جنحة فاشلة أبدًا.
4. **اعمل `reset` بين المجموعات المستقلة** — العدّادات حالة وحدة عامة؛
   الأرقام القديمة تنتج ملخصات كاذبة.
5. **استدعِ الدوال مباشرة في كتل `test`** — أبناء `bash -c '…'` لا يرثون
   دوال الوحدة (rc 127).
6. **`set_bail 1` لـCI لا للتشغيل المحلي** — محليًا تريد عادةً التقرير
   الكامل؛ وفي CI تريد أول فشل فورًا.

---

## ما لا وجود له

هذه الأسماء تظهر في أمثلة قديمة ومقتطفات مولّدة من نماذج الذكاء الاصطناعي.
هي **ليست جزءًا من الإطار** — استدعاء أي منها يفشل. البدائل المُتحقق منها
بين قوسين:

| الشبح | الواقع |
|---|---|
| `ab::assert::ge NAME A B` | `ab::assert::gte NAME A B` |
| `ab::assert::le NAME A B` | `ab::assert::lte NAME A B` |
| `ab::assert::between NAME V MIN MAX` | `ab::assert::gte … && ab::assert::lte …` (تأكيدان) |
| `ab::assert::exit_code NAME N CMD…` | `ab::assert::exits_ok` / `ab::assert::exits_fail` (فحص 0/غير-0 فقط) |
| `ab::assert::file_not_exists NAME PATH` | `! [[ -f $PATH ]]` بنفسك (لا تأكيد ملف منفي) |
| `ab::assert::arr_contains NAME ARR VALUE` | حلقة مع `ab::assert::contains`، أو `ab::arr::contains` + `ab::assert::true` |
| `ab::assert::arr_length NAME ARR N` | `ab::assert::eq NAME "$N" "${#ARR[@]}"` |
| `ab::assert::match NAME STR PATTERN` | `ab::assert::matches` (انتبه إلى الـ*es*) |
| `ab::assert::not_match NAME STR PATTERN` | `ab::assert::not_matches` |
| `ab::assert::section TITLE` | `ab::assert::suite_begin TITLE` / `ab::assert::suite_end` |
| `ab::assert::summary` | `ab::assert::report` (بشري) / `ab::assert::tap_report` (TAP) |
| `ab::assert::fail NAME` | لا إجبار فشل مباشر — استدعِ `ab::assert::eq NAME want got` بقيمتين مختلفتين معلومتين |

انظر [تقرير تدقيق الدقة](../accuracy-audit.md) للمنهجية.

---

## انظر أيضًا

- [وحدة arr](arr.md) — مساعدات المصفوفات المستخدمة داخل تأكيدات المصفوفات
- [وحدة ansi](ansi.md) — تسلسلات الهروب وراء الإخراج الملون
- [دليل الاختبار](../../testing/guide.md) — نقطة دخول أجنحة اختبار
  الإطار نفسه التي تستهلك هذه الوحدة
