<div dir="rtl">

# AstraBash

[![CI](https://github.com/Alqudimi/AstraBash/actions/workflows/ci.yml/badge.svg)](https://github.com/Alqudimi/AstraBash/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/Alqudimi/AstraBash/blob/main/LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/Alqudimi/AstraBash?style=social)](https://github.com/Alqudimi/AstraBash/stargazers)
[![GitHub issues](https://img.shields.io/github/issues/Alqudimi/AstraBash)](https://github.com/Alqudimi/AstraBash/issues)

**إطار عمل Bash: 92 وحدة و68 اختباراً وصفحات دليل وتوثيق وويكي**

Bash framework: 92 modules, 68 tests, man pages, docs, and wiki

> بناء وصيانة [Abdulaziz Mohammed Alqudimi](https://github.com/Alqudimi) — Alqudimi Technology · abodx1234freey@gmail.com

---

## جدول المحتويات

- [نظرة عامة](#نظرة-عامة)
- [الميزات الرئيسية](#الميزات-الرئيسية)
- [كيف يعمل](#كيف-يعمل)
- [البدء السريع](#البدء-السريع)
  - [المتطلبات](#المتطلبات)
  - [التثبيت](#التثبيت)
  - [الاستخدام](#الاستخدام)
- [بنية المشروع](#بنية-المشروع)
- [التوثيق](#التوثيق)
- [المساهمة](#المساهمة)
- [الأمان](#الأمان)
- [الترخيص](#الترخيص)
- [الدعم](#الدعم)

## نظرة عامة

AstraBash v2.3.0: a large Bash framework — 178 shell scripts across 92 modules, 68 tests, man pages, runtime library, dist packaging, and a 106-page docs + 40-page wiki.

**AstraBash** أحد مشاريع مجموعة [Alqudimi](https://github.com/Alqudimi?tab=repositories) — ذكاء اصطناعي، معالجة لغة عربية، أدوات مطورين، وهندسة قائمة على الأدلة. هذا المستودع يخدم مجال **devtools** وهو من نوع **cli**.

**التقنيات المستخدمة:** Bash · Linux

## الميزات الرئيسية

- 92 وحدة تغطي مهام الأتمتة الشائعة
- حزمة اختبارات من 68 ملفاً
- صفحات دليل man/ للأوامر
- مكتبة تشغيل runtime/ وحزم dist/
- توثيق 106 صفحات وويكي 40 صفحة

## كيف يعمل

A sourced framework: modules register functions, tests run via the harness, and man pages document the CLI. The dist/ folder packages releases.

## البدء السريع

### المتطلبات

- طرفية لينكس/ماك (bash)
- أدوات coreutils الأساسية

### التثبيت

```bash
git clone https://github.com/Alqudimi/AstraBash.git
cd AstraBash
chmod +x astra.sh 2>/dev/null || true
```

### الاستخدام

```bash
./astra.sh --help  # or source the framework
```

## بنية المشروع

| المسار | الغرض |
|---|---|
| `modules/` | 92 functional modules |
| `tests/` | 68 test files |
| `docs/` | 106 pages of documentation |
| `wiki/` | 40 pages of guides |
| `man/` | Manual pages |
| `runtime/` | Runtime library |
| `dist/` | Distribution packaging |

## التوثيق

| المستند | اللغة | الغرض |
|---|---|---|
| [README_AR.md](README_AR.md) | العربية | هذا الملف — الدليل العربي الشامل |
| [README.md](README.md) | English | Project overview in English |
| [docs/GUIDE_AR.md](docs/GUIDE_AR.md) | العربية | الدليل الكامل خطوة بخطوة |
| [docs/GUIDE.md](docs/GUIDE.md) | English | Complete step-by-step guide |
| [docs/FAQ.md](docs/FAQ.md) | عربي + English | الأسئلة الشائعة |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | عربي + English | حل المشاكل الشائعة |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | English | تصميم النظام |
| [docs/SETUP.md](docs/SETUP.md) | English | التهيئة التفصيلية |
| [CONTRIBUTING.md](CONTRIBUTING.md) | English | دليل المساهمة |
| [SECURITY.md](SECURITY.md) | English | سياسة الأمان |

## المساهمة

المساهمات مرحب بها! اقرأ [CONTRIBUTING.md](CONTRIBUTING.md) لمعرفة سير العمل والمعايير. نُقدّر بشكل خاص مساهمات التوثيق بالعربية والإنجليزية معاً.

1. اعمل Fork للمستودع
2. أنشئ فرعاً (`git checkout -b feature/amazing`)
3. ارفع تغييراتك (`git commit -m "إضافة: ميزة رائعة"`)
4. ادفع الفرع (`git push origin feature/amazing`)
5. افتح Pull Request

## الأمان

وجدت مشكلة أمنية؟ اقرأ [SECURITY.md](SECURITY.md) — أبلغ عنها بشكل خاص فقط، وليس عبر المشاكل العامة.

## الترخيص

مرخص بموجب **رخصة MIT** — راجع [LICENSE](LICENSE) للنص الكامل.

```
MIT License — Copyright (c) 2026 Abdulaziz Mohammed Alqudimi
```

## الدعم

- 📖 راجع [التوثيق](#التوثيق) و[الأسئلة الشائعة](docs/FAQ.md) أولاً
- 🐛 [افتح مشكلة](../../issues/new/choose) للأخطاء أو طلبات الميزات
- 📧 راسل المشرف: abodx1234freey@gmail.com
- ⭐ امنح المستودع نجمة إذا ساعدك

---

**[⬆ العودة للأعلى](#readme)**

صُنع بـ ❤️ بواسطة [Abdulaziz Mohammed Alqudimi](https://github.com/Alqudimi) · [Alqudimi Technology](https://github.com/Alqudimi)

</div>
