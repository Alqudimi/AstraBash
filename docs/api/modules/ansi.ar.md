# ansi — التحكم بالطرفية وتسلسلات الألوان

**[English](ansi.md) | العربية**

وحدة `ansi` هي الطبقة منخفضة المستوى للتحكم بالطرفية في AstraBash: تحريك
المؤشر، مسح الشاشة، التمرير، سمات النص، أكواد الألوان المسماة و256-لون
والألوان الحقيقية (truecolor)، إضافة إلى **مزيل** تسلسلات الهروب و**كاشف
قدرات** الطرفية. كل تسلسل بايتات موثق أدناه التُقط بـ`od -c` أثناء
التحقق — الجداول تعرض البايتات الدقيقة التي تُصدرها كل دالة.

```bash
ab::import ansi
```

> **ملاحظة الدقة (2026-12-16، AstraBash 2.3.20).** هذه الصفحة توثق واجهة
> `ansi` **الحقيقية** — كل الدوال الـ**30**، وكل مثال نُفِّذ قبل النشر
> (`scripts/verify_ansi_assert_docs.sh`، 114 تأكيدًا). كانت النسخة السابقة
> من هذه الصفحة توثق واجهة خيالية (`ab::ansi::color` و`ab::ansi::style`
> و`ab::ansi::wrap` و`ab::ansi::esc` و`ab::ansi::csi` و`ab::ansi::raw`
> و`ab::ansi::is_tty` و`ab::ansi::cols` و`ab::ansi::rows`
> و`ab::ansi::size` و`ab::ansi::cursor_to` و`ab::ansi::clear_line`
> و`ab::ansi::clear_screen` و`ab::ansi::clear_to_end_of_line`
> و`ab::ansi::clear_to_start_of_line`) — لا واحدة منها موجودة. انظر قسم
> [«ما لا وجود له»](#ما-لا-وجود-له) و[تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة — عائلتا الدوال.** هذا أهم شيء لفهم `ansi`:
>
> 1. **دوال الإصدار** (تحريك المؤشر، المسح، التمرير، الحفظ/الاستعادة،
>    الإخفاء/الإظهار) تطبع التسلسل **مباشرة على stdout — فقط عندما يكون
>    stdout طرفية حقيقية**. عند التوجيه إلى أنبوب أو ملف تطبع **لا شيء**
>    إطلاقًا، فلا تمتلئ مخرجاتك الموجهة بعبارات مشوهة. اضبط
>    `AB_ANSI_FORCE=1` لإجبار الإصدار في الاختبارات ولقطات الشاشة.
> 2. **دوال التركيب** (السمات، الألوان، `strip`، `supports_color`،
>    `color_depth`) تعمل **دائمًا** — تعيد سلسلة عبر `printf` القياسي،
>    مصممة للتركيب داخل `$(...)`.
>
> ```
> # stdout موجه بأنبوب: دالة الإصدار صامتة، ودالة التركيب تعيد البايتات
> ab::ansi::cursor_up | wc -c     # → 0   (مُقيدة بالطرفية)
> ab::ansi::bold | wc -c          # → 4   (دائمًا: ESC [ 1 m)
> ```

---

## البداية السريعة

سكربت كامل قابل للنسخ والتشغيل مباشرة:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # عدّل المسار حسب نسختك
ab::import ansi

# 1. احفظ موضع المؤشر، تحرك، ثم استعد
ab::ansi::cursor_save
ab::ansi::cursor_pos 10 1
echo "كُتب هذا في السطر 10 — والمؤشر عاد بعد الاستعادة"
ab::ansi::cursor_restore

# 2. ركّب رسالة منمقة (دوال التركيب تعمل دائمًا حتى في الأنابيب)
banner="$(printf '%s%s%s' "$(ab::ansi::bold)" "$(ab::ansi::fg blue)" "تم النشر بنجاح" "$(ab::ansi::reset)")"
printf '%s\n' "$banner"

# 3. أعد رسم سطر تقدم على نفس السطر (دوال الإصدار تحتاج طرفية أو إجبار)
export AB_ANSI_FORCE=1              # احذفها على طرفية حقيقية
for pct in 25 50 75 100; do
  printf '%s%s' "$(ab::ansi::erase_line)" "جارٍ التنزيل … ${pct}%"
  sleep 0.2
done
printf '\n'
AB_ANSI_FORCE=0

# 4. أزل كل تسلسلات الهروب من سلسلة (تنظيف السجلات)
dirty="$(printf '\033[31mred\033[0m plain')"
printf '%s\n' "$(ab::ansi::strip "$dirty")"   # → plain

# 5. اسأل الطرفية عن قدراتها (غير طرفية → 0 / rc 1)
if ab::ansi::supports_color; then
  echo "عمق ألوان الطرفية: $(ab::ansi::color_depth) لون"
else
  echo "لا دعم ألوان — الإخراج نص ASCII نظيف"
fi
```

---

## الوعي بالطرفية و`AB_ANSI_FORCE`

| الحالة | دوال الإصدار | دوال التركيب |
|---|---|---|
| stdout طرفية | تطبع بايتات الهروب | تعيد البايتات |
| stdout أنبوب / ملف | تطبع **لا شيء** (0 بايت) | تعيد البايتات |
| `AB_ANSI_FORCE=1` في البيئة | تطبع بايتات الهروب | تعيد البايتات |

```bash
# الاختبارات وCI بلا طرفية — أجبر الإصدار للتأكد من البايتات الحقيقية:
export AB_ANSI_FORCE=1
ab::ansi::cursor_up 3 | od -c        # → \033 [ 3 A
AB_ANSI_FORCE=0                      # لا تستخدم unset أبدًا — انظر الملاحظة أدناه
```

- `ab::ansi::supports_color` تعيد rc=1 على stdout غير طرفي، وrc=0 على طرفية
  (إلا إذا كانت `TERM=dumb`)، وrc=0 دائمًا تحت `AB_ANSI_FORCE=1`.
- `ab::ansi::color_depth` تطبع `0` على stdout غير طرفي، و`8` (أساسي) على
  طرفية عادية، و`256` عندما يحوي `TERM` كلمة `256color`، و`16777216` عندما
  يكون `COLORTERM` هو `truecolor`/`24bit` أو `TERM_PROGRAM` أحد
  `iTerm.app`/`Hyper`/`vscode`.

> **لا تستخدم `unset AB_ANSI_FORCE`** بعد تحميل الوحدة — الإطار يعمل تحت
> `set -u` ودوال الإصدار تقرأ المتغير؛ قيمة غير موجودة تُجهضها. أعده
> بـ`AB_ANSI_FORCE=0` بدلًا من ذلك.

---

## الواجهة الأساسية

### تحريك المؤشر

كل دوال التحريك تأخذ عدّادًا اختياريًا، الافتراضي `1`. بنية التسلسل:
`ESC [ <العد> <حرف>`.

| الدالة | تُصدر | المعنى |
|---|---|---|
| `ab::ansi::cursor_up [N]` | `ESC[N A` | صعود N سطرًا |
| `ab::ansi::cursor_down [N]` | `ESC[N B` | نزول N سطرًا |
| `ab::ansi::cursor_right [N]` | `ESC[N C` | يمين N عمودًا |
| `ab::ansi::cursor_left [N]` | `ESC[N D` | يسار N عمودًا |
| `ab::ansi::cursor_pos [ROW] [COL]` | `ESC[ROW;COL H` | قفزة لموضع مطلق (فهرسة من 1) |
| `ab::ansi::cursor_save` | `ESC[s` | تذكّر الموضع الحالي |
| `ab::ansi::cursor_restore` | `ESC[u` | العودة للموضع المحفوظ |

بايتات مُتحقق منها (مع `AB_ANSI_FORCE=1`):

```bash
ab::ansi::cursor_up       # → ESC[1A   (الافتراضي N=1)
ab::ansi::cursor_up 3     # → ESC[3A
ab::ansi::cursor_down 2   # → ESC[2B
ab::ansi::cursor_right    # → ESC[1C
ab::ansi::cursor_left 4   # → ESC[4D
ab::ansi::cursor_pos 10 20    # → ESC[10;20H
ab::ansi::cursor_pos          # → ESC[1;1H  (الافتراضي صف=1 عمود=1)
ab::ansi::cursor_save         # → ESC[s
ab::ansi::cursor_restore      # → ESC[u
```

### ظهور المؤشر وإخفاؤه

```bash
ab::ansi::cursor_hide    # → ESC[?25l   أخفِ المؤشر (دوّارات، قوائم)
ab::ansi::cursor_show    # → ESC[?25h   أعده — اقرن الإخفاء بالإظهار دائمًا
```

```bash
# النمط الكامل لمنطقة دوّارة:
ab::ansi::cursor_hide
# … قم بالعمل، ارسم بـ cursor_up / erase_line …
ab::ansi::cursor_show
```

### المسح

| الدالة | تُصدر | المعنى |
|---|---|---|
| `ab::ansi::erase_line` | `ESC[2K` + CR | امسح السطر كله **وأعد** المؤشر للعمود 1 |
| `ab::ansi::erase_to_eol` | `ESC[K` | امسح من المؤشر حتى نهاية السطر |
| `ab::ansi::erase_screen` | `ESC[2J` + `ESC[H` | امسح الشاشة وأعِد المؤشر لأولها |

```bash
ab::ansi::erase_line       # → ESC[2K\r
ab::ansi::erase_to_eol     # → ESC[K
ab::ansi::erase_screen     # → ESC[2JESC[H
```

> `erase_line` تتضمن إرجاع السطر (`\r`)، لذا فالنمط
> `printf '%s%s' "$(ab::ansi::erase_line)" "نص جديد"` يكتب السطر من العمود 1
> — وهذا هو نمط إعادة رسم التقدم القياسي.

### التمرير

```bash
ab::ansi::scroll_up 2     # → ESC[2S   مرّر المخزون المرئي للأعلى N سطرًا
ab::ansi::scroll_down     # → ESC[1T   مرّر للأسفل (الافتراضي N=1)
```

### سمات النص (عائلة التركيب)

كل دالة سمة تطبع كود SGR الخاص بها؛ وهي **غير** مقيدة بالطرفية. لكل سمة
دالة واحدة بالضبط — لا توجد دالة `style` متعددة السمات.

| الدالة | تُصدر |
|---|---|
| `ab::ansi::reset` | `ESC[0m` |
| `ab::ansi::bold` | `ESC[1m` |
| `ab::ansi::dim` | `ESC[2m` |
| `ab::ansi::italic` | `ESC[3m` |
| `ab::ansi::underline` | `ESC[4m` |
| `ab::ansi::blink` | `ESC[5m` |
| `ab::ansi::inverse` | `ESC[7m` |

```bash
# ركّب سمة + لون + نص + إعادة تعيين — النمط القانوني:
printf '%s%s%s\n' "$(ab::ansi::bold)" "عنوان" "$(ab::ansi::reset)"
printf '%s%s%s%s%s\n' \
  "$(ab::ansi::underline)" "$(ab::ansi::fg red)" "عاجل" "$(ab::ansi::reset)"
```

### الألوان المسماة — `ab::ansi::fg NAME` / `ab::ansi::bg NAME`

كلتاهما تأخذ **اسم** لون (أحرف صغيرة أو كبيرة — البحث غير حساس لحالة
الأحرف عبر `${color,,}`)، الافتراضي `default`، وتطبع تسلسل SGR. الأسماء
المجهولة تعود لكود الافتراضي (39 للمقدمة / 49 للخلفية) — لا تُجهض بلا خطأ.

| الاسم | كود المقدمة | كود الخلفية | | الاسم الفاتح | المقدمة | الخلفية |
|---|---|---|---|---|---|---|
| `black` | 30 | 40 | | `bright_black` | 90 | 100 |
| `red` | 31 | 41 | | `bright_red` | 91 | 101 |
| `green` | 32 | 42 | | `bright_green` | 92 | 102 |
| `yellow` | 33 | 43 | | `bright_yellow` | 93 | 103 |
| `blue` | 34 | 44 | | `bright_blue` | 94 | 104 |
| `magenta` | 35 | 45 | | `bright_magenta` | 95 | 105 |
| `cyan` | 36 | 46 | | `bright_cyan` | 96 | 106 |
| `white` | 37 | 47 | | `bright_white` | 97 | 107 |
| `default` | 39 | 49 | | | | |

بايتات مُتحقق منها:

```bash
ab::ansi::fg red            # → ESC[31m
ab::ansi::bg yellow         # → ESC[43m
ab::ansi::fg bright_blue    # → ESC[94m
ab::ansi::bg bright_white   # → ESC[107m
ab::ansi::fg MAGENTA        # → ESC[35m   (غير حساسة لحالة الأحرف)
ab::ansi::fg                # → ESC[39m   (بلا وسيط = الافتراضي)
ab::ansi::fg nosuchcolor    # → ESC[39m   (مجهول = الافتراضي، بلا خطأ)
ab::ansi::bg                # → ESC[49m
```

### لوحة 256 لونًا — `ab::ansi::fg256 N` / `ab::ansi::bg256 N`

```bash
ab::ansi::fg256 208     # → ESC[38;5;208m   (برتقالي من لوحة xterm)
ab::ansi::fg256         # → ESC[38;5;15m    (الافتراضي 15 = أبيض فاتح)
ab::ansi::bg256 17      # → ESC[48;5;17m
ab::ansi::bg256         # → ESC[48;5;0m     (الافتراضي 0 = أسود)
```

خريطة اللوحة: `0–7` الألوان القياسية، `8–15` الفاتحة، `16–231` مكعب RGB
بقياس 6×6×6، `232–255` تدرّج الرمادي.

### الألوان الحقيقية — `ab::ansi::fg_rgb R G B` / `ab::ansi::bg_rgb R G B`

```bash
ab::ansi::fg_rgb 255 100 0    # → ESC[38;2;255;100;0m   (برتقالي)
ab::ansi::fg_rgb              # → ESC[38;2;255;255;255m (الافتراضي 255 255 255)
ab::ansi::bg_rgb 10 20 30     # → ESC[48;2;10;20;30m
ab::ansi::bg_rgb              # → ESC[48;2;0;0;0m       (الافتراضي 0 0 0)
```

```bash
# لافتة مركبة من truecolor + إعادة تعيين، مُتحقق منها بايتًا بايتًا:
banner="$(printf '%s%s%s' "$(ab::ansi::fg_rgb 255 100 0)" "Orange" "$(ab::ansi::reset)")"
# بايتات اللافتة: ESC[38;2;255;100;0m Orange ESC[0m
printf '%s\n' "$banner"
ab::ansi::strip "$banner"     # → Orange   (أزيلت بايتات الهروب)
```

### `ab::ansi::strip STRING`

أزل **كل** تسلسلات هروب ANSI من سلسلة — أكواد ألوان SGR (المنتهية بـ`m`)
وأكواد المؤشر/المسح/الموضع (المنتهية بـ`G K H F J A B C D s u h l`)
معًا. منفذة بـ`sed`؛ والنص العادي يبقى كما هو.

```bash
ab::ansi::strip "$(printf '\033[31mred\033[0m plain')"   # → red plain
ab::ansi::strip "$(printf 'x\033[2Ky\033[10;20Hz')"      # → xyz
ab::ansi::strip "plain text"                             # → plain text
```

الاستخدام النموذجي: نظّف مخرجات الأدوات قبل كتابتها في ملف سجل، أو احسب
الطول المرئي لسلسلة ملونة:

```bash
visible_len() { ab::ansi::strip "$1" | wc -m; }
```

### كشف القدرات — `ab::ansi::supports_color` / `ab::ansi::color_depth`

```bash
if ab::ansi::supports_color; then
  case "$(ab::ansi::color_depth)" in
    16777216) echo "طرفية ألوان حقيقية" ;;
    256)      echo "طرفية 256 لونًا" ;;
    8)        echo "طرفية 16 لونًا أساسية" ;;
    0)        echo "لا طرفية — كتابة نص نظيف" ;;
  esac
fi
```

منطق الكشف (مُتحقق منه):

| البيئة | `supports_color` | `color_depth` تطبع |
|---|---|---|
| stdout ليس طرفية | rc=1 | `0` |
| طرفية و`TERM=vt100` (بلا COLORTERM) | rc=0 | `8` |
| طرفية و`TERM=xterm-256color` | rc=0 | `256` |
| طرفية و`COLORTERM=truecolor` | rc=0 | `16777216` |
| `AB_ANSI_FORCE=1` مع أي TERM | rc=0 | وفق قواعد TERM أعلاه |

---

## مثال كامل قابل للتشغيل — سطر تقدم متحرك

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import ansi

# حاكِ تنزيلًا بسطر واحد يُعاد رسمه.
# يعمل على طرفية حقيقية كما هو؛ وفي CI اضبط AB_ANSI_FORCE=1.
[[ -t 1 ]] || export AB_ANSI_FORCE=1

printf '%s' "جارٍ التنزيل … 0%"
for pct in 10 20 30 40 50 60 70 80 90 100; do
  sleep 0.1
  printf '%s%s' "$(ab::ansi::erase_line)" "جارٍ التنزيل … ${pct}%"
done
printf '\n%s%s%s%s\n' \
  "$(ab::ansi::bold)" "$(ab::ansi::fg green)" "اكتمل التنزيل" "$(ab::ansi::reset)"
```

## مثال كامل قابل للتشغيل — ألوان آمنة لسكربتات قد تُوجَّه

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import ansi

# قرار الألوان يُتخذ مرة واحدة، ثم تركيب خالص:
if ab::ansi::supports_color; then
  ok="$(ab::ansi::fg green)"; err="$(ab::ansi::fg red)"; off="$(ab::ansi::reset)"
else
  ok=""; err=""; off=""
fi

report() {
  if [[ "$1" == "ok" ]]; then
    printf '%s✓ %s%s\n' "$ok" "$2" "$off"
  else
    printf '%s✗ %s%s\n' "$err" "$2" "$off"
  fi
}

report ok  "نجحت الاختبارات"
report err "القرص على وشك الامتلاء"

# الملف الموجه يبقى نظيفًا 100%:
ab::ansi::strip "$(report ok "مرَّر خلال strip")"
```

---

## القواعد الذهبية

1. **اقتبس كل استبدال أوامر** — `printf '%s' "$(ab::ansi::bold)"`، لا استبدال
   مجردًا `$(...)`: بايتات الهروب آمنة لكن العادة تمنع أخطاءً حقيقية في
   مواضع أخرى.
2. **أنهِ كل تشغيلة منمقة بـ`ab::ansi::reset`** — السمات غير المُعاد تعيينها
   تنزف إلى كل ما يطبعه السكربت بعدها.
3. **دوال الإصدار للرسم المباشر، ودوال التركيب لبناء السلاسل.** إذا كنت
   داخل `$(...)` فأنت تريد عائلة التركيب (`bold`، `fg`، …) — عائلة الإصدار
   لن تطبع شيئًا هناك إلا مع الإجبار.
4. **اقرن `cursor_hide` بـ`cursor_show`** — مؤشر مخفي في سكربت منهار يعني
   تذكرة دعم. استخدم فخًا: `trap 'ab::ansi::cursor_show' EXIT`.
5. **لا تستخدم `unset AB_ANSI_FORCE`** تحت `set -u` — عيّن `AB_ANSI_FORCE=0`.
6. **نظّف بـ`strip` قبل القياس** — `wc -m` على سلسلة ملونة تعدّ بايتات
   الهروب؛ نظّف أولًا ثم قِس.

---

## ما لا وجود له

هذه الأسماء تظهر في أمثلة قديمة ومقتطفات مولّدة من نماذج الذكاء الاصطناعي.
هي **ليست جزءًا من الإطار** — استدعاء أي منها يفشل. البدائل المُتحقق منها
بين قوسين:

| الشبح | الواقع |
|---|---|
| `ab::ansi::color FG [BG]` | `ab::ansi::fg NAME` + `ab::ansi::bg NAME` (مقدمة وخلفية منفصلتان) |
| `ab::ansi::style STYLES…` | دالة لكل سمة: `ab::ansi::bold` و`ab::ansi::italic` و… |
| `ab::ansi::wrap TEXT CODES…` | `printf '%s%s%s' "$(ab::ansi::bold)" "$TEXT" "$(ab::ansi::reset)"` |
| `ab::ansi::esc` / `ab::ansi::csi` | ابنِ بنفسك: `printf '\033[…'` (لا يوجد باني تسلسلات) |
| `ab::ansi::cursor_to ROW COL` | `ab::ansi::cursor_pos ROW COL` |
| `ab::ansi::clear_line` | `ab::ansi::erase_line` |
| `ab::ansi::clear_screen` | `ab::ansi::erase_screen` |
| `ab::ansi::clear_to_end_of_line` | `ab::ansi::erase_to_eol` |
| `ab::ansi::clear_to_start_of_line` | لا مقابل — أصدر `ESC[1K` بنفسك: `printf '\033[1K'` |
| `ab::ansi::is_tty` | `[[ -t 1 ]]` (bash خالص) |
| `ab::ansi::raw` | لا مقابل — الوضع الخام يحتاج `stty raw -echo` (أداة خارجية) |
| `ab::ansi::cols` | `tput cols` أو `${COLUMNS:-80}` (لا مساعد في الإطار) |
| `ab::ansi::rows` | `tput lines` (لا مساعد في الإطار) |
| `ab::ansi::size` | `tput cols` + `tput lines` (لا مساعد في الإطار) |

لمساعدات ألوان عالية المستوى تتخفى تلقائيًا (تفحص القدرات نيابة عنك)، انظر
[وحدة color](color.md).

انظر [تقرير تدقيق الدقة](../accuracy-audit.md) للمنهجية.

---

## انظر أيضًا

- [وحدة color](color.md) — مساعدات ألوان عالية المستوى مع ثيمات
- [وحدة assert](assert.md) — إطار الاختبار (يلوّن مخرجاته)
- [وحدة progress](progress.md) — أشرطة تقدم مبنية على هذه التسلسلات
- [وحدة ui](ui.md) — صناديق وجداول وسطور حالة
