# str — معالجة السلاسل النصية

**[English](str.md) | العربية**

وحدة `str` هي العمل على النصوص بـ bash خالص: التقليم، تحويل الحالة، القياس،
البحث، الاستبدال، الحشو، التقسيم/الضم، محرك قوالب `{{VAR}}` صغير، وإزالة
رموز ANSI. كل شيء يعمل بالتوسيع البارامتري والمدمجات — صفر عمليات فرعية في
المسارات الساخنة، فالأمان معه في استدعائه داخل الحلقات.

```bash
ab::import str
```

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.9).** هذه الصفحة توثق واجهة
> `str` **الحقيقية** — كل الدوال الـ**32**، وكل مثال نُفِّذ قبل النشر. كانت
> الصفحة سلفًا توثق واجهة خيالية (`ab::str::length` و`ab::str::capitalize`
> و`ab::str::char_at` و`ab::str::collapse` و`ab::str::html_escape`
> و`ab::str::lines` و`ab::str::remove` و`ab::str::split_into`
> و`ab::str::trim_left` و`ab::str::trim_right` و`ab::str::url_encode`
> و`ab::str::url_decode` و`ab::str::sprintf`…) غير موجودة — الأسماء
> الحقيقية هي `len` و`title` و`substr` و`normalize_ws` و`split`
> و`trim`/`ltrim`/`rtrim`، وترميز الروابط في [`url`](url.md)/[`http`](http.md).
> انظر [تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** كل طابعة تكتب على stdout — التقط بـ
> `x="$(ab::str::lower "$s")"`. الوسيط **موضعي** لا stdin: مرر السلسلة
> كوسيط مقتبس. `split` هي الدالة الوحيدة المطفّرة: تملأ مصفوفة **بالاسم**
> في الشل الحالي.

---

## المسافات البيضاء

### `ab::str::trim STRING`

يقلّم المسافات من الطرفين (بداية ونهاية). تمريرة واحدة، صفر عمليات فرعية.

```bash
s="$(ab::str::trim '   hello world   ')"
echo "s=$s"   # ← s=hello world
```

### `ab::str::ltrim STRING` / `ab::str::rtrim STRING`

يقلّم اليسار فقط / اليمين فقط.

```bash
echo "$(ab::str::ltrim '   hello   ')"   # ← hello   (المسافات الأخيرة بقيت)
echo "$(ab::str::rtrim '   hello   ')"   # ←    hello (المسافات الأولى بقيت)
```

### `ab::str::normalize_ws STRING`

يقلّم ثم يطوي كل مدى من المسافات الداخلية إلى مسافة واحدة.

```bash
echo "$(ab::str::normalize_ws '  too   many    spaces  ')"   # ← too many spaces
```

---

## تحويل الحالة

### `ab::str::upper STRING` / `ab::str::lower STRING`

أحرف كبيرة / صغيرة (‏`${var^^}` / `${var,,}` في bash وأمثالها في zsh).

```bash
echo "$(ab::str::upper 'hello World')"   # ← HELLO WORLD
echo "$(ab::str::lower 'Hello WORLD')"   # ← hello world
```

### `ab::str::title STRING`

يِعلّم أول حرف من كل كلمة بحرف كبير.

```bash
echo "$(ab::str::title 'hello world bash')"   # ← Hello World Bash
```

---

## القياس

### `ab::str::len STRING`

يطبع عدد المحارف.

```bash
echo "$(ab::str::len 'hello')"   # ← 5
```

### `ab::str::count STRING NEEDLE`

يطبع كم مرة يظهر NEEDLE (بدون تداخل).

```bash
echo "$(ab::str::count 'a-b-c-a-b' 'b')"    # ← 2
echo "$(ab::str::count 'aaaa' 'aa')"        # ← 2 (بدون تداخل)
```

---

## البحث

### `ab::str::contains STRING NEEDLE`

محمولة: هل تحتوي STRING على NEEDLE في أي مكان؟

```bash
ab::str::contains 'hello world' 'wor' && echo yes || echo no   # ← yes
```

### `ab::str::starts_with STRING PREFIX` / `ab::str::ends_with STRING SUFFIX`

```bash
ab::str::starts_with 'hello world' 'hell' && echo yes || echo no   # ← yes
ab::str::ends_with   'hello world' 'rld'  && echo yes || echo no   # ← yes
```

### `ab::str::index_of STRING NEEDLE`

يطبع فهرس أول ظهور (تبدأ من 0)، أو `-1` عند الغياب.

```bash
echo "$(ab::str::index_of 'hello world' 'world')"   # ← 6
echo "$(ab::str::index_of 'hello world' 'xyz')"     # ← -1
```

---

## التحويل

### `ab::str::replace STRING FROM TO`

يستبدل **أول** ظهور لـ FROM.

```bash
echo "$(ab::str::replace 'a-b-c' '-' '+')"   # ← a+b-c
```

### `ab::str::replace_all STRING FROM TO`

يستبدل **كل** ظهور لـ FROM.

```bash
echo "$(ab::str::replace_all 'a-b-c-d' '-' '+')"   # ← a+b+c+d
```

### `ab::str::reverse STRING`

يعكس المحارف.

```bash
echo "$(ab::str::reverse 'abcdef')"   # ← fedcba
```

### `ab::str::substr STRING START [LENGTH]`

سلسلة فرعية من START (يبدأ من 0)؛ بلا LENGTH تمتد للنهاية.

```bash
echo "$(ab::str::substr 'hello world' 6 5)"   # ← world
echo "$(ab::str::substr 'hello world' 6)"     # ← world
```

### `ab::str::truncate STRING [MAX] [SUFFIX]`

يقص STRING إلى MAX حرفًا (الافتراضي 80) ملحقًا SUFFIX (الافتراضي `...`)؛
السلاسل الأقصر من الحد تمر كما هي.

```bash
echo "$(ab::str::truncate 'a very long sentence about bash frameworks' 20)"  # ← a very long sente...
echo "$(ab::str::truncate 'short' 20)"                                       # ← short
```

### `ab::str::slug STRING`

slug ودّي للروابط/أسماء الملفات: أحرف صغيرة، غير الأبجدية الرقمية ← شرطة،
المسافات ← شرطات، وتقليم الطرفين. ملاحظة: تسلسل *مسافة* و*رمز* معًا قد
يترك شرطة مزدوجة (سلوك مُتحقق — تمريرة الطي تعالج الأزواج لا الثلاثيات):

```bash
echo "$(ab::str::slug 'Hello World Framework')"         # ← hello-world-framework
echo "$(ab::str::slug '  Postgres Backup & Restore  ')" # ← postgres-backup--restore
```

اقرن الناتج مع [`ab::validate::is_slug`](validate.md#abvalidateis_slug-string)
لفحص شكله.

### `ab::str::indent STRING [LEVEL] [CHARS]`

يسبق كل سطر بـ LEVEL نسخة من CHARS (الافتراضي: مسافتان).

```bash
printf '%s\n' "$(ab::str::indent 'line1
line2' 2)"
# ←     line1
#     line2
```

### `ab::str::dedent STRING`

يزيل أصغر إزاحة بادئة مشتركة من كل السطور.

### `ab::str::strip_ansi STRING`

يزيل كل رموز ANSI (الألوان وحركات المؤشر) — مفيد قبل كتابة مخرجات مزينة
في ملف سجل.

```bash
plain="$(ab::str::strip_ansi "$(printf '\033[31mred\033[0m')")"
echo "plain=$plain"   # ← plain=red
```

### `ab::str::repeat STRING COUNT`

يعيد STRING‏ COUNT مرة.

```bash
echo "$(ab::str::repeat 'ab' 3)"   # ← ababab
```

---

## الحشو

### `ab::str::pad_left STRING WIDTH [CHAR]` / `ab::str::pad_right STRING WIDTH [CHAR]` / `ab::str::pad_center STRING WIDTH [CHAR]`

يحشي إلى WIDTH (الرمز الافتراضي: مسافة). السلاسل ≥ WIDTH تمر كما هي.

```bash
echo "$(ab::str::pad_left '7' 3 '0')"      # ← 007
echo "$(ab::str::pad_right 'ab' 5 '.')"    # ← ab...
echo "$(ab::str::pad_center 'hi' 6 '-')"   # ← --hi--
```

---

## التقسيم والضم

### `ab::str::split INPUT DELIMITER RESULT_ARRAY_NAME`

يقسم INPUT إلى المصفوفة المسماة RESULT_ARRAY_NAME — **في المكان**، بالاسم،
في الشل الحالي (nameref). يدعم المحددات متعددة المحارف على zsh والمفردة
على bash.

```bash
ab::str::split 'a,b,c' ',' parts
echo "${parts[0]} ${parts[1]} ${parts[2]} (len=${#parts[@]})"   # ← a b c (len=3)
```

### `ab::str::join DELIMITER ITEM...`

يضم العناصر بـ DELIMITER.

```bash
echo "$(ab::str::join ', ' one two three)"   # ← one, two, three
```

---

## الفحوصات والقالب

### `ab::str::is_empty STRING`

محمولة: سلسلة فارغة.

```bash
ab::str::is_empty ''  && echo yes || echo no   # ← yes
ab::str::is_empty 'x' && echo yes || echo no   # ← no
```

### `ab::str::is_numeric STRING`

محمولة: إشارة اختيارية، أرقام، جزء عشري اختياري.

```bash
ab::str::is_numeric '3.14' && echo yes || echo no   # ← yes
ab::str::is_numeric 'abc'  && echo yes || echo no   # ← no
```

### `ab::str::is_alpha STRING`

محمولة: حروف فقط.

```bash
ab::str::is_alpha 'Hello' && echo yes || echo no   # ← yes
```

### `ab::str::template TEMPLATE [KEY=VALUE...]`

يوسّع العناصر النائبة `{{VAR}}`: أزواج `KEY=VALUE` الصريحة أولًا، ثم بقية
العناصر النائبة من البيئة. يجب أن يكون KEY معرّفًا صحيحًا.

```bash
NAME="AstraBash"   # قيمة من البيئة
echo "$(ab::str::template 'Hello {{NAME}}, welcome to {{CITY}}!' CITY='Riyadh')"
# ← Hello AstraBash, welcome to Riyadh!
```

---

## جرد الدوال (كل الدوال الـ32)

| الدالة | النوع | الغرض |
| --- | --- | --- |
| `ab::str::trim` | طابعة | تقليم الطرفين |
| `ab::str::ltrim` | طابعة | تقليم اليسار |
| `ab::str::rtrim` | طابعة | تقليم اليمين |
| `ab::str::normalize_ws` | طابعة | تقليم + طي المسافات |
| `ab::str::upper` | طابعة | أحرف كبيرة |
| `ab::str::lower` | طابعة | أحرف صغيرة |
| `ab::str::title` | طابعة | تكبير أوائل الكلمات |
| `ab::str::len` | طابعة | الطول |
| `ab::str::count` | طابعة | عدد الظهورات |
| `ab::str::contains` | محمولة | فحص سلسلة فرعية |
| `ab::str::starts_with` | محمولة | فحص البادئة |
| `ab::str::ends_with` | محمولة | فحص اللاحقة |
| `ab::str::index_of` | طابعة | أول فهرس / -1 |
| `ab::str::replace` | طابعة | استبدال أول |
| `ab::str::replace_all` | طابعة | استبدال شامل |
| `ab::str::reverse` | طابعة | عكس |
| `ab::str::substr` | طابعة | سلسلة فرعية |
| `ab::str::truncate` | طابعة | قص + لاحقة |
| `ab::str::slug` | طابعة | تحويل لـ slug |
| `ab::str::indent` | طابعة | بادئة للسطور |
| `ab::str::dedent` | طابعة | إزالة الإزاحة المشتركة |
| `ab::str::strip_ansi` | طابعة | إزالة رموز الهروب |
| `ab::str::repeat` | طابعة | تكرار |
| `ab::str::pad_left` | طابعة | حشو يسار |
| `ab::str::pad_right` | طابعة | حشو يمين |
| `ab::str::pad_center` | طابعة | حشو وسط |
| `ab::str::split` | مطفّرة (بالاسم) | تملأ مصفوفة |
| `ab::str::join` | طابعة | ضم عناصر |
| `ab::str::is_empty` | محمولة | فحص الفراغ |
| `ab::str::is_numeric` | محمولة | شكل رقمي |
| `ab::str::is_alpha` | محمولة | حروف فقط |
| `ab::str::template` | طابعة | توسيع `{{VAR}}` |

---

## وحدات ذات صلة

- [`arr`](arr.md) — عمليات المصفوفات بعد تحويل النصوص إلى مصفوفات.
- [`validate`](validate.md) — تحقق صيغ أقوى (بريد، رابط، UUID…).
- [`fmt`](fmt.md) — التنسيق البصري (جداول، صناديق، محاذاة).
- [`url`](url.md) — ترميز النسب المئوية وتحليل الروابط.
