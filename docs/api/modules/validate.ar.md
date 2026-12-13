# validate — التحقق من المدخلات

**[English](validate.md) | العربية**

تمنحك وحدة `validate` عدّة 34 مُحقِّقًا مُصنّفًا قابلًا للتركيب للتحقق من
مدخلات المستخدم وقيم الإعدادات ووسائط سطر الأوامر. كل المُحقِّقات
**محمولات خالصة**: ترجع 0 (نجاح) أو 1 (فشل) ولا تطبع أبدًا، فتتركب طبيعيًا
مع `if` و`&&` و`||`. وفوق المحمولات ثلاثة مركّبات — `all` و`any` و`assert`
(الذي يرمي خطأ مُصنّفًا عند الفشل). كل شيء regex خالص في الشل: صفر أدوات
خارجية.

```bash
ab::import validate
```

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.9).** هذه الصفحة توثق واجهة
> `validate` **الحقيقية** — كل الدوال الـ**35**، وكل مثال نُفِّذ قبل النشر.
> كانت الصفحة سلفًا توثق واجهة سلسلة-بنّاءة خيالية (`ab::validate::begin`
> و`ab::validate::field` و`ab::validate::errors` و`ab::validate::ok`
> و`ab::validate::none` و`ab::validate::email` و`ab::validate::url`…)
> غير موجودة — الأسماء الحقيقية هي `is_email` و`is_url` وهكذا، ولا يوجد
> كائن بنّاء: تنادي دوال عادية. انظر [تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** المحمولات: `if ab::validate::is_email "$x";
> then …; fi`. المركّبات تأخذ *أسماء مُحقِّقات* (بالبادئة
> `ab::validate::`) كوسائط. `assert` يُجهض بخطأ مُصنّف ما لم تلتقطه — انظر
> قسمه.

---

## مُحقِّقات الصيغ

### `ab::validate::is_email STRING`

فحص بريد بأسلوب RFC (local@domain.tld، امتداد ≥ حرفين).

```bash
ab::validate::is_email 'user@example.com' && echo ok || echo bad   # ← ok
ab::validate::is_email 'not-an-email'     && echo ok || echo bad   # ← bad
```

### `ab::validate::is_url STRING`

يطابق روابط `http` و`https` و`ftp` بكل محارف الروابط المسموحة.

```bash
ab::validate::is_url 'https://github.com/Alqudimi/AstraBash' && echo ok || echo bad  # ← ok
ab::validate::is_url 'ftp://files.example.org/pub'           && echo ok || echo bad  # ← ok
ab::validate::is_url 'github.com/Alqudimi'                   && echo ok || echo bad  # ← bad (بلا scheme)
```

### `ab::validate::is_ipv4 STRING`

رباعية منقوطة وكل بايت ≤ 255.

```bash
ab::validate::is_ipv4 '192.168.1.10' && echo ok || echo bad   # ← ok
ab::validate::is_ipv4 '999.1.1.1'    && echo ok || echo bad   # ← bad
```

### `ab::validate::is_ipv6 STRING`

يقبل الصيغة الكاملة (8 مجموعات) والمضغوطة (`::`).

```bash
ab::validate::is_ipv6 '::1'    && echo ok || echo bad   # ← ok
ab::validate::is_ipv6 'nope'   && echo ok || echo bad   # ← bad
```

### `ab::validate::is_cidr STRING`

ترميز CIDR لـ IPv4 — جزء IPv4 صحيح مع بادئة `/0`–`/32`.

```bash
ab::validate::is_cidr '10.0.0.0/8'   && echo ok || echo bad   # ← ok
ab::validate::is_cidr '10.0.0.0/33'  && echo ok || echo bad   # ← bad
```

### `ab::validate::is_port STRING`

منفذ TCP/UDP صحيح: عدد صحيح 1–65535.

```bash
ab::validate::is_port '8080'  && echo ok || echo bad   # ← ok
ab::validate::is_port '70000' && echo ok || echo bad   # ← bad
```

### `ab::validate::is_hostname STRING`

اسم مضيف RFC 1123 (كل ملصق ≤ 63 حرفًا، الكل ≤ 253).

```bash
ab::validate::is_hostname 'api.example.com' && echo ok || echo bad   # ← ok
```

### `ab::validate::is_date STRING [FORMAT]`

فحص صيغة تاريخ — `iso` (الافتراضي): `YYYY-MM-DD`؛ `us`: `MM/DD/YYYY`؛
`eu`: `DD.MM.YYYY`.

```bash
ab::validate::is_date '2026-12-14'          && echo ok || echo bad   # ← ok
ab::validate::is_date '12/14/2026' us       && echo ok || echo bad   # ← ok
ab::validate::is_date '14.12.2026' eu       && echo ok || echo bad   # ← ok
```

### `ab::validate::is_time STRING`

ساعة 24: `HH:MM` أو `HH:MM:SS`.

```bash
ab::validate::is_time '23:59' && echo ok || echo bad   # ← ok
ab::validate::is_time '24:00' && echo ok || echo bad   # ← bad
```

---

## مُحقِّقات الأنواع

### `ab::validate::is_integer STRING`

عدد صحيح عشري، سالب اختياريًا.

```bash
ab::validate::is_integer '-42' && echo ok || echo bad   # ← ok
ab::validate::is_integer '4.5' && echo ok || echo bad   # ← bad
```

### `ab::validate::is_positive_integer STRING`

عدد صحيح ≥ 1 (بلا إشارة وبلا صفر).

```bash
ab::validate::is_positive_integer '7'  && echo ok || echo bad   # ← ok
ab::validate::is_positive_integer '0'  && echo ok || echo bad   # ← bad
```

### `ab::validate::is_float STRING`

صحيح أو عشري، مع إشارة اختيارية وترميز علمي (`1e5`).

```bash
ab::validate::is_float '3.14'  && echo ok || echo bad   # ← ok
ab::validate::is_float '2e-3'  && echo ok || echo bad   # ← ok
```

### `ab::validate::is_numeric STRING`

صحيح **أو** عشري (غلاف رقيق فوق الاثنين).

```bash
ab::validate::is_numeric '2.5' && echo ok || echo bad   # ← ok
ab::validate::is_numeric 'abc' && echo ok || echo bad   # ← bad
```

### `ab::validate::is_alpha STRING` / `ab::validate::is_alphanumeric STRING`

حروف فقط / حروف وأرقام فقط.

```bash
ab::validate::is_alpha        'abcXyz' && echo ok || echo bad   # ← ok
ab::validate::is_alphanumeric 'abc123' && echo ok || echo bad   # ← ok
```

### `ab::validate::is_hex STRING`

أرقام ست عشرية، مع أو بلا بادئة `0x`.

```bash
ab::validate::is_hex '0xFF'      && echo ok || echo bad   # ← ok
ab::validate::is_hex 'deadbeef'  && echo ok || echo bad   # ← ok
```

### `ab::validate::is_base64 STRING`

أبجدية Base64 مع حشوة `=` صحيحة (الطول من مضاعفات 4).

```bash
ab::validate::is_base64 'aGVsbG8='     && echo ok || echo bad   # ← ok
ab::validate::is_base64 'not base64!!' && echo ok || echo bad   # ← bad
```

### `ab::validate::is_uuid STRING`

شكل UUID إصدارات 1–5 (8-4-4-4-12 سداسي عشري، تتجاهل الحالة). اقرنها مع
[`ab::crypto::uuid`](crypto.md) لتوليد واحد:

```bash
u="$(ab::crypto::uuid)"   # ← 6fb09df7-ed41-4a66-916e-b734fed9b2ee
ab::validate::is_uuid "$u" && echo ok || echo bad               # ← ok
ab::validate::is_uuid '123e4567-e89b-12d3-a456-426614174000' && echo ok || echo bad  # ← ok
```

### `ab::validate::is_semver STRING`

نسخة دلالية، بادئة `v` اختيارية، مع إصدار تمهيدي وبيانات بناء اختيارية.

```bash
ab::validate::is_semver '2.3.9'         && echo ok || echo bad   # ← ok
ab::validate::is_semver 'v1.0.0-beta.1' && echo ok || echo bad   # ← ok
```

### `ab::validate::is_slug STRING`

slug آمن للروابط/أسماء الملفات: أبجد صغير وأرقام وشرطات، بلا شرطة بداية/نهاية.

```bash
ab::validate::is_slug 'bash-framework'  && echo ok || echo bad   # ← ok
ab::validate::is_slug '-bad-slug-'      && echo ok || echo bad   # ← bad
```

---

## حراسات الطول والمحتوى

### `ab::validate::not_empty STRING`

صحيحة عندما تكون STRING غير فارغة.

```bash
ab::validate::not_empty 'x'  && echo ok || echo bad   # ← ok
ab::validate::not_empty ''   && echo ok || echo bad   # ← bad
```

### `ab::validate::min_len STRING MIN` / `ab::validate::max_len STRING MAX` / `ab::validate::exact_len STRING LEN`

حراسات عدد المحارف.

```bash
ab::validate::min_len   'hello' 3  && echo ok || echo bad   # ← ok
ab::validate::max_len   'hello' 10 && echo ok || echo bad   # ← ok
ab::validate::exact_len 'hello' 5  && echo ok || echo bad   # ← ok
```

### `ab::validate::matches STRING REGEX` / `ab::validate::not_matches STRING REGEX`

يجري regex من نوع ERE على STRING (مرر الـ regex بلا اقتباس ليظل تعبيرًا —
اقتبس السلسلة فقط).

```bash
ab::validate::matches    'abc123' '^[a-z]+[0-9]+$' && echo ok || echo bad   # ← ok
ab::validate::not_matches 'abc'    '^[0-9]+$'      && echo ok || echo bad   # ← ok
```

### `ab::validate::one_of STRING VALUE...` / `ab::validate::not_one_of STRING VALUE...`

فحص العضوية في قائمة صريحة.

```bash
ab::validate::one_of     'prod' dev staging prod && echo ok || echo bad   # ← ok
ab::validate::not_one_of 'qa'   dev staging prod && echo ok || echo bad   # ← ok
```

### `ab::validate::in_range NUMBER MIN MAX`

فحص مدى رقمي (صحيح وعشري، شامل) عبر `awk`.

```bash
ab::validate::in_range '50'  1 100 && echo ok || echo bad   # ← ok
ab::validate::in_range '150' 1 100 && echo ok || echo bad   # ← bad
```

---

## مُحقِّقات نظام الملفات

### `ab::validate::is_file` / `ab::validate::is_dir` / `ab::validate::is_executable`

أغلفة مقروءة رقيقة فوق `-f` و`-d` و`-x`.

```bash
ab::validate::is_file        '/etc/hostname' && echo ok || echo bad   # ← ok
ab::validate::is_dir         '/etc'          && echo ok || echo bad   # ← ok
ab::validate::is_executable  '/bin/ls'       && echo ok || echo bad   # ← ok
```

---

## المركّبات

### `ab::validate::all VALUE VALIDATOR...`

ينجح فقط عندما يجتاز **كل** المُحقِّقات. مرر *أسماء* المُحقِّقات (بلا
بادئة)؛ كل منها يستلم VALUE. المُحقِّقات التي تحتاج وسائط إضافية لا تصلح
هنا.

```bash
ab::validate::all 'abc123' is_alphanumeric not_empty && echo ok || echo bad   # ← ok
ab::validate::all 'abc123' is_alpha not_empty        && echo ok || echo bad   # ← bad (is_alpha ترفض الأرقام)
```

### `ab::validate::any VALUE VALIDATOR...`

ينجح عندما يجتاز **واحد على الأقل**.

```bash
ab::validate::any 'xyz' is_alpha is_numeric is_alphanumeric && echo ok || echo bad   # ← ok
```

### `ab::validate::assert VALUE VALIDATOR [ARGS...] [--msg MESSAGE]`

يجري مُحقِّقًا واحدًا و**يرمي خطأ مُصنّفًا** عند الفشل: رمز الخطأ
`ERR_INVALID_ARGS`، رسالة على stderr، وإرجاع 1. استخدمه عند حدود الإدخال —
الفشل صاخب بعكس المحمولات الصامتة. الخطأ قابل للالتقاط عبر طبقة إضافات
الأخطاء في الإطار.

```bash
ab::validate::assert 'user@example.com' is_email   # يمر بصمت، rc 0
ab::validate::assert 'not-an-email' is_email --msg 'Signup email is invalid'
# stderr ← [ERROR] ERR_INVALID_ARGS: Signup email is invalid
# rc     ← 1
```

حد إدخال نموذجي:

```bash
#!/usr/bin/env bash
source astrabash.sh
ab::import validate

port="${1:-}"
if ! ab::validate::is_port "$port"; then
  ab::validate::assert "$port" is_port --msg "Invalid port: '$port'"
fi
echo "connecting to port $port …"
```

---

## جرد الدوال (كل الدوال الـ35)

| الدالة | النوع | تفحص |
| --- | --- | --- |
| `ab::validate::is_email` | محمولة | شكل بريد |
| `ab::validate::is_url` | محمولة | رابط http/https/ftp |
| `ab::validate::is_ipv4` | محمولة | رباعية ≤ 255 |
| `ab::validate::is_ipv6` | محمولة | IPv6 كامل/مضغوط |
| `ab::validate::is_cidr` | محمولة | CIDR ‏/0–/32 |
| `ab::validate::is_port` | محمولة | 1–65535 |
| `ab::validate::is_hostname` | محمولة | RFC 1123 |
| `ab::validate::is_date` | محمولة | صيغ iso/us/eu |
| `ab::validate::is_time` | محمولة | HH:MM(:SS) بـ24 |
| `ab::validate::is_integer` | محمولة | صحيح مؤشر |
| `ab::validate::is_positive_integer` | محمولة | صحيح ≥ 1 |
| `ab::validate::is_float` | محمولة | صحيح/عشري/علمي |
| `ab::validate::is_numeric` | محمولة | صحيح أو عشري |
| `ab::validate::is_alpha` | محمولة | حروف فقط |
| `ab::validate::is_alphanumeric` | محمولة | حروف+أرقام |
| `ab::validate::is_hex` | محمولة | أرقام سداسية |
| `ab::validate::is_base64` | محمولة | base64 + حشوة |
| `ab::validate::is_uuid` | محمولة | شكل UUID |
| `ab::validate::is_semver` | محمولة | semver |
| `ab::validate::is_slug` | محمولة | شكل slug |
| `ab::validate::not_empty` | محمولة | غير فارغ |
| `ab::validate::min_len` | محمولة | الطول ≥ MIN |
| `ab::validate::max_len` | محمولة | الطول ≤ MAX |
| `ab::validate::exact_len` | محمولة | الطول = LEN |
| `ab::validate::matches` | محمولة | مطابقة ERE |
| `ab::validate::not_matches` | محمولة | لا مطابقة ERE |
| `ab::validate::one_of` | محمولة | في القائمة |
| `ab::validate::not_one_of` | محمولة | خارج القائمة |
| `ab::validate::in_range` | محمولة | MIN ≤ n ≤ MAX |
| `ab::validate::is_file` | محمولة | `-f` |
| `ab::validate::is_dir` | محمولة | `-d` |
| `ab::validate::is_executable` | محمولة | `-x` |
| `ab::validate::all` | مركّب | الكل يمر |
| `ab::validate::any` | مركّب | واحد يمر |
| `ab::validate::assert` | مركّب | يرمي عند الفشل |

---

## وحدات ذات صلة

- [`crypto`](crypto.md) — ولّد الـ UUID/المفاتيح التي تتحقق منها هنا.
- [`cli`](cli.md) — حلّل وسائط CLI ثم تحقق من كل واحدة بهذه الوحدة.
- [`json`](json.md) — تحقق من مستندات JSON ‏(`ab::json::validate`).
- [`error`](../../reference/error-codes.md) — كيف تظهر الأخطاء المرمية (`assert`) وكيف تلتقطها.
