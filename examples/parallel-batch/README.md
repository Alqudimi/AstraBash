# parallel-batch — process many items N at a time | معالجة متوازية

Two patterns for concurrent work: `run_pool` (fan out a list) and explicit `run_async` + `wait_all` (collect per-task results).
نمطان للعمل المتوازي: `run_pool` لتوزيع قائمة، و`run_async` + `wait_all` لجمع نتيجة كل مهمة.

## Run | التشغيل

```bash
bash examples/parallel-batch/parallel.sh      # concurrency 4
bash examples/parallel-batch/parallel.sh 8    # concurrency 8
```

## Expected output | الناتج المتوقع

```
2026-12-11T03:11:12 INFO Pattern A: run_pool — 8 items, concurrency 4
2026-12-11T03:11:13 INFO run_pool: all items succeeded
2026-12-11T03:11:13 INFO Pattern B: run_async + wait_all — 3 distinct jobs

Results:
  task_9   status=done    exit=0   output=user=z
  task_10  status=done    exit=0   output=100000
  task_11  status=failed  exit=3   output=
2026-12-11T03:11:13 INFO done — demo complete.
```

## Verified functions used | الدوال المستخدمة (مُتحقق منها)

| Function | Signature | Notes | ملاحظات |
|---|---|---|---|
| `ab::task::run_pool` | `CONCURRENCY CMD [ARGS...] < lines` | reads stdin line-by-line, appends each line as the **last argument** of CMD, keeps N in flight | سطر لكل استدعاء، السطر آخر وسيط |
| `ab::task::run_async` | `[--label L] [--done FN] [--fail FN] CMD ARGS...` | runs in background (output captured to files), prints task id | خلفي مع التقاط المخرجات، يطبع المعرف |
| `ab::task::wait_all` | — | blocks until every task of this shell finished; rc reflects failures | ينتظر الجميع، rc يعكس الفشل |
| `ab::task::status` | `TASK_ID` | `running` / `done` / `failed` / `cancelled` | حالة المهمة |
| `ab::task::exit_code` | `TASK_ID` | numeric exit code after completion | رمز الخروج |
| `ab::task::output` | `TASK_ID [stdout\|stderr]` | captured stream of that task | مخرجات المهمة |

## Why task ids are safe to capture with `$()` | لماذا التقاط المعرف بـ `$()` آمن

`TID="$(ab::task::run_async ...)"` executes inside a command-substitution subshell.
Earlier versions kept the id counter in memory, so **every** task minted the same id
`task_1` and their status/output files collided. Since v2.3.4 the counter is
file-backed (per-shell tmpdir), so ids are unique across subshells — the regression
test `tests/modules/test_task.sh → "Unique task IDs"` guards this forever.

النمط `TID="$(...)"` يعمل داخل subshell، وكان العدّاد سابقًا في الذاكرة فتصادمت كل
المعرفات على `task_1`. اعتبارًا من 2.3.4 العدّاد ملفي داخل tmpdir خاص بكل شل،
فالمعرفات فريدة دائمًا — واختبار الانحدار يحرس ذلك.

## Worker function rules | قواعد دالة العامل

1. A worker runs in a **background subshell** — plain functions are visible, but it cannot mutate your shell's variables.
2. Print results to stdout (captured by `ab::task::output`), diagnostics to stderr.
3. Never rely on `$$` for identity inside workers — each subshell has its own `BASHPID` (the example prints `${BASHPID}` to prove it).

1. العامل يعمل في **subshell خلفي** — يرى الدوال لكنه لا يعدّل متغيرات الشل الأب.
2. اطبع النتائج إلى stdout (يُلتقط بـ `ab::task::output`) والفحوصات إلى stderr.
3. لا تعتمد على `$$` للهوية داخل العامل — لكل subshell `BASHPID` خاص (المثال يطبعه).
