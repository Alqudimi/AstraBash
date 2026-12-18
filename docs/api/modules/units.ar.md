# units — تحويلات الوحدات المألوفة للإنسان

**[English](units.md) | العربية**

وحدة `units` تحوّل بين الوحدات المقروءة للإنسان والمقروءة للآلة: أحجام
البايتات (`1.5 KiB` <-> `1536`)، والمدد الزمنية (`1h 2m 3s` <-> ثوانٍ)،
ودرجات الحرارة (مئوية / فهرنهايت / كلفن).

كل شيء **صدَف خالص** — حسابات أعداد صحيحة 64-بت في باش فقط، بلا `awk` ولا
`bc` ولا `python`. القيم العشرية تُحمل داخليًا كـ*ملي-وحدات* (القيمة × 1000)
فتحتفظ النتائج بدقة 3 منازل عشرية مع تقريب النصف بعيدًا عن الصفر. لا شيء
يُفرَّع (fork)، فالمحوّلات رخيصة بما يكفي لتُستدعى داخل الحلقات الضيقة.

كل وسيط رقمي يُتحقق منه **قبل** أي حساب: المدخل السيئ يحصل على سطر
`[units] WARN: ...` على stderr وكود خروج 1 — أبدًا `0` صامتة، وأبدًا سكربت
مُجهض تحت `set -e`.

```bash
ab::import units
```

> **ملاحظة الدقة (2026-12-18/19، AstraBash 2.3.25→2.3.26).** كل رقم
> ومثال في هذه الصفحة نُفِّذ على الإطار الحقيقي قبل النشر
> (`scripts/verify_units_doc.sh` — 61 فحصًا، ومن ضمنها إصلاح مخرَج مزوّر
> في المسودة: 1500B تعرض `1.46 KiB` لا ما قد يُتوقَّع من قسمة خاطئة).
> كود الأمثلة أدناه متطابق حرفيًا مع الصفحة الإنجليزية التوأم.

---

## بداية سريعة

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

# Byte sizes — human display and back
ab::units::to_human 1536                 # → 1.5 KiB
ab::units::parse_human "1.5 KiB"         # → 1536

# Durations — seconds and back
ab::units::to_duration 3661              # → 1h 1m 1s
ab::units::parse_duration "1h 1m 1s"     # → 3661

# Temperature
ab::units::temp_convert 37 C F           # → 98.6
```

---

## أحجام البايتات

تعرف الوحدة عائلتي وحدات بايت ويجوز خلطهما بحرية:

| العائلة | الوحدات | الأساس | الكتابة البديلة |
|---|---|---|---|
| IEC (ثنائية) | KiB، MiB، GiB، TiB | 1024 | kib، mib، gib، tib |
| SI (عشرية) | KB، MB، GB، TB | 1000 | kb، mb، gb، tb |
| مجردة | B | 1 | b |

كتابات الوحدات غير حساسة لحالة الأحرف (`"1 MiB"` و`"1 mib"` و`"1MIB"` واحدة).
العدد الصحيح المجرد يعني بايتات مجردة دائمًا.

### `ab::units::to_human BYTES [FORMAT]`

تنسّق عدد بايتات كسلسلة بشرية مختصرة باختيار أكبر وحدة تبلغها القيمة تلقائيًا.
`FORMAT` يحدد عائلة المقياس: `iec` (الافتراضي) أو `si`. العرض يحتفظ بحد أقصى
منزلتين عشريتين (تقريب النصف لأعلى) مع حذف الأصفار الزائدة.

```bash
ab::units::to_human 0                    # → 0 B
ab::units::to_human 999                  # → 999 B
ab::units::to_human 1024                 # → 1 KiB
ab::units::to_human 1536                 # → 1.5 KiB
ab::units::to_human 1048576              # → 1 MiB
ab::units::to_human 34359738368          # → 32 GiB
ab::units::to_human 1099511627776        # → 1 TiB
ab::units::to_human 1500 si              # → 1.5 KB   (SI family)
ab::units::to_human 1500                 # → 1.46 KiB (IEC is the default — 1500/1024, not 1500/1000)
```

### `ab::units::parse_human STRING`

العكس: تحليل حجم بايتات بشري والعودة إلى بايتات صحيحة. تقبل مسافة اختيارية
بين العدد والوحدة، وأي كتابة وحدة من الجدول أعلاه، والأعداد المجردة. النتيجة
الكسرية تُقرَّب إلى أقرب بايت.

```bash
ab::units::parse_human "1.5 KiB"         # → 1536
ab::units::parse_human "10MB"            # → 10000000
ab::units::parse_human "10 MB"           # → 10000000 (space is optional)
ab::units::parse_human "0.5 GiB"         # → 536870912
ab::units::parse_human "12345"           # → 12345 (bare = bytes)
ab::units::parse_human "1.1 KiB"         # → 1126 (1126.4 rounds to nearest byte)
```

أمان الذهاب والعودة: القيم القابلة للتمثيل التام تنجو من
`to_human` → `parse_human` دون تغيير (`1536` → `"1.5 KiB"` → `1536`).
القيم المقرَّبة للعرض (منزلتان) **لا** تعود بدقة مقصودًا — هذا عقد العرض
لا عيب.

### `ab::units::convert_bytes VALUE FROM TO`

تحوّل كمية بايتات بين أي وحدتين، SI وIEC مختلطتين. `VALUE` يجوز أن يكون
عشريًا؛ المخرَج يحتفظ بحد أقصى 3 منازل عشرية مع حذف الأصفار. `TO=B` يعطي
عدد بايتات صحيحًا دائمًا.

```bash
ab::units::convert_bytes 1048576 B MiB   # → 1
ab::units::convert_bytes 1.5 GB MB       # → 1500
ab::units::convert_bytes 1 GiB MB        # → 1073.742
ab::units::convert_bytes 1 KiB KB        # → 1.024
ab::units::convert_bytes 3 GB B          # → 3000000000
ab::units::convert_bytes 5000000 B GB    # → 0.005
```

---

## المدد الزمنية

### `ab::units::to_duration SECONDS`

تعرض عدد ثوانٍ كمدة بشرية مختصرة. المكونات الصفرية تُحذف؛ و`0` تُطبع `0s`.

```bash
ab::units::to_duration 0                 # → 0s
ab::units::to_duration 59                # → 59s
ab::units::to_duration 60                # → 1m
ab::units::to_duration 3661              # → 1h 1m 1s
ab::units::to_duration 86401             # → 1d 1s
ab::units::to_duration 90061             # → 1d 1h 1m 1s
```

### `ab::units::parse_duration STRING`

العكس: تحليل مدة والعودة إلى مجموع الثواني. الصيغتان المختصرة والمتباعدة
متكافئتان (`1h1m1s` == `1h 1m 1s`)؛ اللواحق أحرف صغيرة `d`/`h`/`m`/`s`؛
والعدد المجرد يعني ثوانٍ مجردة.

```bash
ab::units::parse_duration "90"           # → 90
ab::units::parse_duration "1h 1m 1s"     # → 3661
ab::units::parse_duration "1h30m"        # → 5400
ab::units::parse_duration "2d"           # → 172800
```

`to_duration` ↔ `parse_duration` ذهاب وعودة تام لكل عدد ثوانٍ صحيح.

---

## درجات الحرارة

### `ab::units::temp_convert VALUE FROM TO`

تحوّل بين المئوية (`C`) وفهرنهايت (`F`) وكلفن (`K`). `VALUE` يجوز أن يكون
سالبًا وعشريًا؛ أحرف الوحدات غير حساسة للحالة. الحساب بملي-درجات فالنتائج
تحمل دقة 3 منازل عشرية.

```bash
ab::units::temp_convert 37 C F           # → 98.6
ab::units::temp_convert 98.6 F C         # → 37
ab::units::temp_convert 100 C K          # → 373.15
ab::units::temp_convert 273.15 K C       # → 0
ab::units::temp_convert 32 F K           # → 273.15
ab::units::temp_convert 310.15 K F       # → 98.6
ab::units::temp_convert -40 C F          # → -40   (the famous crossover)
```

التحويل إلى الوحدة نفسها هو المطابقة (ويطبع تنسيق العشرية):
`ab::units::temp_convert 36.6 c c` → `36.6`.

> **ملاحظة:** المحوّل حساب مجرد — القيم دون الصفر المطلق تُحوَّل ولا تُرفض.

---

## معالجة الأخطاء

كل رفض يتبع عقد البيت: سطر `[units] WARN: ...` واحد على **stderr** + كود
خروج `1`. التحذيرات إشارتك الوحيدة — stdout للاستدعاء الفاشل فارغ.

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

if ! size="$(ab::units::parse_human "1 XB" 2>/dev/null)"; then
  echo "invalid size, falling back to 0"
  size=0
fi
echo "size=${size}"        # → size=0

# The same rejection under set -e does NOT abort your script:
ab::units::to_duration "1h2x" || echo "invalid duration, continuing"
```

المدخلات المرفوضة تشمل: الأعداد غير الرقمية أو السالبة حيث يُشترط غير
السالب، والوحدات المجهولة، والسلاسل الفارغة، والمدد بلاحق مجهولة أو حروف
كبيرة، والقيم التي تفيض حسابيًا 64-بت (باش يُلِفّ الأعداد خارج المدى بصمت،
لذا تتحقق الوحدة من المقدارات كسلاسل قبل تقييم أي شيء).

---

## العقد الرقمي

- **حساب بمجال الملي.** العشريات تُخزَّن × 1000 داخليًا؛ `37.5 C` هي `37500`
  حتى لحظة الطبع. منازل المخرَج العشرية تُقرَّب نصفًا بعيدًا عن الصفر وتُقص
  (`1.500` → `1.5`، `2.000` → `2`).
- **قص الكسور عند الإدخال.** أكثر من 3 منازل كسرية تُقص: `37.5555` تُقرأ
  `37.555`.
- **لا فخاخ ثمانية.** مدخل المستخدم مثل `010` يُفرَض عشريًا (10 لا 8) بالبادئة
  `10#` في كل موضع.
- **سقف 64-بت.** كل ما يتجاوز 2⁶³−1 (9,223,372,036,854,775,807) يُرفض بتحذير
  خارج المدى بدل الالتفاف الصامت إلى قيم زائفة.

---

## مثال كامل: تقرير استخدام القرص

```bash
#!/usr/bin/env bash
# Human-readable disk report with units — copy, paste, run.
set -euo pipefail
source /path/to/astrabash.sh
ab::import units
ab::import str

FILES=("access.log:1048576" "core.dump:734003200" "video.mp4:2201170739" "notes.txt:512")

printf '%-12s %14s %10s\n' "FILE" "BYTES" "HUMAN"
for entry in "${FILES[@]}"; do
  name="${entry%%:*}"
  bytes="${entry##*:}"
  printf '%-12s %14s %10s\n' "${name}" "${bytes}" "$(ab::units::to_human "${bytes}")"
done

# Budget line: a 2 GiB limit stated by a human, checked against real bytes
LIMIT="$(ab::units::parse_human "2 GiB")"
echo "limit=${LIMIT} bytes ($(ab::units::to_human "${LIMIT}"))"

for entry in "${FILES[@]}"; do
  name="${entry%%:*}"
  bytes="${entry##*:}"
  if (( bytes > LIMIT )); then
    echo "OVER: ${name} needs $(ab::units::to_human "${bytes}") of the $(ab::units::to_human "${LIMIT}") budget"
  fi
done
```

المخرَج (هذا السكربت بعينه نُفِّذ على نسخة AstraBash 2.3.25 قبل النشر):

```text
FILE                  BYTES      HUMAN
access.log          1048576      1 MiB
core.dump         734003200    700 MiB
video.mp4        2201170739   2.05 GiB
notes.txt               512      512 B
limit=2147483648 bytes (2 GiB)
OVER: video.mp4 needs 2.05 GiB of the 2 GiB budget
```

أمران يستحقان الانتباه في المخرَج الحقيقي: `2201170739` بايت تعرض `2.05 GiB`
(النسبة الحقيقية 2.0499… مقرَّبة نصفًا لأعلى إلى منزلتين)، و`734003200` تعرض
`700 MiB` بالضبط لأنها مضرب تام من 1 MiB — بلا منازل عشرية مُختلقة. كل مخرَج
موثق في هذه الصفحة من تشغيل فعلي لا من تقدير.

## مثال كامل: عدّ تنازلي من مواصفة بشرية

```bash
#!/usr/bin/env bash
# Sleep for a human-specified duration — copy, paste, run.
set -euo pipefail
source /path/to/astrabash.sh
ab::import units

SPEC="${1:-45s}"                       # try: ./script.sh "1h 30m"
SECONDS_TOTAL="$(ab::units::parse_duration "${SPEC}")"
echo "sleeping ${SECONDS_TOTAL}s (= $(ab::units::to_duration "${SECONDS_TOTAL}"))"

REMAINING="${SECONDS_TOTAL}"
while (( REMAINING > 0 )); do
  STEP=$(( REMAINING > 5 ? 5 : REMAINING ))
  sleep "${STEP}"
  REMAINING=$(( REMAINING - STEP ))
  echo "  $(ab::units::to_duration "${REMAINING}") left"
done
echo "done after $(ab::units::to_duration "${SECONDS_TOTAL}")"
```

```text
$ ./script.sh 45s
sleeping 45s (= 45s)
  40s left
  35s left
  30s left
  25s left
  20s left
  15s left
  10s left
  5s left
  0s left
done after 45s
```

والصيغة البشرية تُحلَّل كما تُطبع: `./script.sh "1h 30m"` يبدأ بـ
`sleeping 5400s (= 1h 30m)`.

---

## انظر أيضًا

- [وحدة math](math.md) — مساعدات الحساب الصحيح (`math::add`، `math::clamp`، ...)
- [وحدة str](str.md) — معالجة السلاسل لتنسيق التقارير
- [وحدة file](file.md) — `file::size` تعيد أعداد البايتات التي تنسّقها هذه الوحدة
- [النموذج الإنجليزي](units.md) — English twin of this page
