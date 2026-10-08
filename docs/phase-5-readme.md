# AI Buxgalter — PHASE 5

Versiya **0.5.0**, 08.10.2026. Auth, kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, mijoz/yetkazib beruvchi, xarajat va qarz to‘lovlari backendda ishlaydi.

5-bosqich [GitHub CI tekshiruvidan o‘tdi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37755799887). Tekshirilgan commit: `d7559be5c43a97041d871f1792e26d7c0dfc30a1`. Gate migratsiya, PostgreSQL/Redis integratsiyalar, ruxsatlar, parallel yozuvlar va haqiqiy HTTP ssenariysini o‘tkazadi; skip/xfail qabul qilmaydi. Lokal natija 128 passed + servis talab qiluvchi 73 skipped; bu lokal raqamlar CI raqami deb taqdim etilmaydi. CI artifactini yuklash imkoni bo‘lmagani uchun aniq coverage foizi berilmagan.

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

- [5-bosqich: API, xarajat/qarz qoidalari, ruxsatlar va migratsiya](docs/phase-5-handoff.md)
- [Savdo/kassa va boshlang‘ich sozlash](docs/phase-4-readme.md)
- [Savdo API misollari](docs/phase-4-api-examples.md)
- [Ombor qo‘llanmasi](docs/phase-3-readme.md)
- [Auth va kompaniya](docs/phase-2-readme.md)
- [Joriy OpenAPI](docs/openapi.json) — 57 path, 76 HTTP amal
- [CI qaydi](docs/phase-5-verification.json), [test natijalari](docs/test-results.txt)

Moliyaviy sonlar decimal string; har moliyaviy POST yangi `Idempotency-Key` oladi. Tenant/filial scope, DB FORCE RLS, o‘zgarmas financial yozuvlar va atomik audit saqlanadi. Joriy qarz qoldig‘i to‘lovlar/reversallar asosida hisoblanadi; savdo va xarajat snapshoti o‘zgarmaydi.

Keyingi bosqichlar: dashboard/hisobotlar, AI, OCR, web, Flutter, yakuniy xavfsizlik va deployment. Hozir productionga joylashtirilmagan. Savdo qaytarishi, xarajat reversali, fiskal/soliq va real bank integratsiyasi hali yoqilmagan.
