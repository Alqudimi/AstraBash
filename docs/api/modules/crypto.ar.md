# crypto — التجزئة والتواقيع والتشفير وكلمات المرور والبيانات العشوائية

توفّر وحدة `crypto` تجزئة محمولة، ومجاميع تحقق للملفات، وتوقيع HMAC، وتشفير AES-256، وفحص حمولات JWT، واشتقاق كلمات المرور PBKDF2/bcrypt، وتوليد البيانات العشوائية — كل ذلك دون مغادرة bash.

> **ملاحظة الدقة (2026-12-18، أُعيد بناء الصفحة على واجهة v2.3.24 الحقيقية):** كل دالة وتوقيع وهضم وكود خروج ومثال أدناه نُفِّذ على الإطار الحقيقي قبل النشر (المتحقق: `scripts/verify_crypto_clipboard_docs.sh`). الدوال الثماني الموثقة سابقًا قبل 2.3.24 (`sha256_file` و`base64url_encode` و`checksum_file` و`verify_file` و`checksum_dir` و`random_alphanumeric` و`random_int` و`constant_time_eq`) **غير موجودة أصلًا** — الصفحة توثّق الآن الواجهة الحقيقية ذات 19 دالة، مع وصفات مُنفَّذة للاحتياجات المفقودة.

```bash
ab::import crypto
```

**الاختيار الآلي للخلفية** — الوحدة تختار أفضل أداة متاحة لكل دالة، بهذا الترتيب:

| عائلة الدوال | الخلفيات بالترتيب | تتطلب |
| --- | --- | --- |
| `sha256` | سجل القدرات (`sha256sum`، `shasum -a 256`، `openssl`، python3، شل صِرف) | أي واحدة |
| `sha1` / `md5` | سجل القدرات (`sha1sum`/`md5sum`، `openssl`، python3، `shasum`، `md5`) | أي واحدة |
| `sha512` | `sha512sum` ← `openssl dgst -sha512` ← python3 | أي واحدة |
| `hmac_sha256` | `openssl dgst -sha256 -hmac` ← python3 `hmac` | أي واحدة |
| `hash_file` / `verify_hash` | `sha256sum`/`sha1sum`/`md5sum` ← `openssl dgst` | أي واحدة |
| `base64_encode` / `base64_decode` | سجل القدرات (`base64`، `openssl base64`، python3، شل صِرف) | أي واحدة |
| `random_bytes` / `random_hex` | `openssl rand` ← `/dev/urandom` (`dd`+`od`) | أي واحدة |
| `uuid` | `/proc/sys/kernel/random/uuid` ← `uuidgen` ← python3 ← بديل `random_hex` | أي واحدة |
| `encrypt_aes` / `decrypt_aes` | `openssl enc -aes-256-cbc -pbkdf2` (إلزامي) | openssl |
| `jwt_decode` | `base64 -d` ← `openssl base64 -d` | أي واحدة |
| `pbkdf2` | python3 `hashlib.pbkdf2_hmac` (إلزامي) | python3 |
| `bcrypt_hash` / `bcrypt_verify` | مكتبة python3 `bcrypt` ← بديل sha256 (التجزئة فقط) | python3 |

---

## جرد الدوال (19 دالة عامة)

| الدالة | التوقيع | تُعيد | الخروج |
| --- | --- | --- | --- |
| `ab::crypto::sha256` | `STRING` | 64 محرفًا سداسيًا عشريًا صغيرًا | 0، أو `ERR_UNSUPPORTED` بلا خلفية |
| `ab::crypto::sha1` | `STRING` | 40 محرفًا سداسيًا | 0، أو `ERR_UNSUPPORTED` |
| `ab::crypto::md5` | `STRING` | 32 محرفًا سداسيًا | 0، أو `ERR_UNSUPPORTED` |
| `ab::crypto::sha512` | `STRING` | 128 محرفًا سداسيًا | 0، أو `ERR_UNSUPPORTED` |
| `ab::crypto::hmac_sha256` | `MESSAGE KEY` | 64 محرفًا سداسيًا | 0، أو `ERR_UNSUPPORTED` |
| `ab::crypto::hash_file` | `PATH [ALGORITHM=sha256]` | هضم الملف سداسيًا | 0، أو `ERR_FILE_NOT_FOUND` |
| `ab::crypto::verify_hash` | `PATH EXPECTED [ALGORITHM=sha256]` | لا شيء | 0 تطابق / 1 عدم تطابق أو ملف مفقود |
| `ab::crypto::base64_encode` | `STRING` | نص base64 | 0 |
| `ab::crypto::base64_decode` | `STRING` | البايتات الأصلية | 0 |
| `ab::crypto::random_bytes` | `[N=16]` | **N بايت خام** (ثنائي، ليس hex) | 0 |
| `ab::crypto::random_hex` | `[N=32]` | N محرفًا سداسيًا صغيرًا (N/2 بايت إنتروبيا) | 0 |
| `ab::crypto::random_string` | `[LENGTH=32] [CHARS]` | LENGTH محرفًا من CHARS | 0 |
| `ab::crypto::uuid` | — | سلسلة UUID v4 | 0 |
| `ab::crypto::encrypt_aes` | `PLAINTEXT PASSPHRASE` | شيفرة base64 بسطر واحد | 0، أو `ERR_CMD_NOT_FOUND` بلا openssl |
| `ab::crypto::decrypt_aes` | `CIPHERTEXT PASSPHRASE` | النص الصريح | 0، أو 1 على عبارة خاطئة/مدخل تالف |
| `ab::crypto::jwt_decode` | `TOKEN [PART=payload]` | قسم JSON المفكوك | 0 |
| `ab::crypto::pbkdf2` | `PASSWORD [SALT] [ITERATIONS=100000]` | 64 محرفًا سداسيًا | 0، `ERR_CMD_NOT_FOUND` بلا python3، `ERR_INVALID_ARGS` إن لم تكن ITERATIONS عددًا صحيحًا موجبًا |
| `ab::crypto::bcrypt_hash` | `PASSWORD` | سلسلة bcrypt بصيغة `$2b$…`، أو بديل `sha256:$<salt>$<64hex>` | 0، `ERR_CMD_NOT_FOUND` بلا python3 |
| `ab::crypto::bcrypt_verify` | `PASSWORD HASH` | لا شيء | 0 صحيح / 1 خاطئ، أو دائمًا 1 بلا مكتبة bcrypt |

لا وجود إطلاقًا لـ `sha256_file` أو `checksum_file` أو `checksum_dir` أو `verify_file` أو `base64url_encode` أو `random_alphanumeric` أو `random_int` أو `constant_time_eq` في هذه الوحدة. الدوال الحقيقية والوصفات المنفَّذة أدناه تغطي حالات الاستخدام تلك (قسم **وصفات — انسخ وشغّل** بالأسفل).

---

## تجزئة السلاسل

### `ab::crypto::sha256 STRING`

هضم SHA-256 لسلسلة، 64 محرفًا سداسيًا صغيرًا. تُجزَّأ السلسلة **دون أي سطر جديد لاحق** (`printf '%s'`):

```bash
ab::crypto::sha256 "hello world"
# → b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9

ab::crypto::sha256 "hello"
# → 2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824
```

### `ab::crypto::sha1 STRING`

هضم SHA-1، 40 محرفًا سداسيًا (للاستخدامات غير الأمنية فقط):

```bash
ab::crypto::sha1 "hello"
# → aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d
```

عندما لا يملك سجل القدرات أي خلفية `hash_sha1`، ترمي الدالة `ERR_UNSUPPORTED: No sha1 backend` وتخرج بـ 1 (آمنة تحت `set -e`):

```bash
ab::registry::set_capability hash_sha1 none
ab::crypto::sha1 "x" 2>/dev/null   # → خروج 1، [ERROR] ERR_UNSUPPORTED: No sha1 backend
```

### `ab::crypto::md5 STRING`

هضم MD5، 32 محرفًا سداسيًا. **ليس للأغراض الأمنية** — مناسب لمفاتيح الكاش:

```bash
ab::crypto::md5 "hello"
# → 5d41402abc4b2a76b9719d911017c592

CACHE_KEY="$(ab::crypto::md5 "user:${USER_ID}:profile")"
```

العقد نفسه: `ERR_UNSUPPORTED: No md5 backend` عند انعدام الخلفية.

### `ab::crypto::sha512 STRING`

هضم SHA-512، 128 محرفًا سداسيًا:

```bash
ab::crypto::sha512 "hello"
# → 9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca7
#   2323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043
```

---

## تجزئة الملفات

### `ab::crypto::hash_file PATH [ALGORITHM=sha256]`

هضم **محتوى ملف**. الخوارزميات المدعومة: `sha256` (الافتراضي)، `sha1`، `md5` — هذه الثلاثة حصرًا.

```bash
printf 'hello\n' > /tmp/ab_doc_file.txt
ab::crypto::hash_file /tmp/ab_doc_file.txt          # sha256 افتراضيًا
# → 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03
ab::crypto::hash_file /tmp/ab_doc_file.txt sha1     # → f572d396fae9206628714fb2ce00f72e94f2258f
ab::crypto::hash_file /tmp/ab_doc_file.txt md5      # → b1946ac92492d2347c6235b4d2611184
```

عقود تعتمد عليها:

- **الملف المفقود** يرمي `ERR_FILE_NOT_FOUND` ويخرج بـ 1 — والمسار آمن تحت `set -e` (لا يُسقط سكربت المستدعي صامتًا):

  ```bash
  ab::crypto::hash_file /no/such/file 2>/dev/null   # → خروج 1
  ```

- خوارزمية `sha512` **غير مدعومة للملفات** (تُتجاهل بصمت وتنتج مخرجًا فارغًا) — استخدم `sha256` أو `sha1` أو `md5` للملفات.
- الهضم يغطي البايتات الخام للملف، والسطر الجديد اللاحق مشمول (`hello\n` يختلف عن `hello`).

### `ab::crypto::verify_hash PATH EXPECTED [ALGORITHM=sha256]`

مقارنة هضم ملف مع سلسلة سداسية متوقعة. **عقد كود الخروج: 0 = تطابق، 1 = عدم تطابق أو ملف مفقود** (لا يُسقط المستدعي أبدًا تحت `set -e`):

```bash
H="$(ab::crypto::hash_file /tmp/ab_doc_file.txt)"
ab::crypto::verify_hash /tmp/ab_doc_file.txt "${H}" && echo "intact"
# → intact
ab::crypto::verify_hash /tmp/ab_doc_file.txt "0000wrong" || echo "corrupted"
# → corrupted
ab::crypto::verify_hash /missing/file "${H}" || echo "not found (exit 1)"
# → not found (exit 1)
```

---

## HMAC

### `ab::crypto::hmac_sha256 MESSAGE KEY`

HMAC-SHA256 للرسالة MESSAGE بمفتاح KEY. ترتيب الوسائط **الرسالة أولًا، المفتاح ثانيًا**. الهضم متطابق عبر الخلفيات (كلٌّ من openssl وpython3 يحسب HMAC-SHA256 على البايتات الخام)، فالقيم المحتوية على اقتباسات أو فواصل منقوطة أو مائل عكسي أو يونيكود مدخلات آمنة. منذ 2.3.23 يمرّر فرع python القيمتين عبر متغيري البيئة `AB_CRYPTO_HMAC_KEY` / `AB_CRYPTO_HMAC_MSG` ولا يقحمهما أبدًا داخل مصدر بايثون.

```bash
ab::crypto::hmac_sha256 "hello" "k1"
# → 958a91d085768abe7198288c5e5b2e19398498ed33e20d8353ec2cf5cbd33729

SIG="$(ab::crypto::hmac_sha256 "${REQUEST_BODY}" "${SECRET_KEY}")"
# 64 محرفًا سداسيًا صغيرًا
```

### التحقق من HMAC — إعادة الحساب والمقارنة

لا توجد دالة `verify_hmac` (لم تكن موجودة أصلًا). التحقق هو إعادة حساب ومقارنة سلسلتين، وهو حتمي وبلا أثر جانبي:

```bash
EXPECTED_SIG="$(ab::crypto::hmac_sha256 "${BODY}" "${SECRET_KEY}")"
if [[ "${SIG}" == "${EXPECTED_SIG}" ]]; then
  echo "signature valid"
else
  ab::log::fatal "Invalid HMAC signature — request rejected"
fi
```

---

## Base64

### `ab::crypto::base64_encode STRING`

```bash
ab::crypto::base64_encode "hello world"
# → aGVsbG8gd29ybGQ=
```

### `ab::crypto::base64_decode STRING`

```bash
ab::crypto::base64_decode "aGVsbG8gd29ybGQ="
# → hello world
```

لا توجد دالة `base64url_encode`. استخدم الوصفة المنفَّذة في قسم **Base64 الصديق للروابط (بنمط JWT)** بالأسفل.

---

## البيانات العشوائية

### `ab::crypto::random_bytes [N=16]`

N **بايت خام ثنائي** على stdout (ليس hex — مرّره عبر `od`/`xxd` لعرضه):

```bash
ab::crypto::random_bytes 32 | od -An -tx1
# →  9b e1 47 1d e3 e9 b2 fc 86 fb e4 d8 3e b4 df f2
#    1a 30 09 51 01 1d 65 fe d2 d2 b5 2d 0d ff eb b1
ab::crypto::random_bytes 16 | wc -c        # → 16 (عدد البايتات الخام)
```

الخلفيات: `openssl rand N` عند توفره، وإلا `dd if=/dev/urandom`.

### `ab::crypto::random_hex [N=32]`

N محرفًا سداسيًا صغيرًا (من N/2 بايت عشوائي — يُفضَّل أن يكون N زوجيًا لاستهلاك بايتات كاملة):

```bash
ab::crypto::random_hex 10
# → 8f10997334

TOKEN="$(ab::crypto::random_hex 32)"   # رمز سداسي بطول 32
```

### `ab::crypto::random_string [LENGTH=32] [CHARS]`

LENGTH محرفًا مسحوبة من CHARS (الافتراضي:
`ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789`):

```bash
ab::crypto::random_string 10 'AB12'
# → AAABAA2BBA

PASSWORD="$(ab::crypto::random_string 24)"
```

> **ملاحظة أمنية:** تستخدم `random_string` متغير bash `$RANDOM` وهو **غير آمن تشفيريًا**. استخدم `random_hex`/`random_bytes` (مبنية على urandom) للرموز والمفاتيح وكل ما يجب ألا يتنبأ به المهاجم؛ `random_string` جيدة للمعرفات وبيانات الاختبار والمعرفات غير العدائية.

### `ab::crypto::uuid`

UUID v4 من أفضل مصدر متاح (`/proc/sys/kernel/random/uuid` ← `uuidgen` ← python3 ← بديل شبه-UUID من `random_hex`):

```bash
ab::import crypto validate        # وحدة validate للمدقق is_uuid
ab::crypto::uuid
# → 757da441-3b74-44b0-89dc-fa2d12112e28
ab::validate::is_uuid "$(ab::crypto::uuid)" && echo "valid"
# → valid
```

---

## تشفير AES-256

### `ab::crypto::encrypt_aes PLAINTEXT PASSPHRASE`

تشفير بـ `openssl enc -aes-256-cbc -pbkdf2` مع إخراج شيفرة **base64 بسطر واحد** (بلا سطر جديد لاحق). يتطلب openssl (`ERR_CMD_NOT_FOUND` بخلافه):

```bash
CT="$(ab::crypto::encrypt_aes "top secret data" 'p@ss"word')"
echo "${CT}"
# → U2FsdGVkX1/eyQtmiTx9ClyWkE7DMDZNyeyRV0u8... (صيغة Salted__، سطر واحد)
```

### `ab::crypto::decrypt_aes CIPHERTEXT PASSPHRASE`

عكس `encrypt_aes`. **منذ 2.3.24 يستخدم المفكوك `openssl base64 -d -A`** — قبل ذلك كان OpenSSL 3.x يعيد مخرجًا فارغًا لأن base64 ذي السطر الواحد لا يحمل سطرًا جديدًا لاحقًا. عبارات المرور قد تحوي اقتباسات ومسافات (وسيط الشل يبقى سلسلة واحدة):

```bash
PT="$(ab::crypto::decrypt_aes "${CT}" 'p@ss"word')"
echo "${PT}"
# → top secret data
```

- عبارة مرور خاطئة أو شيفرة تالفة: **مخرج فارغ وخروج 1** (من فشل الحشو لدى openssl):

  ```bash
  ab::crypto::decrypt_aes "${CT}" "wrong-pass" 2>/dev/null   # → "" وخروج 1
  ```

- الزوج متناظر بالبناء — رحلة ذهاب وعودة:

  ```bash
  ab::crypto::decrypt_aes "$(ab::crypto::encrypt_aes "round trip" "key")" "key"
  # → round trip
  ```

---

## فكوك JWT (فحص الحمولة فقط)

### `ab::crypto::jwt_decode TOKEN [PART=payload]`

فكّ أقسام base64url لرمز JWT. `PART` إما `header` أو `payload` (الافتراضي). **لا تحقق من التوقيع إطلاقًا** — للفحص فقط، وليس أبدًا لقرارات المصادقة:

```bash
TOKEN="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1c2VyNDIiLCJyb2xlIjoiYWRtaW4ifQ.sig-not-verified"
ab::crypto::jwt_decode "${TOKEN}" header
# → {"alg":"HS256","typ":"JWT"}
ab::crypto::jwt_decode "${TOKEN}"
# → {"sub":"user42","role":"admin"}
```

للتحقق فعليًا من توقيع JWT، أعد الحساب بـ `hmac_sha256` على `header.payload` بمفتاح الخادم ثم قارن (نمط إعادة الحساب والمقارنة أعلاه).

---

## اشتقاق المفاتيح

### `ab::crypto::pbkdf2 PASSWORD [SALT] [ITERATIONS=100000]`

PBKDF2-SHA256 عبر python3 `hashlib` (python3 إلزامي، `ERR_CMD_NOT_FOUND` بخلافه). SALT المحذوف يحصل على قيمة عشوائية 16-hex؛ ITERATIONS الافتراضي 100000. **منذ 2.3.24** تمرّ القيم الثلاث عبر متغيرات البيئة `AB_CRYPTO_PBKDF2_PASSWORD` / `AB_CRYPTO_PBKDF2_SALT` / `AB_CRYPTO_PBKDF2_ITERS` — كلمات المرور المحتوية على اقتباسات تُجزَّأ بشكل صحيح، وITERATIONS غير الصحيح يُرفض بـ `ERR_INVALID_ARGS` قبل تشغيل أي مفسّر:

```bash
ab::crypto::pbkdf2 "password" "salt" 1000
# → 632c2812e46d4604102ba7618e9d6d7d2f8128f6266b4a03264d2a0460b7dcb3
# (مطابق تمامًا لـ: python3 -c "import hashlib,binascii; print(binascii.hexlify(hashlib.pbkdf2_hmac('sha256', b'password', b'salt', 1000)).decode())")

HASH="$(ab::crypto::pbkdf2 "${USER_PASSWORD}" "${SALT}")"   # 100000 دورة افتراضيًا
```

```bash
ab::crypto::pbkdf2 "pw" "salt" "not-a-number" 2>/dev/null
# → خروج 1، [ERROR] ERR_INVALID_ARGS: pbkdf2: iterations must be a positive integer
```

خزّن `SALT` بجانب الهضم المشتق؛ اشتق بنفس الملح وقت تسجيل الدخول وقارن الهضمين السداسيين.

---

## تجزئة كلمات المرور (bcrypt)

### `ab::crypto::bcrypt_hash PASSWORD`

صيغتان للمخرج حسب البيئة:

| البيئة | صيغة المخرج |
| --- | --- |
| python3 **مع** مكتبة `bcrypt` مثبتة | bcrypt قياسي: `$2b$12$…` (60 محرفًا) |
| python3 **بلا** المكتبة | بديل: `sha256:$<salt-base64>$<64-hex>` |

```bash
ab::crypto::bcrypt_hash "test123"
# → sha256:$0fhHVpARZiE/slZ5ZL6jvA==$581ede4324946f3fdb245c074cd94252f9fd5408f382976bc09d36a9340d387b
```

البديل هو **SHA-256 مملّح** (دورة واحدة)، موثق بصدق كجسر توافق — إنه ليس bcrypt بعامل الكلفة الخاص به. يتطلب python3 (`ERR_CMD_NOT_FOUND` بخلافه). منذ 2.3.24 تمر كلمة المرور عبر متغير البيئة `AB_CRYPTO_BCRYPT_PASSWORD` (كانت القيمة سابقًا محشوة داخل مصدر بايثون).

### `ab::crypto::bcrypt_verify PASSWORD HASH`

عقد كود الخروج: **0 = كلمة المرور تطابق HASH، 1 = عدم تطابق أو هضم مشوه أو مكتبة python `bcrypt` غير مثبتة**. في بيئة البديل، حتى التحقق من هضم `sha256:$…$…` للوحدة نفسها يعيد 1 — الجسر لا يتحقق من نفسه. تحقق من هضم البديل يدويًا بالوصفة المنفَّذة:

```bash
H="$(ab::crypto::bcrypt_hash 'test123')"
# H = sha256:$<salt>$<digest>
SALT="${H#sha256:\$}"; SALT="${SALT%%\$*}"
DIG="${H##*\$}"
RECALC="$(python3 -c "
import hashlib, base64
salt = base64.b64decode('${SALT}')
print(hashlib.sha256(b'test123' + salt).hexdigest())
")"
[[ "${RECALC}" == "${DIG}" ]] && echo "password correct"
# → password correct
```

منذ 2.3.24 تمر كلمة المرور والهضم عبر متغيري البيئة `AB_CRYPTO_BCRYPT_PASSWORD` / `AB_CRYPTO_BCRYPT_HASH`.

---

## وصفات (انسخ وشغّل)

أربع رفاهيات تعرضها أطر أخرى كدوال غير موجودة في `crypto` — هذه مكافئات bash المنفَّذة الحتمية.

### Base64 الصديق للروابط (بنمط JWT)

RFC 4648 §5: `+`→`-`، `/`→`_`، الحشو يُحذف (الترميز) ويُستعاد عند الفك (`--` تمنع tr من تفسير `-_` كخيار):

```bash
X='subject?>&param=1/2+3'
# ترميز → صديق للروابط، بلا حشو
E="$(ab::crypto::base64_encode "${X}" | tr '+/' '-_' | tr -d '=')"
echo "${E}"
# → c3ViamVjdD8-JnBhcmFtPTEvMisz

# فك → استعادة الأبجدية القياسية، إعادة الحشو، فكّ
P="${E}"
case $(( ${#P} % 4 )) in 2) P="${P}==";; 3) P="${P}=";; esac
D="$(ab::crypto::base64_decode "$(printf '%s' "${P}" | tr -- '-_' '+/')")"
echo "${D}"
# → subject?>&param=1/2+3
```

### مجمع تحقق مجلد (حتمي)

لا تملك `crypto` دالة `checksum_dir`. هذه الوصفة مستقلة عن الترتيب (الملفات تُفرز بـ `-z` وفواصل NUL، آمنة لأي اسم ملف) وقابلة لإعادة الإنتاج:

```bash
DIR_HASH="$(find modules/crypto -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
echo "${DIR_HASH}"
# → b4e290064bc1b1ac1ea4... (مستقر عبر التشغيلات ما دام المحتوى دون تغيير)
```

استخدمها لإبطال الكاش: أعد الحساب وقارن مع الهضم المخزن.

### مقارنة زمن-ثابت (مقاومة هجمات التوقيت)

لا تملك `crypto` دالة `constant_time_eq`. لمقارنات الأسرار (الرموز، التواقيع) فضّل إعادة حساب HMAC ومقارنتها؛ وعندما احتجت مساواة زمن-ثابت استخدم `hmac.compare_digest` في بايثون (خروج 0 متساوٍ / 1 مختلف):

```bash
ct_eq() {  # ct_eq A B → 0 عند التساوي
  python3 -c 'import hmac, sys; sys.exit(0 if hmac.compare_digest(sys.argv[1].encode(), sys.argv[2].encode()) else 1)' \
    "$1" "$2"
}
ct_eq "tok123" "tok123" && echo "equal"      # → equal
ct_eq "tok123" "tok999" && echo "equal" || echo "different"
# → different
```

### عدد صحيح عشوائي في مدى

لا تملك `crypto` دالة `random_int`. للاختيارات غير العدائية (خلط، معاينة):

```bash
MIN=1; MAX=100
R=$(( MIN + RANDOM % (MAX - MIN + 1) ))
echo "${R}"
# → 25   (كافٍ لسكربتات عادية؛ تحيّزmodulo موجود و$RANDOM غير تشفيري —
#         لا تستخدمه أبدًا للأسرار/الرموز)
```

لمعارفة أفضل بلا أسرار، اسحب بايتًا من `random_bytes`:
`R=$(( MIN + $(ab::crypto::random_hex 2 | printf '%d' 0x$(cat)) % (MAX - MIN + 1) ))`.

---

## مثال إنتاجي: مراقب سلامة الملفات

كامل وقابل للتشغيل — يجزّئ شجرة مجلد، يخزن خط الأساس، ويبلّغ عن التغييرات في كل تشغيلة:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto store log

TARGET="${1:-modules}"
BASELINE_KEY="integrity:${TARGET//\//_}"

baseline="$(ab::store::get "${BASELINE_KEY}" 2>/dev/null || true)"
current="$(find "${TARGET}" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"

if [[ -z "${baseline}" ]]; then
  ab::store::set "${BASELINE_KEY}" "${current}"
  ab::log::info "Baseline recorded for ${TARGET}: ${current}"
elif [[ "${current}" != "${baseline}" ]]; then
  ab::log::fatal "Integrity violation in ${TARGET} — baseline mismatch"
else
  ab::log::info "${TARGET} intact (${current:0:16}…)"
fi
```

## مثال إنتاجي: طلب API موقّع

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto http log

BODY='{"user_id":42,"action":"upgrade"}'
TS="$(date +%s)"
NONCE="$(ab::crypto::random_hex 16)"
SIG="$(ab::crypto::hmac_sha256 "POST:/v1/users:${TS}:${NONCE}:${BODY}" "${API_SECRET}")"

# الترويسات تُضاف إلى مصفوفة الوحدة قبل الطلب
# (ab::http::post تأخذ وسيطين حصرًا: الرابط والجسم)
ab::http::set_header "X-Timestamp" "${TS}"
ab::http::set_header "X-Nonce" "${NONCE}"
ab::http::set_header "X-Signature" "${SIG}"
ab::http::set_header "Content-Type" "application/json"

RESPONSE="$(ab::http::post "https://api.example.com/v1/users" "${BODY}")"

ab::log::info "Response: ${RESPONSE}"
ab::http::reset   # تنظيف الترويسات للطلب التالي
```

## مثال إنتاجي: سر مشفر في السكون

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import crypto

# كتابة
CT="$(ab::crypto::encrypt_aes "$(cat ~/.ssh/id_rsa)" "${MASTER_PASS}")"
printf '%s' "${CT}" > secret.enc

# قراءة (يفشل نظيفًا بخروج 1 ومخرج فارغ على عبارة مرور خاطئة)
PT="$(ab::crypto::decrypt_aes "$(cat secret.enc)" "${MASTER_PASS}")" || {
  echo "decryption failed"; exit 1;
}
```

---

## نموذج الأخطاء

| الخطأ | تُرميه | المعنى |
| --- | --- | --- |
| `ERR_UNSUPPORTED` | `sha1`، `md5`، `sha512`، `hmac_sha256` | لا توجد ثنائية خلفية للهضم |
| `ERR_FILE_NOT_FOUND` | `hash_file` | PATH غير موجود (أو ليس ملفًا عاديًا) |
| `ERR_CMD_NOT_FOUND` | `encrypt_aes`، `decrypt_aes` (openssl)، `pbkdf2`، `bcrypt_*` (python3) | المفسّر/الثنائية الإلزامية مفقودة |
| `ERR_INVALID_ARGS` | `pbkdf2` | ITERATIONS ليس عددًا صحيحًا موجبًا |

كل مسارات الأخطاء آمنة تحت `set -e`: تستدعي `ab::error::throw` بكود مسمى ثم `return 1`، فالنمط `func || handle` يعمل في المستدعيات المتشددة.

---

## ملاحظات أمنية (اقرأ قبل الشحن)

1. **`random_string` غير تشفيري** (bash `$RANDOM`) — الرموز والمفاتيح وكلمات المرور تأتي من `random_hex` / `random_bytes`.
2. **`md5` و`sha1` للاستخدامات غير العدائية فقط** (مفاتيح كاش، إزالة تكرار). التواقيع والسلامة بـ `sha256` / `hmac_sha256`.
3. **`jwt_decode` لا يتحقق من شيء أبدًا** — فحص فقط.
4. **`bcrypt_verify` بدون مكتبة python bcrypt يخرج دائمًا بـ 1** — تحقق من هضم البديل بالوصفة اليدوية أعلاه، أو ثبّت `bcrypt`.
5. **عبارات مرور AES تبقى في وسائط العملية** (`-pass pass:…`) — مرئية في `/proc` لعمليات المستخدم نفسه. للأسرار عالية القيمة استخدم مدير أسرار حقيقيًا؛ هذه الوحدة للتشفير الترفيهي في السكون.
6. **إعادة الحساب والمقارنة هي التحقق الوحيد من HMAC** — لا `verify_hmac`، بعمد.

---

## انظر أيضًا

- [صفحة uuid](uuid.md) — كيف يُتحقق من `ab::crypto::uuid` بـ `ab::validate::is_uuid`
- [وحدة validate](validate.md) — `ab::validate::is_uuid` و`is_hex` وأخواتها
- [وحدة store_advanced](store_advanced.md) — حفظ خطوط الأساس/المفاتيح (`ab::store::get/set`)
- [وحدة log](log.md) — واجهة التسجيل الحقيقية المستخدمة في الأمثلة
- [النموذج الإنجليزي](crypto.md) — English twin of this page
