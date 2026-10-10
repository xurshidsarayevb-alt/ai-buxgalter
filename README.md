# AI Buxgalter — PHASE 8

Versiya **0.8.0**, 10.10.2026. Auth, kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, mijoz/yetkazib beruvchi, xarajat va qarz to‘lovlari backendda ishlaydi.

8-bosqich: shaxsiy hujjat yuklash, Tesseract OCR, maydonlar va o‘qish bahosi, qo‘lda tekshirish va alohida tasdiqlangan xarajat oqimi tayyor. Yopiq filesystem/S3 adapterlari, rasm chegaralari va dublikat himoyasi mavjud.

[GitHub CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38071335725): **292 passed, 0 failed/error/skipped**, shu jumladan 99 PostgreSQL/Redis integratsion test; 53 haqiqiy HTTP so‘rovi. Tekshirilgan commit `132f5fa83aa5e584490d8944dad9d2aa049980e0`. Line coverage 96.12%, branch coverage 88.46%. Jonli OCR → tekshirish → tasdiqlash → xarajat oqimi ham sinovdan o‘tdi.

## Ishga tushirish

Python 3.12+ va Docker Compose v2:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Swagger: http://localhost:8000/docs. Tayyorlik: http://localhost:8000/api/v1/health/ready. PostgreSQL/Redis portlari tashqariga ochilmaydi, API localhost:8000da. Bootstrap → Alembic `0007_documents_ocr` → backend. Mavjud bazani yangilashdan oldin backup oling. To‘xtatish: `docker compose --env-file .env -f infra/compose.yaml down`; `-v` ma’lumotni o‘chiradi.

To‘liq sinov:

```bash
python scripts/verify.py
```

Har sinov uchun alohida disposable test baza/Redis yaratiladi. Natijalar `artifacts/verification/`da. Real biznes bazasini testga bermang.

## Qo‘llanmalar

- [8-bosqich: OCR, private storage, review/confirm va cheklovlar](docs/phase-8-handoff.md)

- [7-bosqich: AI, tasdiqlash, maxfiylik va provayder](docs/phase-7-handoff.md)
- [AI API misollari](docs/phase-7-api-examples.md)

- [6-bosqich: hisobotlar, davr/filial filtrlar, eksport](docs/phase-6-handoff.md)

- [5-bosqich: API, xarajat/qarz qoidalari, ruxsatlar va migratsiya](docs/phase-5-handoff.md)
- [Savdo/kassa va boshlang‘ich sozlash](docs/phase-4-readme.md)
- [Savdo API misollari](docs/phase-4-api-examples.md)
- [Ombor qo‘llanmasi](docs/phase-3-readme.md)
- [Auth va kompaniya](docs/phase-2-readme.md)
- [Joriy OpenAPI](docs/openapi.json) — 71 path, 91 HTTP amal
- [CI qaydi](docs/phase-8-verification.json), [test natijalari](docs/test-results.txt)

Moliyaviy sonlar decimal string; har moliyaviy POST yangi `Idempotency-Key` oladi. Tenant/filial scope, DB FORCE RLS, o‘zgarmas financial yozuvlar va atomik audit saqlanadi. Joriy qarz qoldig‘i to‘lovlar/reversallar asosida hisoblanadi; savdo va xarajat snapshoti o‘zgarmaydi.

Keyingi bosqichlar: web, Flutter, yakuniy xavfsizlik va deployment. Hozir productionga joylashtirilmagan. Savdo qaytarishi, xarajat reversali, fiskal/soliq va real bank integratsiyasi hali yoqilmagan.
