# os — كشف موسّع لنظام التشغيل والمنصة

**[English](os.md) | العربية**

توفر وحدة `os` حقول منصة غنية تتجاوز أساسيات [`sys`](sys.md): اسم التوزيعة
ومعرّفها، الاسم الرمزي، كشف مدير الحزم وأغلفته، كشف نظام الإقلاع/الخدمات،
كشف خوادم CI، نوع الحاوية (Docker مقابل Podman)، وهوية البيئة (المستخدم،
المنزل، الطرفية). النتائج تُخبأ في الذاكرة بعد أول نداء.

```bash
ab::import os
```

> **ملاحظة الدقة (2026-12-14، AstraBash 2.3.9).** هذه الصفحة توثق واجهة
> `os` **الحقيقية** — كل الدوال المصدّرة الـ**39**، وكل مثال نُفِّذ قبل النشر
> والتُقطت مخرجاته حرفيًا (القيم تختلف حسب الجهاز؛ الشكل لا يختلف). كانت
> الصفحة سلفًا توثق واجهة خيالية (`ab::os::env_get` و`ab::os::env_require`
> و`ab::os::fqdn` و`ab::os::disk_free` و`ab::os::load_average`
> و`ab::os::uptime_seconds` و`ab::os::gid` و`ab::os::uid`…) غير موجودة —
> حقول القرص في [`sys`](sys.md)، ومعرّفات العمليات/المستخدمين في
> [`proc`](proc.md). انظر [تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة.** الطابعة ← التقط بـ `x="$(...)"`. المحمولة ←
> 0 (صحيح) / 1 (خطأ) ولا تطبع. الأغلفة (`pkg_install` و`pkg_update`) تغيّر
> النظام فعليًا وتحتاج root.

---

## اسم النظام ونسخته وعائلته

### `ab::os::name`

يطبع اسم التوزيعة/النظام (من `NAME` في `/etc/os-release`، أو `macOS`، أو
`/etc/redhat-release`، أو `uname -s`). *مخبأة.*

```bash
echo "$(ab::os::name)"   # ← Debian GNU/Linux
```

### `ab::os::version`

يطبع نسخة النظام (`VERSION_ID` على Linux، `sw_vers -productVersion` على
macOS، `uname -r` غير ذلك). *مخبأة.*

```bash
echo "$(ab::os::version)"   # ← 13
```

### `ab::os::codename`

يطبع الاسم الرمزي للتوزيعة (`VERSION_CODENAME`)، فارغًا عندما غير معرّف. *مخبأة.*

```bash
echo "$(ab::os::codename)"   # ← trixie
```

### `ab::os::family`

يطبع عائلة النظام: `linux` | `darwin` | `windows` | `unknown`. *مخبأة.*

```bash
echo "$(ab::os::family)"   # ← linux
```

### `ab::os::arch`

يطبع معمارية الجهاز. *مخبأة.*

```bash
echo "$(ab::os::arch)"   # ← x86_64
```

### `ab::os::kernel_version`

يطبع إصدار النواة (`uname -r`).

```bash
echo "$(ab::os::kernel_version)"   # ← 5.10.134-013.15.kangaroo.al8.x86_64
```

---

## محمولات المنصة

### `ab::os::is_linux` / `ab::os::is_macos` / `ab::os::is_windows` / `ab::os::is_wsl`

تفريع على المنصة (`is_windows` تطابق Cygwin/MinGW/MSYS في `uname -s`).

```bash
ab::os::is_linux   && echo "linux=yes"   # ← linux=yes
ab::os::is_macos   && echo "mac=yes" || echo "mac=no"    # ← mac=no
ab::os::is_windows && echo "win=yes" || echo "win=no"    # ← win=no
ab::os::is_wsl     && echo "wsl=yes" || echo "wsl=no"    # ← wsl=no
```

### `ab::os::is_container` / `ab::os::is_docker` / `ab::os::is_podman`

كشف الحاويات (ملفات + فحص `/proc/1/cgroup`).

```bash
ab::os::is_container && echo "container=yes"  # ← container=yes
ab::os::is_docker    && echo "docker=yes"     # ← docker=yes
ab::os::is_podman    && echo "podman=yes" || echo "podman=no"  # ← podman=no
```

### `ab::os::is_ci`

محمولة: صحيحة على أي خادم CI (`CI` أو `CONTINUOUS_INTEGRATION` أو `BUILD_ID`).

```bash
ab::os::is_ci && echo "ci=yes" || echo "ci=no"   # ← ci=no
```

---

## كشف CI

### `ab::os::ci_name`

يطبع اسم خادم CI: `GitHub Actions` | `GitLab CI` | `Travis CI` |
`CircleCI` | `Jenkins` | `Bitbucket` | `Drone CI` | `Buildkite` |
`CI (unknown)` | `none`.

```bash
echo "$(ab::os::ci_name)"   # ← none   (على جهاز شخصي)
# داخل GitHub Actions يطبع النداء نفسه: GitHub Actions
```

---

## تفاصيل التوزيعة

### `ab::os::distro`

يطبع اسم التوزيعة (المصدر نفسه مثل `name` مع بدائل لملفات
Debian/Fedora/RHEL/Arch). *مخبأة.*

```bash
echo "$(ab::os::distro)"   # ← Debian GNU/Linux
```

### `ab::os::distro_id`

يطبع معرّف التوزيعة الصغير (`ID` من `/etc/os-release`). *مخبأة.*

```bash
echo "$(ab::os::distro_id)"   # ← debian
```

### `ab::os::distro_version`

بديل لـ [`ab::os::version`](#abosversion).

---

## مدير الحزم

### `ab::os::package_manager`

يطبع مدير الحزم المكتشف: `apt` | `dnf` | `yum` | `pacman` |
`zypper` | `apk` | `brew` | `macports` | `choco` | `none`. *مخبأة.*

```bash
echo "$(ab::os::package_manager)"   # ← apt
```

### `ab::os::pkg_installed PACKAGE`

محمولة: هل الحزمة مثبتة؟ (استعلام أصلي: `dpkg -l` أو `rpm -q` أو
`pacman -Qi` أو `brew list` أو `apk info -e` مع بديل `command -v`).

```bash
ab::os::pkg_installed bash && echo "yes" || echo "no"                    # ← yes
ab::os::pkg_installed does-not-exist-xyz && echo "yes" || echo "no"      # ← no
```

### `ab::os::pkg_install PACKAGE`

يثبّت حزمة عبر المدير المكتشف (`sudo` لمديري النظام، و`brew` مباشرة على
macOS). يطبع خطأ ويرجع 1 عند غياب مدير مدعوم.

```bash
ab::os::pkg_install jq   # يتطلب root؛ لم يُنفَّذ أثناء التحقق
```

### `ab::os::pkg_update`

يحدّث فهرس الحزم (`apt-get update`، `dnf update -y`، …).

```bash
ab::os::pkg_update   # يتطلب root؛ لم يُنفَّذ أثناء التحقق
```

### `ab::os::pkg_search QUERY`

يبحث في الحزم بالاسم (بحث المدير الأصلي)؛ يرجع 1 للمديرين غير المدعومين.

```bash
ab::os::pkg_search nginx   # يلمس الشبكة؛ لم يُنفَّذ أثناء التحقق
```

---

## نظام الإقلاع / مدير الخدمات

### `ab::os::init_system`

يطبع نظام الإقلاع: `systemd` | `sysvinit` | `launchd` | `openrc` |
`runit` | `unknown`. *مخبأة.*

```bash
echo "$(ab::os::init_system)"   # ← systemd
```

### `ab::os::service_manager`

بديل لـ [`ab::os::init_system`](#abosinit_system).

---

## موارد النظام

### `ab::os::total_memory` / `ab::os::free_memory`

يطبع إجمالي / المتاح من الذاكرة **بالبايت** (`/proc/meminfo` على Linux؛
`hw.memsize` / `vm_stat` على macOS).

```bash
echo "$(ab::os::total_memory)"   # ← 4237889536
echo "$(ab::os::free_memory)"    # ← 3736625152
```

### `ab::os::cpu_cores` / `ab::os::cpu_model`

يطبع عدد الأنوية (`nproc` أو `/proc/cpuinfo`) وطراز المعالج.

```bash
echo "$(ab::os::cpu_cores)"   # ← 2
echo "$(ab::os::cpu_model)"   # ← Intel(R) Xeon(R) Processor
```

### `ab::os::disk_info [PATH]`

يطبع سطر `df -h` الخام للمسار (الافتراضي `/`) — سطر واحد مفصول بجدولات:
الملف النظامي، الحجم، المستخدم، المتاح، النسبة، نقطة التحميل.

```bash
echo "$(ab::os::disk_info /)"
# ← c-6b1eeb30-1463cd94-31b6394fffcf-rootfs  9.9G  1.4G  8.0G  15% /
```

> للأرقام المُفسّرة (بايت، نسب) استخدم
> [`ab::sys::disk_total`](sys.md#abassysdisk_total-path)
> و[`ab::sys::disk_free`](sys.md#abassysdisk_free-path)
> و[`ab::sys::disk_used_pct`](sys.md#abassysdisk_used_pct-path).

---

## توفر الأدوات

### `ab::os::has_systemd` / `ab::os::has_brew` / `ab::os::has_snap` / `ab::os::has_flatpak`

محمولات: هل الأداة متوفرة؟

```bash
ab::os::has_systemd && echo "sd=yes" || echo "sd=no"    # ← sd=yes
ab::os::has_brew    && echo "brew=yes" || echo "brew=no" # ← brew=no
```

---

## هوية البيئة

### `ab::os::env_type`

يصنّف بيئة التشغيل (أول تطابق يفوز): `docker` | `podman` |
`wsl` | `container` | `ci` | `macos` | `linux` | `unknown`.

```bash
echo "$(ab::os::env_type)"   # ← docker
```

### `ab::os::user` / `ab::os::home` / `ab::os::shell` / `ab::os::terminal`

هوية الجلسة الحالية.

```bash
echo "$(ab::os::user)"       # ← z
echo "$(ab::os::home)"       # ← /home/z
echo "$(ab::os::shell)"      # ← /bin/bash
echo "$(ab::os::terminal)"   # ← dumb   (‏$TERM_PROGRAM ثم $TERM)
```

---

## جرد الدوال (كل الدوال المصدّرة الـ39)

| الدالة | النوع | تعيد |
| --- | --- | --- |
| `ab::os::name` | طابعة (مخبأة) | اسم التوزيعة |
| `ab::os::version` | طابعة (مخبأة) | نسخة النظام |
| `ab::os::codename` | طابعة (مخبأة) | الاسم الرمزي |
| `ab::os::family` | طابعة (مخبأة) | linux/darwin/windows |
| `ab::os::arch` | طابعة (مخبأة) | المعمارية |
| `ab::os::kernel_version` | طابعة | إصدار النواة |
| `ab::os::is_linux` | محمولة | rc 0/1 |
| `ab::os::is_macos` | محمولة | rc 0/1 |
| `ab::os::is_windows` | محمولة | rc 0/1 |
| `ab::os::is_wsl` | محمولة | rc 0/1 |
| `ab::os::is_container` | محمولة | rc 0/1 |
| `ab::os::is_docker` | محمولة | rc 0/1 |
| `ab::os::is_podman` | محمولة | rc 0/1 |
| `ab::os::is_ci` | محمولة | rc 0/1 |
| `ab::os::ci_name` | طابعة | اسم CI أو `none` |
| `ab::os::distro` | طابعة (مخبأة) | اسم التوزيعة |
| `ab::os::distro_id` | طابعة (مخبأة) | المعرّف الصغير |
| `ab::os::distro_version` | طابعة | بديل `version` |
| `ab::os::package_manager` | طابعة (مخبأة) | apt/dnf/…/none |
| `ab::os::pkg_installed` | محمولة | rc 0/1 |
| `ab::os::pkg_install` | فعل (root) | يثبت حزمة |
| `ab::os::pkg_update` | فعل (root) | يحدّث الفهرس |
| `ab::os::pkg_search` | فعل | بحث أصلي |
| `ab::os::init_system` | طابعة (مخبأة) | systemd/…/unknown |
| `ab::os::service_manager` | طابعة | بديل `init_system` |
| `ab::os::total_memory` | طابعة | بايت |
| `ab::os::free_memory` | طابعة | بايت |
| `ab::os::cpu_cores` | طابعة | عدد الأنوية |
| `ab::os::cpu_model` | طابعة | طراز المعالج |
| `ab::os::disk_info` | طابعة | سطر `df -h` خام |
| `ab::os::has_systemd` | محمولة | rc 0/1 |
| `ab::os::has_brew` | محمولة | rc 0/1 |
| `ab::os::has_snap` | محمولة | rc 0/1 |
| `ab::os::has_flatpak` | محمولة | rc 0/1 |
| `ab::os::env_type` | طابعة | docker/podman/wsl/… |
| `ab::os::user` | طابعة | اسم المستخدم |
| `ab::os::home` | طابعة | `$HOME` |
| `ab::os::shell` | طابعة | `$SHELL` |
| `ab::os::terminal` | طابعة | معرّف الطرفية |

---

## وحدات ذات صلة

- [`sys`](sys.md) — أساسيات النظام/المعالج/الذاكرة/القرص وقيمها الرقمية.
- [`proc`](proc.md) — بحث العمليات، الإشارات، ملفات pid.
- [`validate`](validate.md) — تحقق من مدخلات المستخدم قبل التصرف بها.
- [`env`](env.md) — وصول مُصنّف لمتغيرات البيئة (`get_int` و`get_bool`…).
