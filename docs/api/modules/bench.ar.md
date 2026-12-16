# bench — القياس الدقيق للأداء

**[English](bench.md) | العربية**

وحدة `bench` تقيس مدة تنفيذ الأوامر والدوال: توقيت أحادي بالمللي ثانية أو
النانو ثانية، وإحصاءات متعددة الدورات (min/max/avg/stddev)، ومقارنة A/B،
ودورات إحماء، وثنائي baseline/assert كبوابة انحدار للأداء. كل شيء بأعداد
صحيحة بالمللي ثانية — بلا مُحلل خارجي، ولا `bc`، ولا `python`.

```bash
ab::import bench
```

> **ملاحظة الدقة (2026-12-17، AstraBash 2.3.22).** هذه الصفحة توثق واجهة
> `bench` **الحقيقية** — كل الدوال الـ**9** المصدَّرة، وكل مثال نُفِّذ قبل
> النشر (`scripts/verify_bench_cli_docs.sh`). كانت النسخة السابقة من هذه
> الصفحة توثق واجهة خيالية (`ab::bench::boot_modes` و`ab::bench::compare_all`
> و`ab::bench::export` و`ab::bench::get_stat` و`ab::bench::run_bash`
> و`ab::bench::start_timer` و`ab::bench::stop_timer` و`ab::bench::time`
> و`ab::bench::time_block`) — لا واحدة منها موجودة. انظر قسم
> [«ما لا وجود له»](#ما-لا-وجود-له)
> و[تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة — عقد البلع.** الدوال `time_ms` و`time_ns` و`run`
> و`report` و`warmup` و`baseline` و`assert_faster` تنفّذ أمررك بـ**إهمال
> stdout وstderr** و**تجاهل كود الخروج** (`|| true`). وهي تعيد 0 دائمًا
> هي نفسها (الاستثناءان: `stats` بلا قيم تعيد 1، و`assert_faster` تعيد 1
> عند الانحدار أو غياب الأساس). إن احتجت مخرَج الأمر نفسه فشغّله بنفسك
> وقِته بـ`time_ms bash -c '…'` — ما تنتجه هذه الدوال هو التوقيت، لا
> الحمولة.

---

## بداية سريعة

سكربت كامل قابل للنسخ والتشغيل:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # عدّل المسار إلى نسختك
ab::import bench

work() {
  local total=0
  local i
  for ((i = 0; i < 2000; i++)); do
    total=$((total + i))
  done
}

# 1. قِت أمرًا واحدًا (يطبع المللي ثانية فقط، لا شيء غيره)
ms="$(ab::bench::time_ms work)"
echo "work took ${ms}ms"

# 2. إحصاءات على 5 دورات
ab::bench::run "work" 5 work
# [bench] work  iters=5  min=4ms  max=9ms  avg=5ms  total=27ms

# 3. تقرير لكل دورة
ab::bench::report "work" 3 work
# [bench] Running: work  (3 iterations)
#   run   1: 5ms
#   run   2: 5ms
#   run   3: 4ms
# [bench::stats] work  n=3  min=4ms  max=5ms  avg=4ms  stddev=~0ms

# 4. بوابة الانحدار: إعادة الكتابة المُحسَّنة يجب أن تبقى تحت زمن الكود القديم
old_impl() { sleep 0.05; }                 # النسخة السابقة، محفوظة للمرجعية
new_impl() { true; }                       # النسخة المُحسَّنة
ab::bench::baseline "old-impl" old_impl    # على stderr: [bench::baseline] old-impl = 52ms
ab::bench::assert_faster "old-impl" new_impl
# [bench::assert_faster] PASS: old-impl took 0ms <= baseline 52ms
```

---

## الواجهة الأساسية

### التوقيت الأحادي — `ab::bench::time_ms` / `ab::bench::time_ns`

| الدالة | التوقيع | تطبع |
|---|---|---|
| `ab::bench::time_ms` | `CMD [ARGS…]` | المدة **بالمللي ثانية** (عدد صحيح) |
| `ab::bench::time_ns` | `CMD [ARGS…]` | المدة **بالنانو ثانية** (عدد صحيح) |

كلتاهما تُهْضَم مخرَج الأمر وكود خروجه؛ وكلتاهما تستخدم `EPOCHREALTIME`
داخليًا على bash ≥ 5 (دقة دون الملي ثانية) وتسقط إلى `date +%s%N` في غيره.

```bash
ms="$(ab::bench::time_ms sleep 0.05)"      # → مثلًا 52
ns="$(ab::bench::time_ns sleep 0.05)"      # → مثلًا 51706000
echo "elapsed = $(ab::bench::time_ms echo hi)ms"   # stdout الأمر ("hi") مُهْضوم
```

### إحصاءات عدة دورات — `ab::bench::run NAME ITERATIONS CMD [ARGS…]`

تشغّل الأمر `ITERATIONS` مرة وتطبع سطر ملخص واحدًا ملوّنًا:

```bash
ab::bench::run "sleeper" 3 sleep 0.01
# [bench] sleeper  iters=3  min=11ms  max=12ms  avg=11ms  total=35ms
```

الحقول: `min` / `max` / `avg` (المتوسط الصحيح) / `total`. السطر على
**stdout** وتنتهي الدالة بـrc 0 دائمًا. حالتان حدّيتان صادقتان:

- `ITERATIONS=0` يطبع القيمة الرمزية `min=999999999ms` (أصغر قيمة ما قبل
  الحلقة لم تُستبدل) مع `avg=0ms` — عامِلها كـ«لا بيانات» ولا تفسّر `min`.
- إخفاقات الأمر نفسه مُبلَعة (`|| true`)، فالأمر المكسور يُقاس «سريعًا»
  لا كخطأ.

### الإحماء — `ab::bench::warmup ITERATIONS CMD [ARGS…]`

تشغّل الأمر `ITERATIONS` مرة **بلا أي مخرَج** — لإحماء الكاش/البايت كود
قبل `run` المقاسة:

```bash
ab::bench::warmup 2 true && echo "warmed, rc 0"
```

### مقارنة A/B — `ab::bench::compare NAME_A CMD_A NAME_B CMD_B [ITERATIONS]`

تشغّل الأمرين `ITERATIONS` مرة (الافتراضي **10**) بالتناوب A ثم B في كل
دورة، ثم تطبع متوسطيهما ومن فاز:

```bash
fast_impl() { true; }
slow_impl() { sleep 0.02; }
ab::bench::compare "fast" fast_impl "slow" slow_impl 3
# [bench::compare]  iters=3
#   fast                   avg=0ms  total=2ms
#   slow                   avg=21ms  total=65ms
#   fast is faster by ~100%
```

التساوي يطبع `Both are equal` (بالأصفر). سطر الفائز يحسب
`(loser - winner) * 100 / loser` كنسبة صحيحة.

> **`CMD_A`/`CMD_B` يجب أن تكونا كلمة واحدة** — اسم دالة أو ملف تنفيذي.
> حلقة المقارنة تستدعي `ab::bench::time_ms "${cmd_a}"` والسلسلة كلها
> مقتبسة، لذا `ab::bench::compare a "echo hello" b "echo world"` تبحث عن
> أمر اسمه حرفيًا `echo hello`، لا تجده، وبسبب عقد البلع «تقيس» لا شيء
> بصمت عند ~0ms وتطبع `Both are equal`. لمقارنة تنفيذات تأخذ وسائط،
> لُفّ كل تنفيذ بدالة بلا وسائط كما في المثال أعلاه.

### إحصاءات قيم خام — `ab::bench::stats NAME VALUE…`

تحسب min/max/avg/**stddev** على قيم مللي ثانية صحيحة جمعتها سلفًا (هي
نفسها ما يستدعيه `report` داخليًا). **بلا قيم تعيد 1**:

```bash
ab::bench::stats "sample" 10 20 30
# [bench::stats] sample  n=3  min=10ms  max=30ms  avg=20ms  stddev=~8ms

ab::bench::stats "empty"; echo "rc=$?"    # → rc=1 (لا قيم)
```

`stddev` جذر تربيعي صحيح (طريقة نيوتن) للتباين الصحيح — دقيق بما يكفي
للبوابات، لا للتقارير العلمية.

### تقرير مُفصَّل لكل دورة — `ab::bench::report NAME ITERATIONS CMD [ARGS…]`

مثل `run` لكنه يطبع كل دورة وتذييل `stats`:

```bash
ab::bench::report "loop" 3 true
# [bench] Running: loop  (3 iterations)
#   run   1: 1ms
#   run   2: 1ms
#   run   3: 1ms
# [bench::stats] loop  n=3  min=1ms  max=1ms  avg=1ms  stddev=~0ms
```

### تسجيل الأساس — `ab::bench::baseline NAME CMD [ARGS…]`

تقيس الأمر مرة وتخزن المللي ثانية في خريطة الوحدة العامة
`_AB_BENCH_BASELINES[NAME]`. سطر التأكيد يذهب إلى **stderr** (يبقى
stdout نظيفًا):

```bash
ab::bench::baseline "myop" true
# على stderr: [bench::baseline] myop = 1ms
```

### بوابة الانحدار — `ab::bench::assert_faster NAME CMD [ARGS…]`

تقيس الأمر مرة وتقارنه بالأساس المخزّن:

| الحالة | المخرَج | rc |
|---|---|---|
| المدة ≤ الأساس | `[bench::assert_faster] PASS: NAME took Xms <= baseline Yms` (stdout) | 0 |
| المدة > الأساس | `FAIL: NAME took Xms > baseline Yms` (stderr) | 1 |
| لا أساس بهذا الاسم | `[bench::assert_faster] no baseline for NAME` (stderr) | 1 |

```bash
ab::bench::baseline "myop" true
ab::bench::assert_faster "myop" true          # PASS، rc 0

ab::bench::baseline "tight" true              # أساس سُجّل 0ms
(ab::bench::assert_faster "tight" "sleep0.05x") 2>/dev/null; echo "rc=$?"
# FAIL: tight took 1ms > baseline 0ms
# rc=1

ab::bench::assert_faster "never-registered" true 2>/dev/null; echo "rc=$?"
# [bench::assert_faster] no baseline for never-registered
# rc=1
```

> **التوقيت ساعة حائط ومُقرَّب صحيحًا.** أمر تافه يقيس 0–2ms، لذا أساس
> بقيمة `0ms` يجعل أي تشغيل لاحق «أبطأ» — اضبط الأساسات من عمل واقعي
> (مثل متوسطات `run`/`report`)، وعامل فروق 1–2ms كضجيج لا كانحدار.

---

## مثال كامل قابل للتشغيل — بوابة انحدار أداء

```bash
#!/usr/bin/env bash
# bench_gate.sh — أفشل CI إن صار أبطأ من أساسه
set -euo pipefail
source /path/to/astrabash.sh
ab::import bench

serialize() {                     # الدالة تحت الاختبار
  local out="" i
  for ((i = 1; i <= 300; i++)); do out+="${i},"; done
  printf '%s' "${out}" >/dev/null
}

# أحمِ ثم قِس بصدق، وسجّل الأساس من الحد الأقصى المقاس بهامش 2× —
# بوابة مبنية على لقطة باردة واحدة أو متوسط مجرد تتقلب حين يعلو التشغيل
# التالي فوق المتوسط.
ab::bench::warmup 3 serialize
summary="$(ab::bench::run "serialize" 10 serialize)"
max="${summary##*max=}"; max="${max%%ms*}"
_AB_BENCH_BASELINES["serialize"]="$((max * 2))"   # أساس صادق + هامش

# بوابة الانحدار: الحمولة نفسها يجب أن تبقى داخل الأساس.
if ab::bench::assert_faster "serialize" serialize; then
  echo "serialize is within baseline — gate passed"
else
  echo "serialize regressed — gate failed" >&2
  exit 1
fi
```

## مثال كامل قابل للتشغيل — مقارنة تنفيذين

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import bench

# تنفيذان لعدّ الكلمات. compare يطلب دوال بلا وسائط، لذا المدخل ثابت
# داخل كل دالة.
count_case() {
  local s="The Quick Brown Fox"
  [[ "${s}" == *"Fox"* ]] && echo "${s}"
}
count_glob() {
  local s="The Quick Brown Fox"
  [[ "${s}" == *F*x* ]] && echo "${s}"
}

ab::bench::warmup 5 count_case
ab::bench::warmup 5 count_glob
ab::bench::compare "case-match" count_case "glob-match" count_glob 50
```

---

## القواعد الذهبية

1. **`compare` تأخذ أوامر بكلمة واحدة.** أي شيء بوسائط يجب لُفّه بدالة
   أولًا — وإلا فالتشغيل فارغ بصمت (انظر عقد البلع).
2. **مخرَج الأمر الموقوت وكود خروجه مُهْضومان دائمًا.** إن كان نجاح الأمر
   شرطًا لمعنى القياس فتحقق منه على حدة (`ab::bench::time_ms` لا يمكنها
   إخبارك أن الأمر فشل).
3. **الأساس من هامش، لا من لقطة باردة واحدة.** تشغيل `baseline` أول مرة
   على أمر دون الملي ثانية يخزّن `0ms` ويفشل كل assert لاحق. قِس بـ
   `run`/`report` ثم عبّئ `_AB_BENCH_BASELINES[NAME]` من **الحد الأقصى
   المقاس × 2** (أو هامش آخر تستطيع الدفاع عنه) — المتوسط المجرد يتقلب
   حين يعلو التشغيل التالي فوق المتوسط.
4. **1–2ms ضجيج.** توقيت ساعة حائط صحيح على آلة محمّلة يتأرجح ±2ms؛
   ابوّب على حمولات ≥ 10ms أو شغّل عدة دورات وقارن المتوسطات بنفسك بـ
   `stats`.
5. **`stats` بلا قيم تعيد 1** — احمِها تحت `set -e` حين قد تكون قائمتك
   فارغة (`ab::bench::stats "x" "${vals[@]:-}" || true`).

---

## ما لا وجود له

هذه الأسماء تظهر في أمثلة قديمة ومقتطفات مولّدة من نماذج الذكاء
الاصطناعي. هي **ليست جزءًا من الإطار** — استدعاء أي منها يفشل. البديل
المُتحقَّق منه بين قوسين:

| الشبحية | الواقع |
|---|---|
| `ab::bench::time CMD…` | `ab::bench::time_ms CMD…` (انتبه إلى `_ms`) |
| `ab::bench::time_block LABEL` | لا مؤقت كتلة start/stop — خُذ `ab::bench::time_ms` قبل/بعد بنفسك |
| `ab::bench::start_timer NAME` / `ab::bench::stop_timer NAME` | لا مؤقتات مسمّاة — استخدم `baseline`/`assert_faster` أو `time_ms` مرتين |
| `ab::bench::run_bash NAME N SCRIPT` | لُفّ السكربت: `ab::bench::run NAME N bash -c 'SCRIPT'` |
| `ab::bench::compare_all ITERATIONS FN…` | استدعِ `ab::bench::compare` ثنائيًا ثنائيًا |
| `ab::bench::get_stat NAME STAT` | حلّل سطر `run`/`stats` بنفسك (`avg="${line##*avg=}"`) |
| `ab::bench::export NAME FILE [FORMAT]` | لا تصدير — حُج إطار الطباعة إلى ملف |
| `ab::bench::boot_modes` | لا قياس كهذا — انظر [for-ai-models.md](../../for-ai-models.md) لأنماط الإقلاع الخمسة |

انظر [تقرير تدقيق الدقة](../accuracy-audit.md) للمنهجية.

---

## انظر أيضًا

- [وحدة time](time.md) — الطوابع الزمنية والنوم وتنسيق المدد
- [وحدة math](math.md) — الحساب خلف الإحصاءات
- [وحدة assert](assert.md) — إطار التأكيدات الذي تقترن به هذه الوحدة في بوابات CI
- [دليل الأداء](../../performance/index.md) — قياس إقلاع الإطار نفسه
