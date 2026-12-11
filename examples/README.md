# AstraBash — Runnable Examples | أمثلة جاهزة للتشغيل

Complete, copy-paste-runnable programs built with AstraBash.
Every example here was executed against the current release before being published.

برامج كاملة قابلة للنسخ والتشغيل مباشرة، مبنية بإطار AstraBash.
كل مثال في هذا المجلد نُفِّذ فعليًا على الإصدار الحالي قبل نشره.

## Requirements | المتطلبات

- Bash 4.0+ (Bash 5.0+ recommended) — أو Zsh 5.0+
- A clone of this repository (examples locate `astrabash.sh` relative to themselves — no install step needed)
- نسخة من هذا المستودع (الأمثلة تجد `astrabash.sh` بالنسبة لموقعها — لا حاجة لتثبيت)

## Run any example | تشغيل أي مثال

```bash
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
bash examples/hello/hello.sh
```

## The examples | الأمثلة

| Example | المثال | Modules used | الوحدات المستخدمة | What it teaches | ما يعلّمه |
|---|---|---|---|---|---|
| [hello](hello/) | مرحبًا | `str`, `fmt`, `log` | نفسها | Boot the framework, import modules, first function calls | إقلاع الإطار واستيراد الوحدات وأول الاستدعاءات |
| [backup-rotation](backup-rotation/) | دوران النسخ الاحتياطية | `file`, `log`, `fmt`, `str` | نفسها | Timestamped backups, sha256 verification, rotation policy | نسخ مؤقتة بالطوابع والتحقق بـ sha256 وسياسة الدوران |
| [parallel-batch](parallel-batch/) | دفعات متوازية | `task`, `log`, `fmt`, `str` | نفسها | Fan out N jobs at a time, collect per-task results | توزيع N مهمة معًا وجمع نتيجة كل مهمة |
| [cli-tool](cli-tool/) | أداة سطر أوامر | `cli`, `str`, `time`, `fmt` | نفسها | Flags, options, subcommands, auto `--help` | الأعلام والخيارات والأوامر الفرعية و--help التلقائي |

## Universal patterns used by every example | الأنماط المشتركة في كل مثال

1. **Self-locating bootstrap** | **التوطين الذاتي**:
   ```bash
   AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
   source "${AB_ROOT}/astrabash.sh" 2>/dev/null
   ```
   `BASH_SOURCE[0]` is the script's own path even when called through a symlink chain;
   `2>/dev/null` hides the boot banner without hiding real errors from your own code.
   `BASH_SOURCE[0]` هو مسار السكربت نفسه حتى عند الاستدعاء عبر روابط رمزية؛
   و`2>/dev/null` يخفي لافتة الإقلاع دون إخفاء أخطاء كودك أنت.

2. **Import only what you need** | **استورد ما تحتاجه فقط**:
   ```bash
   ab::import str fmt log
   ```
   Modules are lazy-loaded on first use; importing is cheap and explicit.
   الوحدات تُحمَّل عند أول استخدام؛ الاستيراد رخيص وصريح.

3. **Quote every expansion** | **اقتبس كل توسيع**: `"${var}"` always — spaces and globs stay safe.
   `"${var}"` دائمًا — الفراغات والأنماط تبقى آمنة.

## Verified facts (as of version 2.3.4) | حقائق موثقة (اعتبارًا من الإصدار 2.3.4)

- 46 modules, 995 exported functions — 46 وحدة و995 دالة مُصدَّرة
- 5 boot modes: `fast` (default), `scan`, `minimal`, `preload`, `ultra` — خمسة أنماط إقلاع
- 66 test files green before these examples were published — 66 ملف اختبار أخضر قبل نشر هذه الأمثلة
