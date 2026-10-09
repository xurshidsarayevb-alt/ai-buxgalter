# AI Buxgalter — PHASE 6

Versiya **0.6.0**, 08.10.2026. Auth, kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, mijoz/yetkazib beruvchi, xarajat va qarz to‘lovlari backendda ishlaydi.

6-bosqich: dashboard, savdo/xarajat, P&L, pul oqimi, tarixiy qarz va ombor, mahsulot foydaliligi, kunlik/oylik hisobot va Excel/PDF eksporti qo‘shildi.

[GitHub CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37805166982): **229 passed, 0 failed/error/skipped**, shu jumladan 82 PostgreSQL/Redis integratsion test; 39 haqiqiy HTTP so‘rovi. Tekshirilgan commit `650f315921aa24151beac16f1c8299c95b9ba77d`. Line coverage 96.75%, branch coverage 88.37%. Migratsiya, RBAC/RLS, parallel posting, hisobotlar va eksportlar tekshirildi.

## Ishga tushirish

Python 3.12+ va Docker Compose v2:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Swagger: http://localhost:8000/docs. Tayyorlik: http://localhost:8000/api/v1/health/ready. PostgreSQL/Redis portlari tashqariga ochilmaydi, API localhost:8000da. Bootstrap → Alembic `0005_expenses_debts` → backend. Mavjud bazani yangilashdan oldin backup oling. To‘xtatish: `docker compose --env-file .env -f infra/compose.yaml down`; `-v` ma’lumotni o‘chiradi.

To‘liq sinov:

```bash
python scripts/verify.py
```

Har sinov uchun alohida disposable test baza/Redis yaratiladi. Natijalar `artifacts/verification/`da. Real biznes bazasini testga bermang.

## Qo‘llanmalar

- [6-bosqich: hisobotlar, davr/filial filtrlar, eksport](docs/phase-6-handoff.md)

- [5-bosqich: API, xarajat/qarz qoidalari, ruxsatlar va migratsiya](docs/phase-5-handoff.md)
- [Savdo/kassa va boshlang‘ich sozlash](docs/phase-4-readme.md)
- [Savdo API misollari](docs/phase-4-api-examples.md)
- [Ombor qo‘llanmasi](docs/phase-3-readme.md)
- [Auth va kompaniya](docs/phase-2-readme.md)
- [Joriy OpenAPI](docs/openapi.json) — 60 path, 79 HTTP amal
- [CI qaydi](docs/phase-6-verification.json), [test natijalari](docs/test-results.txt)

Moliyaviy sonlar decimal string; har moliyaviy POST yangi `Idempotency-Key` oladi. Tenant/filial scope, DB FORCE RLS, o‘zgarmas financial yozuvlar va atomik audit saqlanadi. Joriy qarz qoldig‘i to‘lovlar/reversallar asosida hisoblanadi; savdo va xarajat snapshoti o‘zgarmaydi.

Keyingi bosqichlar: AI, OCR, web, Flutter, yakuniy xavfsizlik va deployment. Hozir productionga joylashtirilmagan. Savdo qaytarishi, xarajat reversali, fiskal/soliq va real bank integratsiyasi hali yoqilmagan.
