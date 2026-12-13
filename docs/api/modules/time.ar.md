# time — عمليات التاريخ والوقت

**[English](time.md) | العربية**

تغطي وحدة `time` الأشياء الأربعة التي يحتاجها كل سكربت من الوقت: *قراءة*
الساعة (الآن، epoch، الأجزاء)، *تنسيقها* (أنماط مخصصة، ISO-8601، RFC 3339)،
*الحساب عليها* (جمع/طرح/فرق، مقارنات)، و*القياس* (مؤقتات عالية الدقة
مسماة، مدد مقروءة، نوم تحت الثانية). تستخدم `EPOCHSECONDS` و
`printf %(...)T` في Bash 5 عند توفرهما وتسقط إلى `date(1)`؛ والمؤقتات
تستخدم ساعات نانوثانية عبر طبقة compat.

```bash
ab::import time
```

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.9).** هذه الصفحة توثق واجهة
> `time` **الحقيقية** — كل الدوال الـ**30**، وكل مثال نُفِّذ قبل النشر. كانت
> الصفحة سلفًا توثق واجهة خيالية (`ab::time::to_iso8601`
> و`ab::time::from_iso8601` و`ab::time::human` و`ab::time::format_duration`
> و`ab::time::format_duration_ms` و`ab::time::sleep_until`
> و`ab::time::throttle` و`ab::time::is_expired` و`ab::time::is_between`
> و`ab::time::is_weekday` و`ab::time::is_weekend` و`ab::time::days_in_month`
> و`ab::time::day_of_week` و`ab::time::convert` و`ab::time::to_rfc2822`
> و`ab::time::elapsed`) — لا واحدة منها موجودة. الأسماء الحقيقية هي
> `iso8601` و`parse` و`duration_human` و`sleep` و`sleep_ms` و`weekday` وهكذا؛
> والخنق (throttle) في [`task`](task.md)/[`retry`](retry.md). انظر
> [تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** الطابعة ← التقط بـ `x="$(...)"`. المؤقتات
> **مسماة** وفي الذاكرة: `timer_start` يختم طابعًا نانويًا تحت اسم،
> `timer_stop` يطبع المضيّ بالمللي ثانية ويمحو الطابع، `timer_elapsed`
> يطبع دون إمحاء. مخرجات المؤقتات أدناه تقريبية (تقيس نومًا حقيقيًا).

---

## الوقت الحالي

### `ab::time::now`

يطبع `YYYY-MM-DD HH:MM:SS` بالتوقيت المحلي.

```bash
echo "$(ab::time::now)"   # ← 2026-12-13 19:06:26 (تشغيلة المثال)
```

### `ab::time::epoch`

يطبع ثواني يونكس (عدد صحيح).

```bash
echo "$(ab::time::epoch)"   # ← 1797188786 (تشغيلة المثال)
```

### `ab::time::now_ms` / `ab::time::now_ns`

يطبع المللي/النانو ثانية عالية الدقة — لقياس مسارات الكود.

```bash
echo "$(ab::time::now_ms)"   # ← 1797188786184 (تشغيلة المثال)
echo "$(ab::time::now_ns)"   # ← 1797189019033016000 (تشغيلة المثال)
```

---

## أجزاء التاريخ

### `ab::time::date` / `year` / `month` / `day` / `hour` / `minute` / `second` / `weekday`

طابعة لكل جزء؛ الأجزاء الرقمية بحشو صفر لخانتين؛ `weekday` يطبع اسم اليوم.

```bash
echo "$(ab::time::date)"     # ← 2026-12-13
echo "$(ab::time::year)"     # ← 2026
echo "$(ab::time::month)"    # ← 12
echo "$(ab::time::day)"      # ← 13
echo "$(ab::time::hour)"     # ← 19
echo "$(ab::time::minute)"   # ← 06
echo "$(ab::time::second)"   # ← 26
echo "$(ab::time::weekday)"  # ← Sunday
```

### `ab::time::utc` / `ab::time::local` / `ab::time::timezone`

طابع UTC، وطابع محلي مع اسم المنطقة، واسم المنطقة وحده.

```bash
echo "$(ab::time::utc)"       # ← 2026-12-13 19:06:26
echo "$(ab::time::local)"     # ← 2026-12-13 19:06:26 UTC
echo "$(ab::time::timezone)"  # ← UTC
```

---

## التنسيق

### `ab::time::format [FMT] [EPOCH]`

ينسّق الآن (أو epoch المحدد) بنمط `strftime` (الافتراضي
`%Y-%m-%d %H:%M:%S`). يعمل على GNU وBSD من `date`.

```bash
echo "$(ab::time::format '%d/%m/%Y')"                 # ← 13/12/2026
echo "$(ab::time::format '%Y-%m-%d %H:%M' 1797188786)" # ← 2026-12-13 19:06
```

### `ab::time::iso8601 [EPOCH]`

يطبع ISO-8601 ‏UTC ‏(`YYYY-MM-DDTHH:MM:SSZ`) للآن أو للـ epoch المحدد.

```bash
echo "$(ab::time::iso8601)"             # ← 2026-12-13T19:06:26Z
echo "$(ab::time::iso8601 1700000000)"  # ← 2023-11-14T22:13:20Z
```

### `ab::time::rfc3339`

يطبع RFC 3339 ‏UTC مع الإزاحة الصريحة (`+00:00`).

```bash
echo "$(ab::time::rfc3339)"   # ← 2026-12-13T19:06:26+00:00
```

---

## الحساب

### `ab::time::add EPOCH AMOUNT [UNIT]` / `ab::time::sub EPOCH AMOUNT [UNIT]`

يزيح epoch بمقدار AMOUNT. الوحدة UNIT (الافتراضي `seconds`) تقبل البادئات:
`second*` و`minute*` و`hour*` و`day*` و`week*` و`month*` (30 يومًا)
و`year*` (365 يومًا) — الشهر/السنة تقريب بطول ثابت، بلا وعي تقويمي.

```bash
e="$(ab::time::epoch)"
e2="$(ab::time::add "$e" 90 minutes)"
echo "$e2"                                     # ← 1797194186 (تشغيلة المثال)
echo "$(ab::time::sub "$e2" 1 day)"            # ← 1797107786 (تشغيلة المثال)
```

### `ab::time::diff FROM TO [UNIT]`

يطبع `TO − FROM` بالوحدة المحددة: `seconds` (الافتراضي) | `minutes` |
`hours` | `days`.

```bash
e="$(ab::time::epoch)"; e2="$(ab::time::add "$e" 90 minutes)"
echo "$(ab::time::diff "$e" "$e2")"             # ← 5400
echo "$(ab::time::diff "$e" "$e2" minutes)"     # ← 90
```

### `ab::time::is_before A B` / `ab::time::is_after A B`

محمولات على epoch‏ اثنين.

```bash
e="$(ab::time::epoch)"; e2="$(ab::time::add "$e" 90 minutes)"
ab::time::is_before "$e" "$e2" && echo yes || echo no   # ← yes
ab::time::is_after  "$e" "$e2" && echo yes || echo no   # ← no
```

### `ab::time::parse DATE_STRING`

يحوّل سلسلة تاريخ إلى ثواني epoch ‏(GNU ‏`date -d`، ثم بديل BSD، ثم بديل
`python3` للـ ISO).

```bash
echo "$(ab::time::parse '2026-12-14T10:00:00')"   # ← 1797242400
```

---

## النوم

### `ab::time::sleep SECONDS` / `ab::time::sleep_ms MILLISECONDS`

نوم عادي ونوم بدقة مللي ثانية (‏awk يحول ms إلى كسر ثوانٍ).

```bash
ab::time::sleep 1        # ثانية واحدة
ab::time::sleep_ms 50    # خمسون مللي ثانية — مُتحقق
```

---

## المؤقتات المسماة

### `ab::time::timer_start [NAME]`

يسجل طابعًا نانويًا تحت NAME (الافتراضي `default`).

### `ab::time::timer_stop [NAME]`

يطبع المضيّ **بالمللي ثانية** منذ `timer_start NAME` ويمحو الطابع. يطبع `0`
عندما لا يوجد طابع (ولا يُجهض تحت `set -e`).

### `ab::time::timer_elapsed [NAME]`

مثل `timer_stop` لكن **يُبقي** الطابع — آمن للاستقصاء أثناء استمرار العمل.

```bash
ab::time::timer_start build
sleep 0.15
echo "$(ab::time::timer_stop build)"    # ← 154  (‏≈150 ms + حمل)

ab::time::timer_start api
sleep 0.05
echo "$(ab::time::timer_elapsed api)"   # ← 53
ab::time::timer_stop api >/dev/null     # امحُ الطابع
```

---

## المدد المقروءة

### `ab::time::duration_human SECONDS`

يعرض الثواني بصيغة `Nd Nh Nm Ns` متخطيًا وحدات الصفر.

```bash
echo "$(ab::time::duration_human 90061)"   # ← 1d 1h 1m 1s
echo "$(ab::time::duration_human 125)"     # ← 2m 5s
```

اقرنه بمؤقت لتقارير مقروءة:

```bash
ab::time::timer_start job
do_work   # دالتك أنت
ms="$(ab::time::timer_stop job)"
echo "job took $(ab::time::duration_human $((ms / 1000)))"
```

---

## جرد الدوال (كل الدوال الـ30)

| الدالة | النوع | الغرض |
| --- | --- | --- |
| `ab::time::now` | طابعة | محلي `YYYY-MM-DD HH:MM:SS` |
| `ab::time::now_ms` | طابعة | epoch بالمللي |
| `ab::time::now_ns` | طابعة | epoch بالنانو |
| `ab::time::epoch` | طابعة | ثواني epoch |
| `ab::time::date` | طابعة | `YYYY-MM-DD` |
| `ab::time::year` | طابعة | `YYYY` |
| `ab::time::month` | طابعة | `MM` |
| `ab::time::day` | طابعة | `DD` |
| `ab::time::hour` | طابعة | `HH` |
| `ab::time::minute` | طابعة | `MM` |
| `ab::time::second` | طابعة | `SS` |
| `ab::time::weekday` | طابعة | اسم اليوم |
| `ab::time::utc` | طابعة | طابع UTC |
| `ab::time::local` | طابعة | طابع محلي + منطقة |
| `ab::time::timezone` | طابعة | اسم المنطقة |
| `ab::time::format` | طابعة | strftime مع epoch اختياري |
| `ab::time::iso8601` | طابعة | ISO-8601 ‏UTC |
| `ab::time::rfc3339` | طابعة | RFC 3339 ‏UTC |
| `ab::time::add` | طابعة | epoch + مقدار |
| `ab::time::sub` | طابعة | epoch − مقدار |
| `ab::time::diff` | طابعة | TO−FROM بالوحدة |
| `ab::time::is_before` | محمولة | A < B |
| `ab::time::is_after` | محمولة | A > B |
| `ab::time::parse` | طابعة | سلسلة ← epoch |
| `ab::time::sleep` | فعل | نوم بالثواني |
| `ab::time::sleep_ms` | فعل | نوم بالمللي |
| `ab::time::timer_start` | فعل | بدء مؤقت مسمى |
| `ab::time::timer_stop` | طابعة | المضيّ ms ويمحو |
| `ab::time::timer_elapsed` | طابعة | المضيّ ms ويُبقي |
| `ab::time::duration_human` | طابعة | مدة مقروءة |

---

## وحدات ذات صلة

- [`bench`](bench.md) — قياس إحصائي مبني على المؤقتات.
- [`validate`](validate.md) — فحوص الشكل `is_date`/`is_time`.
- [`task`](task.md) — تشغيل العمل في الخلفية وقياسه/انتظاره.
- [`retry`](retry.md) — إعادات محدودة بتأخيرات بين المحاولات.
