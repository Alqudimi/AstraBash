# backup-rotation — timestamped backups with a retention policy | نسخ احتياطية بدوران

Creates timestamped `.bak` copies of a file, verifies each with sha256, then deletes the oldest beyond the retention count.
ينشئ نسخًا `.bak` مؤقتة الطابع من ملف، يتحقق من كل نسخة بـ sha256، ثم يحذف الأقدم من الحد المسموح.

## Run | التشغيل

```bash
bash examples/backup-rotation/backup.sh                 # demo file, keep 3
bash examples/backup-rotation/backup.sh /path/to/file 5 # your file, keep 5
```

## Expected output (demo mode) | الناتج المتوقع (وضع العرض)

```
2026-12-11T03:06:59 WARN No target given — using demo file: /tmp/ab_backup_demo.8N0MeG/payload.txt
Target      : /tmp/ab_backup_demo.8N0MeG/payload.txt
Backups dir : /tmp/ab_backup_demo.8N0MeG/payload.txt.backups (keeping last 3)
2026-12-11T03:06:59 INFO backup 1/5 -> payload.txt.20261211030655.bak (67 B)
...
2026-12-11T03:06:59 WARN rotated out: payload.txt.20261211030655.bak
2026-12-11T03:06:59 INFO rotation removed 2 old backup(s)

Remaining backups:
  payload.txt.20261211030657.bak  91 B  sha256:1578bd98
  payload.txt.20261211030658.bak  103 B  sha256:acb2abf5
  payload.txt.20261211030659.bak  115 B  sha256:64565580
2026-12-11T03:06:59 INFO done — 3 most recent backups kept.
```

## Verified functions used | الدوال المستخدمة (مُتحقق منها)

| Function | Signature | Notes | ملاحظات |
|---|---|---|---|
| `ab::file::write` | `PATH CONTENT` | writes with `printf '%s'` (no trailing newline added) | لا يضيف سطرًا جديدًا |
| `ab::file::append` | `PATH CONTENT` | appends raw content | إلحاق خام |
| `ab::file::backup` | `PATH [BACKUP_DIR]` | returns the created backup path on stdout; name = `<file>.<YYYYMMDDHHMMSS>.bak` | يطبع مسار النسخة المنشأة |
| `ab::file::checksum` | `PATH [ALGO]` | `sha256` (default) / `sha1` / `md5` — prints hex digest | يطبع البصمة السداسية |
| `ab::file::find` | `DIR [PATTERN] [MAX_DEPTH]` | wraps `find`, name-based | تغليف find بالاسم |
| `ab::file::size` | `PATH` | bytes | بايتات |
| `ab::file::basename` | `PATH` | strips directories | يزيل المجلدات |
| `ab::file::delete` | `PATH` | `rm -f` on files only | للملفات فقط |
| `ab::str::count` | `HAYSTACK NEEDLE` | counts occurrences | عدّ التكرارات |
| `ab::str::is_numeric` | `STRING` | rc 0 if numeric | rc=0 إن كان رقمًا |
| `ab::str::substr` | `STRING START LEN` | **0-based** bash offset — `substr "abc" 0 2` → `ab` | البداية صفرية |
| `ab::fmt::bytes` | `N` | 1024-based, decimal labels, truncating: `115 B`, `1.0 KB`, `1.0 MB` | تنسيق مقروء |
| `ab::fmt::table_simple` | `COL...` then rows | bordered table to stdout | جدول بسيط |

## Key lines explained | شرح السطور المفتاحية

**Rotation, oldest first:**
```bash
while IFS= read -r victim; do
  ...
done < <(stat -c '%Y %n' "${BACKUP_DIR}"/*.bak 2>/dev/null | sort -n | cut -d' ' -f2- | head -n -"${KEEP}")
```
`stat -c '%Y %n'` prints `mtime path`; `sort -n` orders oldest → newest; `head -n -N`
drops the newest `KEEP` entries (GNU head negative count) so only the doomed files remain.

يُطبع `mtime path` لكل نسخة، يُفرز من الأقدم للأحدث، ثم `head -n -KEEP` يُسقط الأحدث KEEP
فتبقى فقط الملفات المحكوم عليها بالحذف.

**Guarded defaults:**
```bash
KEEP="${2:-3}"
if ! ab::str::is_numeric "${KEEP}"; then KEEP=3; fi
```
Never trust `$2` blindly — validate then fall back.
لا تثق بالوسيط الثاني أعمى — تحقق ثم ارجع للافتراضي.

## Real-world notes | ملاحظات واقعية

- Backups land in `<TARGET>.backups/` next to the target — point `BACKUP_DIR` elsewhere (second arg of `ab::file::backup`) for off-file backups.
- The demo sleeps 1s between backups so timestamps differ; remove `sleep 1` for real use.
- النسخ تذهب بجانب الملف الهدف؛ مرّر مجلدًا ثانيًا لـ `ab::file::backup` لتغيير المكان.
- السكون 1 ثانية في العرض للفصل بين الطوابع؛ احذفه في الاستخدام الحقيقي.
