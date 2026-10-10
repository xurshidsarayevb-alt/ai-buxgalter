# AI Buxgalter — PHASE 7

Versiya **0.7.0**, 09.10.2026. Auth, kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, mijoz/yetkazib beruvchi, xarajat va qarz to‘lovlari backendda ishlaydi.

7-bosqich: AI savol-javob, xavfsiz typed tools, shaxsiy suhbat tarixi, qarz/xarajat uchun “taklif → tasdiq → yozuv” oqimi qo‘shildi. Offline `rules` rejimi ishlaydi; OpenAI provayderi serverdagi kalit va model bilan sozlanadi.

[GitHub CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37914640635): **269 passed, 0 failed/error/skipped**, shu jumladan 93 PostgreSQL/Redis integratsion test; 43 haqiqiy HTTP so‘rovi. Tekshirilgan commit `645fcfa522690c8624fe0c26d01c3c50723711be`. Line coverage 96.82%, branch coverage 88.79%. Migratsiya, RBAC/RLS, parallel posting/tasdiqlash, hisobotlar, eksportlar va AI scope tekshirildi.

## Ishga tushirish

Python 3.12+ va Docker Compose v2:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Swagger: http://localhost:8000/docs. Tayyorlik: http://localhost:8000/api/v1/health/ready. PostgreSQL/Redis portlari tashqariga ochilmaydi, API localhost:8000da. Bootstrap → Alembic `0006_ai_assistant` → backend. Mavjud bazani yangilashdan oldin backup oling. To‘xtatish: `docker compose --env-file .env -f infra/compose.yaml down`; `-v` ma’lumotni o‘chiradi.

To‘liq sinov:

```bash
python scripts/verify.py
```

Har sinov uchun alohida disposable test baza/Redis yaratiladi. Natijalar `artifacts/verification/`da. Real biznes bazasini testga bermang.

## Qo‘llanmalar

- [7-bosqich: AI, tasdiqlash, maxfiylik va provayder](docs/phase-7-handoff.md)
- [AI API misollari](docs/phase-7-api-examples.md)

- [6-bosqich: hisobotlar, davr/filial filtrlar, eksport](docs/phase-6-handoff.md)

- [5-bosqich: API, xarajat/qarz qoidalari, ruxsatlar va migratsiya](docs/phase-5-handoff.md)
- [Savdo/kassa va boshlang‘ich sozlash](docs/phase-4-readme.md)
- [Savdo API misollari](docs/phase-4-api-examples.md)
- [Ombor qo‘llanmasi](docs/phase-3-readme.md)
- [Auth va kompaniya](docs/phase-2-readme.md)
- [Joriy OpenAPI](docs/openapi.json) — 67 path, 86 HTTP amal
- [CI qaydi](docs/phase-7-verification.json), [test natijalari](docs/test-results.txt)

Moliyaviy sonlar decimal string; har moliyaviy POST yangi `Idempotency-Key` oladi. Tenant/filial scope, DB FORCE RLS, o‘zgarmas financial yozuvlar va atomik audit saqlanadi. Joriy qarz qoldig‘i to‘lovlar/reversallar asosida hisoblanadi; savdo va xarajat snapshoti o‘zgarmaydi.

Keyingi bosqichlar: OCR, web, Flutter, yakuniy xavfsizlik va deployment. Hozir productionga joylashtirilmagan. Savdo qaytarishi, xarajat reversali, fiskal/soliq va real bank integratsiyasi hali yoqilmagan.
