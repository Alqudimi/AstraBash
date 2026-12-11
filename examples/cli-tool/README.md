# cli-tool — a tiny multi-command CLI | أداة سطر أوامر مصغرة

Flags, options, subcommands and automatic `--help`/`--version` — in about 40 lines.
أعلام وخيارات وأوامر فرعية و`--help`/`--version` تلقائية — في نحو 40 سطرًا.

## Run | التشغيل

```bash
bash examples/cli-tool/tool.sh greet World
bash examples/cli-tool/tool.sh greet World --upper --count 3
bash examples/cli-tool/tool.sh now
bash examples/cli-tool/tool.sh --help
bash examples/cli-tool/tool.sh --version
```

## Expected output | الناتج المتوقع

```
$ bash examples/cli-tool/tool.sh greet World --upper --count 3
HELLO, WORLD! (ATTEMPT 1)
HELLO, WORLD! (ATTEMPT 2)
HELLO, WORLD! (ATTEMPT 3)

$ bash examples/cli-tool/tool.sh now
2026-12-11 03:12:10
```

`--help` prints the command list, flags and options table automatically;
`--version` prints `tool 1.0.0`. Both are registered by `ab::cli::init`.

يطبع `--help` قائمة الأوامر والأعلام تلقائيًا، و`--version` يطبع `tool 1.0.0`.
كلاهما يسجّله `ab::cli::init` دون كود منك.

## Verified functions used | الدوال المستخدمة (مُتحقق منها)

| Function | Signature | Notes | ملاحظات |
|---|---|---|---|
| `ab::cli::init` | `NAME VERSION DESC` | sets app identity + built-in `--help` / `--version` | هوية التطبيق والعلمان المدمجان |
| `ab::cli::add_flag` | `NAME SHORT LONG [DESC]` | boolean flag; read later with `ab::cli::has_flag NAME` | علم منطقي |
| `ab::cli::add_option` | `NAME SHORT LONG DEFAULT [DESC]` | value option; read with `ab::cli::get_option NAME` | خيار بقيمة وافتراضي |
| `ab::cli::add_command` | `NAME HANDLER [DESC]` | `HANDLER` is a shell function receiving positional args | الدالة تستقبل المواضع |
| `ab::cli::parse` | `"$@"` | fills flags/options/positionals from argv | تعبئة من وسيطات السكربت |
| `ab::cli::run` | — | dispatches `--help`/`--version`/command; prints help when no command | التوجيه النهائي |
| `ab::cli::has_flag` | `NAME` | rc 0 if the flag was passed | rc=0 إن مُرّر العلم |
| `ab::cli::get_option` | `NAME` | prints current value (default if absent) | يطبع القيمة الحالية |
| `ab::time::now` | — | `YYYY-MM-DD HH:MM:SS` via bash5 `printf '%(...)T'` | الوقت الحالي المقروء |

## Flow of a request | مسار الطلب

```
argv → ab::cli::parse "$@"        # classify tokens: flags / options / command / positionals
     → ab::cli::run               # --help? --version? else look up handler
        → cmd_greet "$positional" # your function runs with the positional args
```

`parse` يصنّف الرموز (أعلام/خيارات/أمر/مواضع)، و`run` يوجه للأوامر المدمجة أو يستدعي
دالتك بالمواضع المتبقية.

## Notes | ملاحظات

- Flag and option names use underscores (`add_option "max_size"`), the CLI accepts `--max_size` on the command line.
- `ab::cli::get_arg 0` returns the first positional argument (0-based).
- أسماء الأعلام بالشرطة السفلية تُقبل سطرِيًا كما هي، و`get_arg 0` يعيد أول وسيط موضعي (فهرسة صفرية).
