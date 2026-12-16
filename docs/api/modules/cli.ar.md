# cli — إطار واجهات سطر الأوامر

**[English](cli.md) | العربية**

وحدة `cli` بانية تصريحية لأدوات سطر الأوامر بـbash: سجّل الأوامر والأعلام
المنطقية والخيارات ذات القيم، حلّل `"$@"`، اقرأ النتائج، ووجّه إلى دوال
المعالجة — مع توليد تلقائي لـ`--help` و`--version` ومولّد إكمال bash.
بلا أدوات خارجية؛ يعمل على bash 4+ وbash 5 وzsh.

```bash
ab::import cli
```

> **ملاحظة الدقة (2026-12-17، AstraBash 2.3.22).** هذه الصفحة توثق واجهة
> `cli` **الحقيقية** — كل الدوال الـ**18** المصدَّرة، وكل مثال نُفِّذ قبل
> النشر (`scripts/verify_bench_cli_docs.sh`). كانت النسخة السابقة من هذه
> الصفحة توثق واجهة خيالية (`ab::cli::name` و`ab::cli::version` كمضبِطة
> و`ab::cli::description` و`ab::cli::usage` كتجاوز و`ab::cli::flag`
> و`ab::cli::option` و`ab::cli::arg` بسلاسل مواصفات `"--long|-s"`
> و`ab::cli::flag_set` و`ab::cli::get` و`ab::cli::get_or_default`
> و`ab::cli::arg_get` و`ab::cli::rest_args` و`ab::cli::rest_get`
> و`ab::cli::subcommand` و`ab::cli::dispatch` و`ab::cli::parse_or_exit`
> و`ab::cli::example`) — لا واحدة منها موجودة، والمحلل لا «يخرج بكود 2
> عند خطأ تحليل» أبدًا (لا أخطاء تحليل أصلًا: الأعلام المجهولة تُتجاهل
> بصمت). انظر قسم [«ما لا وجود له»](#ما-لا-وجود-له)
> و[تقرير تدقيق الدقة](../accuracy-audit.md).

> **كيف تقرأ هذه الصفحة — ثلاثة عقود يجب استيعابها أولًا.**
> (1) `ab::cli::init NAME VERSION DESC` تضبط بيانات التطبيق **وتسجّل**
> علمَي `help`/`version` المدمجين — الاختصاران `-h` و`-v` **محجوزان**
> ومموّتان إليهما حرفيًا. (2) `parse` بلا نمط خطأ: تتجاهل الأعلام المجهولة
> بصمت ولا تخرج أبدًا — التحقق عملك أنت. (3) `run` توجّه باستدعاء دالة
> معالجتك بـ**كل الوسائط الموضعية** (وسيط واحد سلسلة فارغة بالضبط حين لا
> توجد)؛ وتُقرأ الأعلام/الخيارات داخل المعالج بـ`get_flag`/`get_option`
> بعد أن ملأها `parse`.

---

## بداية سريعة

أداة كاملة قابلة للنسخ والتشغيل مع أمر فرعي:

```bash
#!/usr/bin/env bash
set -euo pipefail
source /path/to/astrabash.sh        # عدّل المسار إلى نسختك
ab::import cli

cmd_greet() {                        # المعالج: يستقبل الوسائط الموضعية
  local who="${1:-world}"
  local word
  word="$(ab::cli::get_option greeting)"
  [[ -z "${word}" ]] && word="Hello"
  if ab::cli::has_flag color; then
    printf '%s, %s!\n' "${word}" "${who}"
  else
    printf '%s, %s.\n' "${word}" "${who}"
  fi
}

cmd_version() { ab::cli::version; }  # بيانات مدمجة، يطبعها المعالج

ab::cli::init "hello" "1.2.0" "Greets people"
ab::cli::add_flag   "color"    -c  --color    "Add enthusiasm"
ab::cli::add_option "greeting" ""  --greeting "" "Custom greeting word"
ab::cli::add_command "greet"   cmd_greet    "Greet someone"
ab::cli::add_command "version" cmd_version  "Print the tool version"

ab::cli::parse --color --greeting Hi greet AstraBash
ab::cli::run
# → Hi, AstraBash!        (المعالج رأى الموضعي "AstraBash" والخيار --greeting Hi)
```

الأداة نفسها تجيب `--version` (علم مدمج، بلا معالج) و`--help`:

```bash
ab::cli::parse --version; ab::cli::run
# hello v1.2.0
ab::cli::parse --help; ab::cli::run
#
# hello — Greets people
#
# Usage: hello [command] [flags] [options]
#
# Commands:
#   greet                  Greet someone
#   version                Print the tool version
#
# Flags:
#   -h     --help                Show help and exit
#   -c     --color               Add enthusiasm
#   -v     --version             Show version and exit
#
# Options:
#        --greeting            Custom greeting word (default: )
```

---

## الواجهة الأساسية

### إعداد التطبيق — `ab::cli::init NAME [VERSION] [DESCRIPTION]`

تخزن بيانات التطبيق وتسجّل علمين منطقيين مدمجين:

| العلم | الاختصار | الطويل | أثره على `run` |
|---|---|---|---|
| `help` | `-h` | `--help` | يطبع شاشة المساعدة ويعيد 0 |
| `version` | `-v` | `--version` | يطبع `NAME vVERSION` ويعيد 0 |

```bash
ab::cli::init "deploy" "2.1.0" "Deploys applications"
```

> **`-h` و`-v` محجوزان.** المحلل مموّر بحرفية على `-h`/`--help` لعلم
> `help` وعلى `-v`/`--version` لعلم `version` **قبل** النظر إلى أعلامك
> المسجلة — علم مستخدم سُجّل بالاختصار `-v` لا يمكن تفعيله بـ`-v` مجردة
> (صيغته الطويلة تعمل). اختبارات الإطار نفسه تختار `-V` لأعلام
> «verbose» للمستخدم؛ افعل مثلها.

### التسجيل

| الدالة | التوقيع | ملاحظات |
|---|---|---|
| `ab::cli::add_command` | `NAME HANDLER [DESCRIPTION]` | HANDLER اسم دالة؛ أول رمز مطابق في `parse` يصبح الأمر الفرعي |
| `ab::cli::add_flag` | `NAME [SHORT] [LONG] [DESCRIPTION]` | منطقي، يبدأ بـ`0`، يُضبط `1` عند حضوره |
| `ab::cli::add_option` | `NAME [SHORT] [LONG] [DEFAULT] [DESCRIPTION]` | يأخذ قيمة؛ يبدأ بالافتراضي |
| `ab::cli::add_arg` | `NAME DESCRIPTION [REQUIRED]` | **لا عملية** — الموضعيات تُلتقط تلقائيًا؛ بقيت حتى لا تنكسر السكربتات المستدعية |

```bash
ab::cli::add_command "status" cmd_status "Check deployment status"
ab::cli::add_flag   "verbose" -V --verbose "Enable verbose output"
ab::cli::add_option "output"  -o --output  "" "Output file path"
ab::cli::add_arg    "ENVIRONMENT" "Target environment"    # غير مؤذية، بلا أثر
```

### التحليل — `ab::cli::parse [ARGS…]`

تحلل الوسائط إلى حالة الوحدة. الدلالات، كلها مُتحقَّق منها:

1. **تعيد الضبط أولًا.** كل استدعاء `parse` يرجع الأعلام كلها إلى `0`
   والخيارات إلى افتراضياتها — آمن استدعاؤه مرارًا.
2. **المدمجات أولًا.** `-h`/`--help` تضبطان علم `help`؛ `-v`/`--version`
   تضبطان علم `version` (مموّتان حرفيًا، انظر ملاحظة المحجوز).
3. **الخيارات الطويلة** تقبل الصيغتين: `--output out.txt` (تبتلع الرمز
   التالي) و`--output=out.txt`.
4. **الخيارات تبتلع عميًا.** `--output --verbose` تضبط `output="--verbose"`
   وتترك `verbose` على `0` — الرمز التالي يؤخذ قيمةً حتى لو بدأ كعلم.
5. **عناقيد الاختصارات** تُعالج حرفًا حرفًا عبر البحث العام عن الأعلام:
   `-cv` تفعّل كل علم مسجل يطابق اختصارًا حرفًا. `-h`/`-v` المجردتان
   مموّتان للمدمجين (البند 2)، لكن **داخل العنقود** هذان الحرفان يمرّان
   عبر البحث العام نفسه كأعلامك — فقد يطابق حرف `-v` علمك المختصر بـ`-v`
   أو المدمج `version` حسب الترتيب الداخلي. تجنب اختصاري `-h`/`-v`
   تمامًا (القاعدة الذهبية 1).
6. **الأعلام المجهولة تُتجاهل بصمت** — لا خطأ تحليل ولا كود خروج 2.
7. **أول رمز غير علمي يطابق أمرًا مسجلًا** يصبح الأمر الفرعي
   (`get_command`)؛ وكل رمز غير علمي آخر موضعي.

```bash
ab::cli::add_flag "verbose" -V --verbose "V"
ab::cli::add_option "output" -o --output "" "O"
ab::cli::parse --verbose --output=result.txt extra.txt
ab::cli::get_flag verbose     # → 1
ab::cli::get_option output    # → result.txt
ab::cli::get_arg 0            # → extra.txt

ab::cli::parse --output --verbose   # البلع الأعمى:
ab::cli::get_option output    # → --verbose
ab::cli::get_flag verbose     # → 0

ab::cli::parse --no-such-flag xyz   # علم مجهول مُتجاهَل:
ab::cli::get_arg 0            # → xyz
```

### القارئات

| الدالة | تعيد |
|---|---|
| `ab::cli::get_flag NAME` | قيمة العلم: `0` أو `1` (فارغة إن لم يُسجَّل NAME) |
| `ab::cli::has_flag NAME` | rc 0 فقط حين قيمة العلم `1` |
| `ab::cli::get_option NAME` | قيمة الخيار (افتراضيه إن لم يُعطَ على سطر الأوامر) |
| `ab::cli::get_arg [INDEX]` | الموضعي عند INDEX (الافتراضي `0`)؛ سلسلة فارغة عند الغياب |
| `ab::cli::get_command` | اسم الأمر الفرعي المُحلَّل (`""` إن لم يوجد) |

```bash
ab::cli::parse --verbose greet world
ab::cli::get_command           # → greet
ab::cli::get_arg               # → world        (الفهرس 0 هو الافتراضي)
ab::cli::get_arg 1             # → (فارغ)
ab::cli::has_flag verbose && echo "verbose on"
ab::cli::has_flag help || echo "no --help"
```

### التوجيه — `ab::cli::run`

المشغّل، بترتيب أولوية دقيق:

1. علم `help` مضبوط → `ab::cli::help`، rc 0
2. علم `version` مضبوط → `ab::cli::version`، rc 0
3. لا أمر فرعي مُحلَّل → `ab::cli::help`، rc 0
4. وإلا → استدعاء المعالج المسجل بـ**كل الموضعيات**:

```bash
handler() { echo "argc=$# args=[$*]"; }
ab::cli::add_command "go" handler "g"
ab::cli::parse go; ab::cli::run        # → argc=1 args=[]      (وسيط فارغ واحد!)
ab::cli::parse go a b; ab::cli::run    # → argc=2 args=[a b]

ab::cli::parse --help; ab::cli::run    # → شاشة المساعدة، rc 0
ab::cli::parse --version; ab::cli::run # → tool v1.0.0
ab::cli::parse; ab::cli::run           # → شاشة المساعدة، rc 0 (لا أمر فرعي)
```

> **الوسيط الفارغ الواحد** عند غياب الموضعيات يأتي من توسعة
> `"${_AB_CLI_POSITIONAL[@]:-}"`. اكتب معالجات تتسامح مع وسيط أول فارغ
> (`local who="${1:-world}"`)، أو افحص `ab::cli::get_command` بنفسك قبل
> استدعاء `run`.

### المساعدة والاستخدام والإصدار والأخطاء

```bash
ab::cli::init "deploy" "2.1.0" "Deploys applications"
ab::cli::add_flag "verbose" -v --verbose "Enable verbose output"
ab::cli::add_option "output" -o --output "" "Output file"
status_cmd() { echo "status!"; }
ab::cli::add_command "status" status_cmd "Check deployment status"
ab::cli::add_command "push"  status_cmd "Push artifacts"
ab::cli::help
```

المخرَج (الصيغة الحرفية):

```

deploy — Deploys applications

Usage: deploy [command] [flags] [options]

Commands:
  push                  Push artifacts
  status                Check deployment status

Flags:
  -h     --help                Show help and exit
  -v     --verbose             Enable verbose output
  -v     --version             Show version and exit

Options:
  -o     --output              Output file (default: )

```

أقسام Commands وFlags وOptions تظهر فقط عند عدم فراغها؛ والإدخالات
مرتبة بالاسم؛ وعمود `-v` يعرض الاختصار المسجل (علم المستخدم وعلم
version المدمج كلاهما يدّعي `-v` هنا — سبب آخر لعدم إعادة استخدامه).

```bash
ab::cli::usage      # → Usage: deploy [command] [flags]
                    #   Run "deploy --help" for details.
ab::cli::version    # → deploy v2.1.0

ab::cli::error "something broke"        # على stderr: Error: something broke
                                        #             Run "deploy --help" for usage.
echo "rc=$?"        # → rc=1
```

### إكمال bash — `ab::cli::complete` / `ab::cli::complete_install`

`complete` ترشّح أسماء الأوامر المسجلة بالبادئة `${COMP_WORDS[COMP_CWORD]}`
وتملأ `COMPREPLY` (rc 0 دائمًا — آمنة تحت `set -e` حتى بلا مطابقة). بالبادئة
الفارغة تطابق كل أمر مسجل، بترتيب الخريطة الداخلية (غير مرتبة).
`complete_install` تطبع المقتطف الرباعي الأسطر الذي يوصله بـbash:

```bash
ab::cli::complete_install
# complete -F _ab_cli_deploy deploy
# _ab_cli_deploy() {
#   ab::cli::complete
# }

# استخدام حي داخل دالة الإكمال:
COMP_WORDS=(dep st); COMP_CWORD=1; ab::cli::complete
echo "${COMPREPLY[*]}"    # → status   (مرشَّح بالبادئة)
```

قيّم المقتطف (عادة من `~/.bashrc`):
`eval "$(mytool_complete_install 2>/dev/null)"` — أو الصق الأسطر الأربعة
مباشرةً مستبدلًا اسم الدالة.

---

## مثال كامل قابل للتشغيل — أداة متعددة الأوامر

```bash
#!/usr/bin/env bash
# deploy.sh — شغّلها بـ: bash deploy.sh --env production push app.tar
set -euo pipefail
source /path/to/astrabash.sh
ab::import cli

do_push() {
  local artifact="${1:-}"
  local env
  env="$(ab::cli::get_option env)"
  if ab::cli::has_flag dry-run; then
    echo "[dry-run] would push ${artifact} to ${env}"
  else
    echo "pushing ${artifact} to ${env}"
  fi
}

do_status() {
  if ab::cli::has_flag verbose; then
    echo "verbose status report"
  else
    echo "status: ok"
  fi
}

ab::cli::init "deploy" "2.1.0" "Deploys applications"
ab::cli::add_flag   "dry-run" "" --dry-run "Show what would happen"
ab::cli::add_flag   "verbose" "" --verbose "More output"
ab::cli::add_option "env"     "" --env "" "Target environment"
ab::cli::add_command "push"   do_push   "Push an artifact"
ab::cli::add_command "status" do_status "Check status"

ab::cli::parse --env production --dry-run push app.tar
ab::cli::run
# → [dry-run] would push app.tar to production
```

## مثال كامل قابل للتشغيل — اختبار عقد واجهتك

```bash
#!/usr/bin/env bash
# test_deploy_cli.sh — أزواج parse/run رخيصة الاختبار داخل العملية
set -euo pipefail
source /path/to/astrabash.sh
ab::import cli assert

# (سجّل الأوامر نفسها كما في deploy.sh أعلاه — أو مصدرها)
ab::cli::init "deploy" "2.1.0" "test harness"
do_push() { echo "push:${1:-}:$(ab::cli::get_option env)"; }
ab::cli::add_command "push" do_push "p"
ab::cli::add_option "env" "" --env "" "Target environment"

ab::assert::suite_begin "deploy CLI"

ab::cli::parse --env prod push pkg.tar
out="$(ab::cli::run)"
ab::assert::output_contains "push passes env and artifact" "push:pkg.tar:prod" echo "${out}"

ab::cli::parse --help
ab::assert::true "help exits 0" ab::cli::run

ab::cli::parse
ab::assert::true "no subcommand prints help, rc 0" ab::cli::run

ab::assert::suite_end
ab::assert::report
```

---

## القواعد الذهبية

1. **لا تسجّل اختصاري `-h` أو `-v` أبدًا.** هما محجوزان للمدمجين، و`-v`
   المجردة ستضبط `version` دائمًا لا علمك. استخدم `-V` أو `-H` أو أعلامًا
   طويلة فقط (`"" --verbose`).
2. **الخيارات تبتلع الرمز التالي عميًا.** `--env --dry-run` تضبط
   `env="--dry-run"`؛ ولا يوجد خطأ «قيمة مفقودة». تحقق من القيمة داخل
   معالجك.
3. **`parse` لا تفشل أبدًا.** الأعلام المجهولة تُتجاهل والرموز البادئة
   المجهولة تصبح موضعيات — إن احتجت تحققًا صارمًا فافحص `get_command`
   والموضعيات بنفسك بعد التحليل.
4. **المعالجات تستقبل وسيطًا فارغًا واحدًا عند غياب الموضعيات** — اكتب
   معالجات بأسلوب `"${1:-default}"` أو احرس قبل `run`.
5. **استدعِ `parse` مرة واحدة قبل قراءة الحالة** — كل `parse` تعيد ضبط
   الأعلام والخيارات، فتتابعات `parse → get_flag → parse` تكذب عليك.
6. **`run` ليست معاد الدخول لكل أمر فرعي.** إنها توجه *أول* أمر فرعي
   مُحلَّل بكل الموضعيات؛ التحليل المتداخل للأوامر الفرعية داخل معالج
   يعني إعادة إعداد بأسلوب `ab::cli::init` من جديد في ذلك المعالج (نمط
   متقدم — فضّل مجموعات أوامر مسطّحة).

---

## ما لا وجود له

هذه الأسماء تظهر في أمثلة قديمة ومقتطفات مولّدة من نماذج الذكاء
الاصطناعي. هي **ليست جزءًا من الإطار** — استدعاء أي منها يفشل. البديل
المُتحقَّق منه بين قوسين:

| الشبحية | الواقع |
|---|---|
| `ab::cli::name "tool"` | `ab::cli::init "tool" "1.0.0" "desc"` (استدعاء واحد يضبط الاسم/الإصدار/الوصف) |
| `ab::cli::version "1.0.0"` كمضبِطة | مرّر الإصدار إلى `ab::cli::init`؛ و`ab::cli::version` *تطبع* القيمة |
| `ab::cli::description "text"` | الوسيط الثالث لـ`ab::cli::init` |
| `ab::cli::usage "STRING"` كمضبِطة | `ab::cli::usage` بلا وسائط و*تطبع* سطر الاستخدام |
| `ab::cli::flag "--verbose\|-v" "desc"` | `ab::cli::add_flag verbose -v --verbose "desc"` (الاسم ثم الاختصار ثم الطويل ثم الوصف — لا سلاسل `\|`) |
| `ab::cli::option "--out\|-o" "desc" "META"` | `ab::cli::add_option out -o --out "default" "desc"` |
| `ab::cli::arg "NAME" "desc" "required"` | `ab::cli::add_arg` لا عملية — الموضعيات تُلتقط تلقائيًا إلى `get_arg N` |
| `ab::cli::rest_args` / `ab::cli::rest_get` | كل الموضعيات اللاحقة موجودة سلفًا في `_AB_CLI_POSITIONAL` — اقرأها بـ`ab::cli::get_arg 1` ثم `get_arg 2`… |
| `ab::cli::flag_set "--verbose"` | `ab::cli::has_flag verbose` (سجّل بالاسم واسأل بالاسم، بلا شرطات) |
| `ab::cli::get "--output"` | `ab::cli::get_option output` |
| `ab::cli::get_or_default SPEC DEFAULT` | `v="$(ab::cli::get_option output)"; v="${v:-default}"` — لكن انتبه: `get_option` تعيد الافتراضي المسجل سلفًا |
| `ab::cli::arg_get "NAME"` | `ab::cli::get_arg 0` (الموضعي بالفهرس لا بالاسم المعلن) |
| `ab::cli::subcommand NAME DESC HANDLER` | `ab::cli::add_command NAME HANDLER DESC` |
| `ab::cli::dispatch` | `ab::cli::run` |
| `ab::cli::parse_or_exit` | غير موجودة — `parse` لا تخرج أبدًا؛ تحقق بعد التحليل |
| `ab::cli::example "cmd line"` | لا قسم أمثلة — ضع أمثلة الاستخدام في مساعدتك أو README |

انظر [تقرير تدقيق الدقة](../accuracy-audit.md) للمنهجية.

---

## انظر أيضًا

- [وحدة assert](assert.md) — اختبر عقد واجهتك بالإطار نفسه
- [وحدة log](log.md) — تسجيل منظّم لمخرَجات أداتك
- [دليل نماذج الذكاء الاصطناعي](../../for-ai-models.md) — كيف تكتب النماذج واجهات AstraBash
- [فهرس مرجع الـAPI](../index.md)
