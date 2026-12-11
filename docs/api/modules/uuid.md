# UUID — Generation and Validation

> **Important accuracy note:** AstraBash has **no standalone `uuid` module**.
> Earlier versions of this page documented `ab::uuid::v4` / `ab::uuid::v1` /
> `ab::uuid::nil` — those functions do **not exist** anywhere in the codebase.
> UUID functionality lives in two other verified places, documented below.

**ملاحظة دقة مهمة:** لا توجد وحدة `uuid` مستقلة في AstraBash. نسخ سابقة من هذه
الصفحة وثّقت دوال `ab::uuid::v4` وغيرها — هذه الدوال **غير موجودة** إطلاقًا في
الكود. وظيفة UUID موجودة في مكانين حقيقيين موثّقين أدناه.

Use `bash -c 'source astrabash.sh; ab::import crypto; type ab::crypto::uuid'`
to verify any function before relying on it.

---

## Generation — `crypto` module | التوليد — وحدة crypto

### `ab::crypto::uuid`

Generate a random **RFC 4122 v4** UUID (36 characters, lowercase, hyphenated).

```bash
ab::import crypto
ID="$(ab::crypto::uuid)"
echo "${ID}"
# → e.g. "33724083-85e6-48af-8656-20ec21c39a8a"   (every call is unique)
```

**Implementation order (verified in `modules/crypto/crypto.sh`):**
1. `/proc/sys/kernel/random/uuid` (Linux kernel generator)
2. `uuidgen` (converted to lowercase)
3. `python3 -c "import uuid; print(uuid.uuid4())"`
4. Pure-bash fallback from `ab::crypto::random_hex 32` (formats a v4 UUID)

**ترتيب التنفيذ (مُتحقق من `modules/crypto/crypto.sh`):** نواة لينكس أولًا، ثم
`uuidgen`، ثم بايثون، ثم بديل شل صرف — فالدالة تعمل على أي نظام تقريبًا.

### Other random helpers in `crypto`

| Function | Purpose | الغرض |
|---|---|---|
| `ab::crypto::random_bytes N` | N random bytes | بايتات عشوائية |
| `ab::crypto::random_hex N` | N random hex chars | سداسي عشوائي |
| `ab::crypto::random_string N` | N random printable chars | سلسلة عشوائية |

---

## Validation — `validate` module | التحقق — وحدة validate

### `ab::validate::is_uuid STRING`

Returns rc 0 when `STRING` is a well-formed UUID, rc 1 otherwise (pure-bash regex, no external tools):

```bash
ab::import validate
ab::validate::is_uuid "33724083-85e6-48af-8656-20ec21c39a8a" && echo "valid"   # → valid
ab::validate::is_uuid "not-a-uuid" || echo "rejected"                          # → rejected
```

Pattern used (verified): `^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$`
— accepts any version nibble; it validates **format**, not cryptographic provenance.

النمط يتحقق من **الشكل** لا من أصل التوليد.

---

## Complete runnable example | مثال كامل قابل للتشغيل

```bash
#!/usr/bin/env bash
set -euo pipefail
AB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${AB_ROOT}/astrabash.sh" 2>/dev/null
ab::import crypto validate log

ID="$(ab::crypto::uuid)"
if ab::validate::is_uuid "${ID}"; then
  ab::log::info "generated valid UUID: ${ID}"
else
  ab::log::error "generated an invalid UUID: ${ID}"
  exit 1
fi
```

---

## See also | انظر أيضًا

- Full crypto API: [crypto.md](crypto.md)
- Full validate API: [validate.md](validate.md)
- AI-models guide: [../for-ai-models.md](../for-ai-models.md) (section 7 — verify before documenting)
