# archive — التعبئة والقائمة والتحقق وفك الأرشيفات

**[English](archive.md) | العربية**

وحدة `archive` تبني وتستعيد أرشيفات `tar` و`tar.gz`/`tgz` و`zip` مع أسوار
أمان أسبقية-البصمة: كل أرشيف تنشئه `ab::archive::pack` يحصل على sidecar
`sha256` مكتوب بجانبه، و`ab::archive::unpack` تتحقق من ذلك الـsidecar (عند
وجوده) وتمسح قائمة الأعضاء **قبل** استخراج أي بايت، والأرشيفات التي تحاول
أعضاؤها الهرب من وجهة الاستخراج تُرفض outright.

عقد الاعتماديات بصدق: `tar` **مطلوب** (manifest يعلنه — الوحدة ترفض
الاستيراد بدونه). صيغة `.zip` تحتاج `zip`/`unzip` فقط عند استخدامها فعليًا —
كل عمل tar لا يلمسهما. الهاش يستخدم أول أداة متاحة من `sha256sum` أو
`shasum -a 256` أو `openssl dgst -sha256 -r`، فتُغطى لينكس و macOS معًا.

```bash
ab::import archive
```

---

## البداية السريعة

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh
ab::import archive

# Pack a directory plus a loose file — members keep the paths you pass
ab::archive::pack "backups/site-2026-12-20.tgz" site ab.toml
ls backups/
# → site-2026-12-20.tgz
#   site-2026-12-20.tgz.sha256   (sidecar, sha256sum format)

# Integrity check — quiet on success (rc=0), loud WARN + rc=1 on mismatch
ab::archive::verify "backups/site-2026-12-20.tgz" && echo "verify ok"

# List members, one name per line
ab::archive::list "backups/site-2026-12-20.tgz"

# Restore into a directory (created on demand)
ab::archive::unpack "backups/site-2026-12-20.tgz" "restored"
diff -r site restored/site && echo "round trip identical"
```

مخرَج تنفيذ هذا السكربت نفسه (GNU tar 1.35، AstraBash 2.3.29):

```text
packed rc=0
site-2026-12-20.tgz
site-2026-12-20.tgz.sha256
verify ok
site/
site/index.html
site/assets/
site/assets/app.css
ab.toml
round trip identical
```

---

## `ab::archive::pack ARCHIVE SRC [SRC...]`

تبني ARCHIVE من مصدر واحد أو أكثر (ملفات و/أو مجلدات، تُخلط بحرية) وتكتب
sidecar بـ`ARCHIVE.sha256` عند النجاح.

العقد:

- امتداد ARCHIVE يختار الصيغة: `.tar` أو `.tar.gz` أو `.tgz` أو `.zip`
  (غير حساس لحالة الأحرف). أي شيء آخر مرفوض.
- كل SRC يجب أن يوجد — يُفحص **قبل** إنشاء أي شيء، فالتعبئة الفاشلة لا تترك
  أثرًا.
- ترفض الكتابة فوق ARCHIVE موجود. هذا مقصود: `zip -r` على أرشيف موجود يحدثه
  بصمت تاركًا أعضاءً قديمة من التشغيلات السابقة. احذف الأرشيف القديم أولًا.
- تنشئ مجلد الأب الخاص بـARCHIVE تلقائيًا.
- الأعضاء يُخزَّنون بالمسارات **كما مُرِّرت**. تعبئة مسار مطلق
  (`/home/me/site`) تجعل tar ينزع `/` الليدية وقت الإنشاء (تحذيره ظاهر على
  stderr) ويبقي الأعضاء على بقية ذلك المسار — عبِّئ بمسارات نسبية من مجلد
  الأب عندما تريد أسماء أعضاء محمولة.
- الـsidecar سطر بصيغة sha256sum القياسية: `<hash>  <archive basename>`.

```bash
# sources: one directory + one file, relative (portable members)
ab::archive::pack "backups/site.tgz" site ab.toml

# same content, uncompressed tar (fast, e.g. for a pipeline's next stage)
ab::archive::pack "staging/site.tar" site

# zip — needs the zip command
ab::archive::pack "dist/site.zip" site
```

الإخفاقات (كل واحدة تطبع سطر `[archive] WARN: ...` واحد على stderr وrc=1):

```text
[archive] WARN: pack: source not found: does-not-exist
[archive] WARN: pack: unsupported archive type (use .tar, .tar.gz, .tgz or .zip): out/site.rar
[archive] WARN: pack: target already exists (remove it first): out/site.tgz
```

---

## `ab::archive::list ARCHIVE`

تطبع أسماء الأعضاء سطرًا لكل واحد. rc=1 مع WARN للأرشيف المفقود/غير المدعوم؛
ويُنقل rc أداة القائمة نفسها عند فشلها على أرشيف فاسد.

```bash
ab::archive::list "backups/site-2026-12-20.tgz"
```

```text
site/
site/index.html
site/assets/
site/assets/app.css
ab.toml
```

بالنسبة لـ`.zip` تستخدم القائمة `unzip -Z1`؛ وإن لم يُثبَّت `unzip` تحصل على
`[archive] WARN: zip format needs the unzip command (not found)` وrc=1.

---

## `ab::archive::verify ARCHIVE`

تعيد حساب sha256 لـARCHIVE وتقارنه بالحقل الأول من `ARCHIVE.sha256` (بلا
حساسية لحالة الأحرف). **صامتة عند النجاح** — rc=0 بلا طباعة. صاخبة في كل
وضع فشل:

```bash
ab::archive::verify "backups/site-2026-12-20.tgz"; echo "rc=$?"    # → rc=0

# a single flipped byte is caught
cp backups/site-2026-12-20.tgz backups/corrupt.tgz
cp backups/site-2026-12-20.tgz.sha256 backups/corrupt.tgz.sha256
printf 'X' >> backups/corrupt.tgz
ab::archive::verify backups/corrupt.tgz; echo "rc=$?"
```

```text
[archive] WARN: verify: checksum mismatch for backups/corrupt.tgz
rc=1
```

الـsidecar المفقود فشل صارم أيضًا (والرسالة تشير إلى الحل):

```text
[archive] WARN: verify: no sidecar backups/bare.tgz.sha256 (it is written by ab::archive::pack)
```

---

## `ab::archive::unpack ARCHIVE [DEST_DIR]`

تستخرج ARCHIVE إلى DEST_DIR (الافتراضي: المجلد الحالي). كل سور يعمل **قبل**
إنشاء مجلد الوجهة — الأرشيف المرفوض لا يترك أثرًا على نظام الملفات.

ترتيب الأسوار:

1. **مسح اجتياز المسارات** — أي عضو يحمل مكوّن `..` في اسمه يجهض فك
   الأرشفة. هذا الفحص منا لا من tar، فيعمل بسلوك واحد على أجيال tar القديمة
   أو BusyBox.
2. **مسح أهداف الروابط الرمزية** (صيغ tar) — عضو symlink هدفه مطلق أو يحوي
   `..` يجهض فك الأرشفة (سور "tar slip" عبر الكتابة على الغاية عبر الرابط).
3. **تحقق الـsidecar** — إن وُجد `ARCHIVE.sha256` وجب أن يطابق؛ الأرشيف غير
   المطابق لا يُستخرج أبدًا. بلا sidecar → يمر الاستخراج (موثَّق ومقصود: فك
   الأرشفة يجب أن يعمل على أرشيفات لم تعبّئها أنت).
4. مجلد الوجهة يُنشأ عند الحاجة، ثم يعمل المستخرج (`tar -xf`/`-xzf` إلى
   `-C DEST_DIR`؛ و`unzip -o` إلى `-d DEST_DIR` — الملفات الموجودة تُكتب
   فوقها، فافك الأرشفة في مجلد نظيف عندما يهمك ذلك).

```bash
ab::archive::unpack "backups/site-2026-12-20.tgz" "restored"
diff -r site restored/site && echo "round trip identical"
```

```text
round trip identical
```

شكل الأرشيف المعبث عند وقت فك الأرشفة:

```text
[archive] WARN: verify: checksum mismatch for backups/corrupt.tgz
[archive] WARN: unpack: checksum verification failed against backups/corrupt.tgz.sha256
```

شكل محاولة الاجتياز (أرشيف مُصنَّع ليحوي `../../pwned.txt`):

```text
[archive] WARN: unpack: refusing member with .. path component: ../../pwned.txt
```

—ولا يُنشأ مجلد وجهة إطلاقًا.

---

## الـSidecar للبصمة

تكتب `ab::archive::pack` ملف `<ARCHIVE>.sha256` بجانب الأرشيف — سطر sha256sum
قياسي، فتقبله `sha256sum -c` أيضًا عند تشغيلها من مجلد الأرشيف:

```bash
ab::archive::pack "backups/site.tgz" site
cat backups/site.tgz.sha256
```

```text
ddf2d2543d23c24431399723728fe6252cf36df0cb9894fcd03cb5f6fc46d204  site.tgz
```

القواعد التي تعيش عليها الوحدة:

- الـsidecar يُشير إلى **اسم الأرشيف الأساسي (basename)** — أبقِ الأرشيف
  والـsidecar في المجلد نفسه (نقلهما معًا يبقى صالحًا).
- `verify` و`unpack` تعاملان الـsidecar كمصدر الحقيقة عند وجوده؛ و`unpack`
  تمضي بدونه.
- حذف الـsidecar هو طريقتك المتعمدة لتجاوز التحقق.

---

## نموذج الأمان

ثلاث طبقات مستقلة، بترتيب تطبيقها في unpack:

| الطبقة | تُمسك | أين تسكن |
|---|---|---|
| مسح أسماء الأعضاء | مكوّنات `..` في المسار (tar-slip الكلاسيكي) | هذه الوحدة — بلا اعتماد على الإصدار |
| مسح أهداف symlinks | أعضاء روابط تشير للخارج (أهداف مطلقة أو بـ`..`) | هذه الوحدة، صيغ tar |
| بصمة الـsidecar | أرشيفات فاسدة / مستبدلة | هذه الوحدة + أي أداة sha256 |

GNU tar الحديث (متحقق منه بالإصدار 1.35) يرفض أعضاء `..` وأعضاء
الكتابة-عبر-الرابط من تلقاء نفسه — مسوحاتنا تجعل الرفض صريحًا وصاخبًا وغير
معتمد على تنفيذ tar في جهازك. الصدق في النطاق:

- أسماء أعضاء `.zip` تحصل على مسح `..`، لكن أهداف روابط zip **لا تُحلَّل**
  (Info-ZIP يستعيد الروابط فقط لأرشيفات المصنوعة بـ`zip -y`). عامِل ملفات
  `.zip` غير الموثوقة كمدخلات غير موثوقة.
- اسم عضو مثل `..\evil` اسم ملف حرفي على لينكس (backslash ليس فاصلًا)، فهو
  مسموح.
- أعضاء المسارات المطلقة (`/abs/evil.txt`) لا يُرفضون: tar ينزع `/` الليدية
  ويستخرجهم **داخل** الوجهة (متحقق: لا شيء يهبط خارجها).

---

## معالجة الأخطاء

كل رفض يطبع سطر `[archive] WARN: ...` واحدًا بالضبط على stderr ويعيد 1 — لا
إجهاض تحت `set -e` ولا أصفار صامتة:

| الوضع | rc | stderr |
|---|---|---|
| pack بلا ARCHIVE / SRC | 1 | `pack: ARCHIVE path required` / `pack: at least one SRC path required` |
| pack امتداد غير مدعوم | 1 | `pack: unsupported archive type (...)` |
| pack مصدر مفقود | 1 | `pack: source not found: <src>` |
| pack هدف موجود | 1 | `pack: target already exists (remove it first): <archive>` |
| pack أداة مفقودة (zip / sha256) | 1 | `pack: zip format needs the zip command (not found)` وأمثالها |
| فشل المستخرج | 1 | `pack: archive creation failed (rc=N)` — والأرشيف الجزئي يُحذف |
| list/verify/unpack أرشيف مفقود | 1 | `<cmd>: archive not found: <archive>` |
| verify بلا sidecar | 1 | `verify: no sidecar <archive>.sha256 (it is written by ab::archive::pack)` |
| verify عدم تطابق | 1 | `verify: checksum mismatch for <archive>` |
| unpack عضو اجتياز / symlink | 1 | `unpack: refusing member with .. path component: <name>` |
| unpack عدم تطابق sidecar | 1 | `unpack: checksum verification failed against <archive>.sha256` |

---

## مثال كامل: سكربت نسخ احتياطي بالبصمة

```bash
#!/usr/bin/env bash
# backup.sh — snapshot a directory with verification, refuse surprises
set -euo pipefail
cd "$(dirname "$0")"
source /path/to/astrabash.sh
ab::import archive

SRC="site"
STAMP="$(date +%Y-%m-%d)"
DEST="backups/${STAMP}.tgz"

[[ -d "${SRC}" ]] || { echo "no ${SRC} to back up" >&2; exit 1; }
[[ -e "${DEST}" ]] && { echo "today's backup already exists: ${DEST}" >&2; exit 1; }

ab::archive::pack "${DEST}" "${SRC}"
ab::archive::verify "${DEST}"           # guards against a broken disk write
echo "backup ok: ${DEST}"
```

```text
$ ./backup.sh
backup ok: backups/2026-12-20.tgz
```

استعادة يوم محدد استدعاءان، والـsidecar يجعل تنزيلًا خاطئًا/غير مطابق
مستحيل فك أرشفته بصمت:

```bash
ab::archive::unpack "backups/2026-12-20.tgz" "restore-2026-12-20"
```

---

## انظر أيضًا

- [وحدة file](file.md) — عمليات الملفات والمجلدات التي تلتف عليها الأرشيفات
- [وحدة crypto](crypto.md) — هايشينغ عام يتجاوز sidecar الـsha256
- [وحدة store](store.md) — تخزين مفتاح/قيمة عندما تحتاج حالة لا أرشيفات
- [التوأم الإنجليزي](archive.md) — النسخة الإنجليزية الكاملة لهذه الصفحة
