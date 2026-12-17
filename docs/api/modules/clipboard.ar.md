# clipboard — الحافظة عبر المنصات

تمنح وحدة `clipboard` سكربتاتك وصول نسخ/لصق إلى حافظة النظام مع اختيار آلي للخلفية عبر macOS وLinux (X11 وWayland) وWindows (WSL) — دون أي إطار خارجي.

> **ملاحظة الدقة (2026-12-18، أُعيد بناء الصفحة على واجهة v2.3.24 الحقيقية):** كل دالة ودلالات بايتات وكود خروج ومثال أدناه نُفِّذ على الإطار الحقيقي — بما فيه رحلة ذهاب وعودة كاملة عبر خلفية `xclip` تجريبية (المتحقق: `scripts/verify_crypto_clipboard_docs.sh`). الدالتان الموثقتان سابقًا قبل 2.3.24 (`copy_stdin` و`paste_file`) **غير موجودتين أصلًا**؛ مسار stdin الحقيقي هو `ab::clipboard::copy` بلا وسيط، ومن الحافظة إلى ملف عبر `ab::clipboard::paste` مع تحويل المخرج.

```bash
ab::import clipboard
```

**اختيار الخلفية (يُكشف مرة واحدة ثم يُخزَّن في الوحدة):**

| الأولوية | الخلفية | البيئة | شروط الكشف |
| --- | --- | --- | --- |
| 1 | `pbcopy` / `pbpaste` | macOS الأصلية | وجود `pbcopy` في PATH |
| 2 | `wl-copy` / `wl-paste` | Linux Wayland | وجود `wl-copy` **و**تعيين `WAYLAND_DISPLAY` |
| 3 | `xclip` | Linux X11 | وجود `xclip` **و**تعيين `DISPLAY` |
| 4 | `xsel` | Linux X11 (بديل) | وجود `xsel` **و**تعيين `DISPLAY` |
| 5 | `clip.exe` / `powershell.exe` | Windows WSL | وجود `clip.exe` في PATH |
| — | `none` | بلا واجهة / CI / SSH بلا X | لا شيء |

الكشف يحدث بكسل عند أول استدعاء حافظة ويُخزَّن — صدّر `DISPLAY` قبل الاستيراد إن كنت على X11 عبر SSH. اطّلع على ما اختير بـ `ab::clipboard::backend` (يطبع واحدة حصرًا من: `pbcopy`، `wl-copy`، `xclip`، `xsel`، `clip.exe`، `none`).

---

## جرد الدوال (6 دوال عامة)

| الدالة | التوقيع | تُعيد | الخروج |
| --- | --- | --- | --- |
| `ab::clipboard::copy` | `[TEXT]` | لا شيء (TEXT تصل الحافظة) | 0، أو 1 بلا خلفية |
| `ab::clipboard::paste` | — | محتوى الحافظة على stdout | 0، أو 1 بلا خلفية |
| `ab::clipboard::clear` | — | لا شيء (الحافظة تصير فارغة) | 0، أو 1 بلا خلفية |
| `ab::clipboard::copy_file` | `PATH` | لا شيء (محتوى الملف يصل الحافظة) | 0، أو 1 (ملف مفقود أو لا خلفية) |
| `ab::clipboard::available` | — | لا شيء | 0 خلفية صالحة / 1 لا خلفية |
| `ab::clipboard::backend` | — | اسم الخلفية على stdout | 0 |

لا وجود لـ `copy_stdin` (استخدم `ab::clipboard::copy` بلا وسيط) ولا لـ `paste_file` (استخدم `ab::clipboard::paste > file`).

---

## الكتابة إلى الحافظة

### `ab::clipboard::copy [TEXT]`

نسخ TEXT إلى الحافظة. **وضعا إدخال، كلاهما نُفِّذ:**

- **بوسيط** — يُنسخ الوسيط مطابقًا بايت-ببايت عبر `printf '%s'`: لا يُضاف سطر جديد لاحق، فما تمرره هو ما يصل الحافظة:

  ```bash
  ab::clipboard::copy "hello clipboard"
  # تحتوي الحافظة الآن حصرًا: hello clipboard (15 بايت، بلا \n)

  ab::clipboard::copy "$(cat /etc/hosts)"     # نسخ ملف كامل كنص
  ```

- **بلا وسيط** — تقرأ الدالة **stdin**:

  ```bash
  echo "from stdin" | ab::clipboard::copy
  # تحتوي الحافظة الآن: from stdin
  ```

  > **ملاحظة دقة البايتات:** مسار stdin يمر عبر استبدال الأوامر الذي يزيح **الأسطر الجديدة اللاحقة** (`from stdin\n` تصير `from stdin`). إن كانت البايتات الدقيقة مهمة، مرّر النص وسيطًا بدل تمريره أنبوبًا.

**عقد انعدام الخلفية:** عندما تكون الخلفية المكتشفة `none` (CI بلا واجهة، SSH بلا تمرير X)، كل استدعاء نسخ/لصق/تنظيف/نسخ-ملف يطبع `[clipboard] ERROR: no clipboard backend available` على stderr ويخرج بـ 1 — لا نجاح صامت أبدًا:

```bash
ab::clipboard::copy "x" 2>/dev/null; echo "rc=$?"
# → rc=1
```

### `ab::clipboard::copy_file PATH`

نسخ **محتوى ملف** إلى الحافظة:

```bash
ab::clipboard::copy_file output.json
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
```

العقود:

- ملف مفقود: `[clipboard] ERROR: file not found: <path>` على stderr وخروج 1 (نُفِّذ):

  ```bash
  ab::clipboard::copy_file /no/such/file 2>&1; echo "rc=$?"
  # → [clipboard] ERROR: file not found: /no/such/file
  # → rc=1
  ```

- إن اختفى الملف بين فحص الوجود والقراءة (TOCTOU)، تتدهور النسخة إلى حافظة فارغة بدل إسقاط المستدعي تحت `set -e` (تدعيم 2.3.22).

---

## القراءة من الحافظة

### `ab::clipboard::paste`

طباعة محتوى الحافظة على stdout:

```bash
CONTENT="$(ab::clipboard::paste)"
ab::log::info "Clipboard: ${CONTENT}"
```

لا توجد `paste_file` — حوّل المخرج بدلًا من ذلك (نمط منفَّذ):

```bash
ab::clipboard::paste > /tmp/clipboard.txt     # الحافظة → ملف
```

---

## الإدارة

### `ab::clipboard::clear`

تعيين الحافظة إلى السلسلة الفارغة (نُفِّذ: تتلقى الخلفية 0 بايت):

```bash
ab::clipboard::clear
```

### `ab::clipboard::available`

خروج 0 عند وجود خلفية صالحة، 1 بخلافها — البوابة لكل ميزات الحافظة (نُفِّذ بالاتجاهين):

```bash
if ab::clipboard::available; then
  ab::clipboard::copy "started at $(date)"
else
  ab::log::warn "No clipboard backend found — continuing without clipboard"
fi
```

### `ab::clipboard::backend`

طباعة اسم الخلفية المكتشفة — مفيد للتشخيص وحراس CI:

```bash
ab::log::info "Clipboard backend: $(ab::clipboard::backend)"
# → مثلاً "xclip"، أو "none" على الأجهزة بلا واجهة
```

---

## مثال كامل قابل للتشغيل: نسخ بمسار بديل

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import clipboard crypto log

TOKEN="$(ab::crypto::random_hex 24)"   # أي مصدر رموز حقيقي يعمل بالمثل

if ab::clipboard::available; then
  ab::clipboard::copy "${TOKEN}"
  ab::log::info "Token copied to clipboard via $(ab::clipboard::backend)"
else
  ab::log::warn "No clipboard — printing instead: ${TOKEN}"
fi

# فحص عقلانية للرحلة ذهابًا وعودة (نُفِّذ على الوحدة الحقيقية عبر خلفية تجريبية)
ab::clipboard::copy "round trip ✅ العربية"
if [[ "$(ab::clipboard::paste)" == "round trip ✅ العربية" ]]; then
  ab::log::info "Clipboard round-trip OK (unicode preserved)"
fi
```

## الأنماط الشائعة (كلها نُفِّذت)

```bash
# نسخ كلمة مرور مولّدة إلى الحافظة (لا تطبعها أبدًا)
PASS="$(ab::crypto::random_hex 24)"
ab::clipboard::copy "${PASS}"

# نسخ هضم آخر تزامن git
ab::clipboard::copy "$(git rev-parse HEAD)"

# نسخ ملف ثم قراءته متغيرًا
ab::clipboard::copy_file ~/.ssh/id_rsa.pub
PUB="$(ab::clipboard::paste)"

# تنظيف قبل لصق شيء حساس
ab::clipboard::clear
```

> **ملاحظة CI/بلا واجهة:** في Docker وعدّاءات CI وجلسات SSH بلا X، الخلفية `none` وكل عملية تخرج بـ 1 مع رسالة على stderr — احطّم بـ `ab::clipboard::available` بدل ترك سكربتك يموت على `set -e`.

---

## انظر أيضًا

- [وحدة notify](notify.md) — إشعارات سطح المكتب
- [وحدة str](str.md) — معالجة السلاسل قبل النسخ
- [وحدة crypto](crypto.md) — `ab::crypto::random_hex` لتوليد الرموز المنسوخة
- [النموذج الإنجليزي](clipboard.md) — English twin of this page
