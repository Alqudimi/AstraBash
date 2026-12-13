# sys — معلومات النظام

**[English](sys.md) | العربية**

توفر وحدة `sys` الإجابة على سؤال *على أي جهاز وفي أي بيئة أنا أعمل؟* — نظام
التشغيل، النواة، المعالج، الذاكرة، القرص، مدة التشغيل، الأحمال، المستخدم
الحالي، واستعلامات مدير الخدمات. كل قيمة تُقرأ مباشرة من نظام التشغيل
(`/proc` و`uname` و`df` و`id`…) وتُطبع على stdout، فتلتقطها بالصيغة
`var="$(ab::sys::…)"`.

```bash
ab::import sys
```

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.9).** هذه الصفحة توثق واجهة
> `sys` **الحقيقية** — كل الدوال المصدّرة الـ**32**. كل مثال أدناه نُفِّذ قبل
> النشر والتُقطت مخرجاته حرفيًا (القيم تختلف حسب الجهاز؛ الشكل لا يختلف).
> كانت هذه الصفحة سلفًا توثق واجهة خيالية (`ab::sys::pid` و`ab::sys::ppid`
> و`ab::sys::kill`…) غير موجودة إطلاقًا في الإطار — أدوات العمليات الحقيقية
> في [`proc`](proc.md) و[`task`](task.md)؛ انظر [تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** الدوال الطابعة تكتب نتيجتها على stdout — التقطها
> بـ `x="$(ab::sys::os)"`. الدوال المحمولة (predicates) ترجع 0 (صحيح) أو 1
> (خطأ) ولا تطبع أبدًا — استخدمها داخل `if`/`&&`/`||`. القيم المخبأة (موسومة
> بـ *مخبأة*) تُحسب مرة واحدة لكل shell ثم يُعاد استخدامها.

---

## نظام التشغيل

### `ab::sys::os`

يطبع معرّف النظام: `linux` | `macos` | `windows` | `freebsd` | `unknown`. *مخبأة.*

```bash
os="$(ab::sys::os)"
echo "os=$os"            # ← os=linux
```

### `ab::sys::os_family`

يطوي النظام إلى عائلة: `unix` (لأنظمة linux/macos/freebsd) | `windows` | `unknown`.

```bash
echo "family=$(ab::sys::os_family)"   # ← family=unix
```

### `ab::sys::os_version`

يطبع نسخة النظام المقروءة (من `PRETTY_NAME` في `/etc/os-release`، أو
`sw_vers` على macOS، أو `uname -r` كملاذ أخير).

```bash
echo "$(ab::sys::os_version)"   # ← Debian GNU/Linux 13 (trixie)
```

### `ab::sys::arch`

يطبع معمارية الجهاز (`uname -m`).

```bash
echo "$(ab::sys::arch)"   # ← x86_64
```

### `ab::sys::hostname`

يطبع اسم المضيف، أو الحرفي `unknown` إن تعذّر تحديده.

```bash
host="$(ab::sys::hostname)"   # ← مثلاً c-6b1eeb30-1463cd94-31b6394fffcf
```

### `ab::sys::kernel`

يطبع إصدار النواة (`uname -r`).

```bash
echo "$(ab::sys::kernel)"   # ← 5.10.134-013.15.kangaroo.al8.x86_64
```

---

## المعالج والذاكرة

### `ab::sys::cpu_count`

يطبع عدد أنوية المعالج. *مخبأة (300 ثانية).*

```bash
echo "$(ab::sys::cpu_count)"   # ← 2
```

### `ab::sys::cpu_model`

يطبع سلسلة طراز المعالج (قد تكون فارغة على منصات غير مألوفة).

```bash
echo "$(ab::sys::cpu_model)"   # ← Intel(R) Xeon(R) Processor
```

### `ab::sys::memory_total`

يطبع إجمالي الذاكرة العشوائية **بالبايت** (عدد صحيح).

```bash
echo "$(ab::sys::memory_total)"   # ← 4237889536
```

### `ab::sys::memory_free`

يطبع الذاكرة **المتاحة** بالبايت (على Linux: `MemAvailable`).

```bash
echo "$(ab::sys::memory_free)"   # ← 3738718208
```

### `ab::sys::memory_used_pct`

يطبع نسبة استخدام الذاكرة بخانة عشرية واحدة (مثل `11.8`). يطبع `0` عند
كون الإجمالي صفرًا.

```bash
echo "$(ab::sys::memory_used_pct)"   # ← 11.8
```

---

## القرص

### `ab::sys::disk_total [PATH]`

يطبع الحجم الكلي للملف النظام الحاوي للمسار PATH (الافتراضي `/`) **بالبايت**.

```bash
echo "$(ab::sys::disk_total /)"     # ← 10531131392
echo "$(ab::sys::disk_total /home)" # ← حجم ملف /home النظامي
```

### `ab::sys::disk_free [PATH]`

يطبع المساحة الحرة **بالبايت** للملف النظامي الحاوي للمسار.

```bash
echo "$(ab::sys::disk_free /)"   # ← 8561799168
```

### `ab::sys::disk_used_pct [PATH]`

يطبع نسبة الاستخدام (عدد صحيح بلا علامة `%`) للمسار.

```bash
echo "$(ab::sys::disk_used_pct /)"   # ← 15
```

> استخدم [`ab::fmt::bytes`](fmt.md) لعرض هذه الأعداد البايتية بصيغة مقروءة:
> `ab::fmt::bytes "$(ab::sys::disk_free /)"`.

---

## التشغيل والأحمال

### `ab::sys::uptime`

يطبع مدة التشغيل بصيغة `Nd Nh Nm` (أيام، ساعات، دقائق).

```bash
echo "$(ab::sys::uptime)"   # ← 0d 0h 4m
```

### `ab::sys::load_avg`

يطبع متوسطات الأحمال الثلاث (دقيقة/5 دقائق/15 دقيقة) مفصولة بمسافات.

```bash
echo "$(ab::sys::load_avg)"   # ← 0.04 0.11 0.06
```

### `ab::sys::temp_dir`

يطبع مجلد الملفات المؤقتة: `$TMPDIR` أو `/tmp`.

```bash
tmp="$(ab::sys::temp_dir)"   # ← /tmp
```

---

## الهوية والشل

### `ab::sys::whoami`

يطبع اسم المستخدم الحالي (`id -un` مع بدائل).

```bash
echo "$(ab::sys::whoami)"   # ← z
```

### `ab::sys::is_root`

محمولة: صحيحة عندما يكون المعرّف الفعال 0.

```bash
ab::sys::is_root && echo "running as root" || echo "not root"
# ← not root
```

### `ab::sys::shell_type`

يطبع الشل الذي يشغّل الإطار: `bash` أو `zsh`.

```bash
echo "$(ab::sys::shell_type)"   # ← bash
```

### `ab::sys::shell_version`

يطبع سلسلة نسخة الشل.

```bash
echo "$(ab::sys::shell_version)"   # ← 5.2.37(1)-release
```

### `ab::sys::env_var NAME [DEFAULT]`

يطبع متغير البيئة NAME، أو DEFAULT عندما يكون غير معرّف/فارغ.
لا يُجهض أبدًا تحت `set -u` (البحث غير المباشر محمي).

```bash
echo "$(ab::sys::env_var HOME)"                        # ← /home/z
echo "$(ab::sys::env_var MISSING_XYZ fallback!)"       # ← fallback!
```

### `ab::sys::path_contains DIR`

محمولة: صحيحة عندما يكون DIR موجودًا أصلًا على `$PATH`.

```bash
ab::sys::path_contains /usr/bin && echo "yes" || echo "no"    # ← yes
ab::sys::path_contains /no/such/dir && echo "yes" || echo "no" # ← no
```

---

## كشف البيئة

### `ab::sys::is_container`

محمولة: صحيحة داخل Docker/LXC/Kubernetes (يفحص `/.dockerenv`
و`/run/.containerenv` و`/proc/1/cgroup`).

```bash
ab::sys::is_container && echo "in container" || echo "bare metal"
# ← in container
```

### `ab::sys::is_linux` / `ab::sys::is_mac` / `ab::sys::is_wsl`

محمولات تفريع المنصة.

```bash
ab::sys::is_linux && echo "linux=yes"    # ← linux=yes
ab::sys::is_mac   && echo "mac=yes" || echo "mac=no"   # ← mac=no
ab::sys::is_wsl   && echo "wsl=yes" || echo "wsl=no"   # ← wsl=no
```

> للحصول على حقول منصة أغنى (التوزيعة، مدير الحزم، اسم CI، نظام الإقلاع)
> استخدم وحدة [`os`](os.md) — تتقاطع `sys` و`os` في الأساسيات فقط.

---

## إدارة الخدمات

تتحدث هذه الدوال مع مدير خدمات النظام (`systemctl` ثم `service`). تتطلب
root/sudo للبدء والإيقاف، والإطار نفسه مجرد وسيط يمرر النداء.

### `ab::sys::service_status NAME`

يطبع حالة الخدمة ويرجع 0 فقط عندما تكون الخدمة نشطة. على مدير مثبّت لكنه
غير عامل (شائع داخل الحاويات) يكون stdout فارغًا ورمز العودة غير صفري.

```bash
if ab::sys::service_status sshd; then
  echo "sshd is active"
else
  echo "sshd not active (rc=$?) — stdout فارغ عندما لا يعمل أي مدير"
fi
# ← sshd not active (rc=1) — stdout فارغ عندما لا يعمل أي مدير
```

### `ab::sys::service_start NAME` / `ab::sys::service_stop NAME`

يبدأ/يوقف خدمة نظام عبر `systemctl` أو `service`. يرمي خطأ مُصنّفًا
(`AB_ERR_UNSUPPORTED`) عندما لا يوجد مدير خدمات إطلاقًا.

```bash
ab::sys::service_start nginx   # يتطلب root؛ لم يُنفَّذ أثناء التحقق
ab::sys::service_stop  nginx
```

### `ab::sys::reboot` / `ab::sys::shutdown`

إعادة تشغيل / إطفاء الجهاز (`reboot`/`poweroff`، أو عبر `sudo` عند عدم كونك
root). **هادم — لا يوجد تشغيل تجريبي.** لم يُنفَّذ أثناء التحقق لأسباب بديهية.

---

## جرد الدوال (كل الدوال المصدّرة الـ32)

| الدالة | النوع | تعيد |
| --- | --- | --- |
| `ab::sys::os` | طابعة (مخبأة) | معرّف النظام |
| `ab::sys::os_family` | طابعة | unix / windows / unknown |
| `ab::sys::os_version` | طابعة | نسخة النظام المقروءة |
| `ab::sys::arch` | طابعة | المعمارية |
| `ab::sys::hostname` | طابعة | اسم المضيف أو `unknown` |
| `ab::sys::kernel` | طابعة | إصدار النواة |
| `ab::sys::cpu_count` | طابعة (مخبأة) | عدد الأنوية |
| `ab::sys::cpu_model` | طابعة | طراز المعالج |
| `ab::sys::memory_total` | طابعة | إجمالي الذاكرة بالبايت |
| `ab::sys::memory_free` | طابعة | المتاح بالبايت |
| `ab::sys::memory_used_pct` | طابعة | نسبة الاستخدام (عشري) |
| `ab::sys::disk_total` | طابعة | الكلي بالبايت للمسار |
| `ab::sys::disk_free` | طابعة | الحر بالبايت للمسار |
| `ab::sys::disk_used_pct` | طابعة | نسبة الاستخدام (صحيح) |
| `ab::sys::uptime` | طابعة | `Nd Nh Nm` |
| `ab::sys::load_avg` | طابعة | 3 متوسطات أحمال |
| `ab::sys::whoami` | طابعة | المستخدم الحالي |
| `ab::sys::is_root` | محمولة | rc 0/1 |
| `ab::sys::temp_dir` | طابعة | `$TMPDIR` أو `/tmp` |
| `ab::sys::is_container` | محمولة | rc 0/1 |
| `ab::sys::is_mac` | محمولة | rc 0/1 |
| `ab::sys::is_linux` | محمولة | rc 0/1 |
| `ab::sys::is_wsl` | محمولة | rc 0/1 |
| `ab::sys::shell_type` | طابعة | `bash` / `zsh` |
| `ab::sys::shell_version` | طابعة | نسخة الشل |
| `ab::sys::env_var` | طابعة | القيمة أو الافتراضي |
| `ab::sys::path_contains` | محمولة | rc 0/1 |
| `ab::sys::service_status` | طابعة + rc | حالة الخدمة |
| `ab::sys::service_start` | فعل | تمرير للمدير |
| `ab::sys::service_stop` | فعل | تمرير للمدير |
| `ab::sys::reboot` | فعل (هادم) | إعادة تشغيل |
| `ab::sys::shutdown` | فعل (هادم) | إطفاء |

---

## وحدات ذات صلة

- [`os`](os.md) — حقول منصة موسعة: التوزيعة، مدير الحزم، CI، نظام الإقلاع.
- [`proc`](proc.md) — أدوات العمليات الحقيقية (بحث، إشارات، ملفات pid).
- [`task`](task.md) — مهام خلفية بحالة والتقاط stdout.
- [`validate`](validate.md) — تحقق مُصنّف من المدخلات.
- [`fmt`](fmt.md) — تنسيق مقروء (`ab::fmt::bytes` و`ab::fmt::duration`).
