# Repository CI Gates

How this repository's own CI works — the three jobs, what each enforces,
and how to add code without turning the pipeline red. Everything here is
reproducible locally with no CI access.

**Version:** applies since 2.3.13 | **Workflow:** `.github/workflows/ci.yml`

---

## The Three Jobs

| Job | What it runs | What it proves |
|---|---|---|
| `lint` | `shellcheck -S warning --exclude=SC2034,SC1090,SC1091 runtime/*.sh modules/*/*.sh bin/ab astrabash.sh` | Shipped code has **zero** shellcheck findings at warning severity (with three documented exclusions) |
| `lint` | whole-repo `bash -n` loop | Every `*.sh` file in the repository parses |
| `test` | `bash tests/runner.sh` | All 70 test files pass (~1500 assertions) |
| `determinism` | `bash bin/ab build` + `git diff --exit-code -- generated/` | The committed `generated/` artifacts are byte-identical to a fresh build |
| `determinism` | `bash tests/integration/test_build_determinism.sh` | Two consecutive builds in a scratch root are byte-identical |

## Shellcheck Gate Policy

The gate is **blocking** at `-S warning` with exactly three exclusions.
Each exclusion is a documented design property, not a convenience:

| Code | Count | Why excluded |
|---|---|---|
| `SC2034` | ~584 | Namespace-style module variables (`_FMT_CYAN`, `AB_ERR_*`, ...) are API surface consumed dynamically across modules; shellcheck's per-file analysis cannot see that. |
| `SC1090` | 9 | Dynamic source paths (`source "${path}"`) are the framework's loader mechanism (`ab::import`, `generated/index.sh`). |
| `SC1091` | 26 | Same loader mechanism — "not following" is the correct static-analysis behavior for runtime-resolved paths. |

The only accepted exceptions to zero findings are inline
`# shellcheck disable=CODE` directives, each preceded by a comment that
records the rationale next to the code. Two parser facts matter when
writing directives:

1. A directive line must be **pure `key=value` pairs** — any prose after
   `disable=SC2086` triggers SC1125 ("Invalid key=value pair") and the
   directive is *ignored*. Put the rationale on a separate comment line.
2. Any comment starting with `# shellcheck` is parsed as a directive. A
   sentence like `# shellcheck cannot see through eval` is a syntax error
   (SC1073). Write `# the static analyzer cannot see through eval`.

## The `find -exec bash -n` Trap

The pre-2.3.13 workflow had a "syntax check" that never failed:

```bash
# BROKEN — reported success on every run:
find . -name "*.sh" -exec bash -n {{}} \;
```

Two independent bugs: `{{}}` resolves to `{<filename>}` (a nonexistent
file, so every `bash -n` failed with exit 127 — to stderr only), and
`find -exec ... \;` **does not propagate** the executed command's exit
status: `find` still exits 0 even when every invocation fails. Verified
empirically before the rewrite. The working form collects failures
explicitly:

```bash
status=0
while IFS= read -r -d '' f; do
  bash -n "${f}" || { echo "SYNTAX FAIL: ${f}"; status=1; }
done < <(find . -name "*.sh" -not -path "./.git/*" -print0)
exit ${status}
```

## Reproduce Every Gate Locally

```bash
# Job lint, step 1 (install shellcheck 0.10.0 or use your distro's package)
shellcheck -S warning --exclude=SC2034,SC1090,SC1091 \
  runtime/*.sh modules/*/*.sh bin/ab astrabash.sh
# expected: no output, exit 0

# Job lint, step 2
find . -name "*.sh" -not -path "./.git/*" -print0 \
  | while IFS= read -r -d '' f; do bash -n "${f}" || echo "FAIL: ${f}"; done
# expected: no FAIL lines

# Job test
bash tests/runner.sh
# expected: 70/70 files green

# Job determinism
bash bin/ab build && git diff --exit-code -- generated/
bash tests/integration/test_build_determinism.sh
```

## Adding Code Without Breaking the Gate

1. **New module functions**: quote every expansion you do not intend to
   split; if a variable must word-split (`cp ${flags}`), add a
   `# shellcheck disable=SC2086` directive with a one-line rationale.
2. **`local x="$(cmd)"` is forbidden in shipped code** — `local` masks the
   substitution's exit status (SC2155). Declare, then assign:
   `local x; x="$(cmd)"`. If the command can realistically fail, handle it
   explicitly (`|| printf ''` rescue, typed error, or rc propagation —
   see `docs/security/audit-log.md` (store TOCTOU guards) for the
   pattern).
3. **New `eval` uses**: an eval-assigned variable later read statically
   trips SC2154; silence it with a directive and say why the eval is safe
   (the `ab::arr` name gates are the reference pattern).
4. **Committed artifacts**: any change under `runtime/`, `modules/`, or
   `bin/` that affects the build requires `bash bin/ab build` and a
   commit of the regenerated `generated/` — the determinism job compares
   exactly that.

---

# بوابات CI للمستودع (النسخة العربية)

كيف يعمل CI هذا المستودع: ثلاث وظائف، ما تفرضه كل منها، وكيف تضيف كودًا
دون أن تُحمرّ الخط. كل شيء قابل لإعادة الإنتاج محليًا دون وصول إلى CI.

## الوظائف الثلاث

| الوظيفة | ما تشغّله | ما تثبته |
|---|---|---|
| `lint` | shellcheck على الكود المنشور | **صفر** ملاحظات عند مستوى warning (باستثناءات ثلاثة موثّقة) |
| `lint` | `bash -n` لكل ملفات الشل | كل ملف `*.sh` يُحلَّل بنجاح |
| `test` | `bash tests/runner.sh` | كل ملفات الاختبار السبعون تمر |
| `determinism` | `ab build` + `git diff` | `generated/` المرفوعة مطابقة بايتًا لبناء جديد |
| `determinism` | جناح الحتمية المعزول | بناءان متتاليان في مجلد منفصل متطابقان بايتًا |

## سياسة بوابة shellcheck

البوابة **حاجبة** عند `-S warning` مع ثلاثة استثناءات موثّقة فقط:

- `SC2034` (~584): متغيرات الوحدات بأسلوب النطاقات هي سطح API يُستهلك
  ديناميكيًا — تحليل shellcheck لكل ملف على حدة لا يراه.
- `SC1090`/`SC1091` (35): المصدر الديناميكي هو آلية التحميل نفسها
  (`ab::import`، `generated/index.sh`).

الاستثناء الوحيد المقبول: توجيه `# shellcheck disable=CODE` داخل الكود
مسبوقًا بتعليق يسجّل السبب. انتبه لمَعلقتين عند كتابة التوجيهات: سطر
التوجيه يجب أن يكون أزواج `key=value` فقط (أي نص بعده يُبطل التوجيه
SC1125)، وأي تعليق يبدأ بـ `# shellcheck` يُحلَّل كتوجيه — اكتب
«المحلّل الساكن» بدل ذلك في الجمل التفسيرية.

## قاعدة ذهبية للكود المنشور

`local x="$(cmd)"` ممنوعة: `local` يخفي رمز خروج الاستبدال (SC2155)
فيفشل الفحص بصمت. الصيغة الصحيحة: `local x; x="$(cmd)"` — وإن كان
الأمر قد يفعل فعليًا فتعامل معه صراحةً (`|| printf ''` أو خطأ مُنمّط
أو تمرير rc — انظر حراس TOCTOU في `docs/security/audit-log.md`).
