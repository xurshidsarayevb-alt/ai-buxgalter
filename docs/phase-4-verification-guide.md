# PHASE 4 — to‘liq tekshiruvni ishga tushirish

Versiya: **0.4.1**. Ushbu hujjat tayyor runnerni tushuntiradi; muvaffaqiyatli DB sinovi o‘rnini bosmaydi.

## Bitta buyruq

Python 3.10+ va Docker Compose v2 bor kompyuterda repozitoriyni oling, terminalni `ai-buxgalter` papkasida ochib bajaring:

```bash
python scripts/verify.py
```

Windowsda `py scripts/verify.py` ham ishlaydi. Backend Python 3.12, PostgreSQL 17 va Redis 7 test konteynerlarida ishga tushadi. Lokal PostgreSQL o‘rnatish yoki biznes `.env`ni ulash kerak emas. Dastlabki ishga tushirish konteyner image va Python paketlarini yuklaydi.

Har ishga tushirish alohida tasodifiy Compose project nomiga ega. Testlar tugagach shu project va uning test ma’lumotlari tozalanadi; odatiy `infra/compose.yaml` bazasiga tegilmaydi. Test DB host portiga ochilmaydi. Jarayon Ctrl+C bilan to‘xtatilsa ham tozalashga urinish bo‘ladi. Majburan process o‘ldirilsa qolgan test project nomini `launcher.json`dan topish mumkin.

## Tekshiruv ketma-ketligi

1. Admin/owner/app bir xil `_test` bazasiga tegishliligi, rollar ajratilgani va Redis DB 15 tekshiriladi.
2. Dependency lock, Ruff lint va format tekshiriladi.
3. Maxsus test bazasida cheklangan app va migration owner rollari yaratiladi.
4. Pytest `--require-integration` bilan bajariladi: auth, scope, RLS/grants, migration round-trip/schema drift, stock, sales, cash, idempotency, parallel yozuvlar va rollback.
5. Alohida Uvicorn process haqiqiy TCP orqali sinaladi: readiness/OpenAPI → register/login → mahsulot kirimi → split paymentli savdo va nasiya → sale retry → account transfer/retry → yetishmayotgan stock va o‘zgarmagan balanslar.
6. Natija yoziladi va test konteynerlari tozalanadi.

Hozirgi kutiladigan mezon: **167 pytest testi o‘tgan, 0 skip/xfail, live HTTP smoke passed**. Kelajakda test soni oshishi mumkin; runner aniq sonni hardcode qilmaydi. U to‘liq test katalogini tanlaydi, integration test borligini, testlarning bajarilganini va HTTP yakunini talab qiladi.

## Natijalar

| Fayl | Mazmuni |
|---|---|
| `artifacts/verification/launcher.json` | Docker ishga tushishi va cleanup holati |
| `artifacts/verification/verification.json` | Backend bosqichlari, vaqt, test sonlari, yakuniy status |
| `artifacts/verification/junit.xml` | Har bir pytest natijasi |
| `artifacts/verification/coverage.xml` | Faqat pytest ishlagan kod coverage’i |
| `artifacts/verification/smoke.json` | Haqiqiy HTTP ssenariysi muvaffaqiyatli tugaganida yaratiladi |
| `artifacts/verification/*.log` | Build, har bir tekshiruv bosqichi va cleanup loglari |

`launcher.json` va `verification.json` ikkalasi `passed` bo‘lsagina bu ishga tushirish to‘liq muvaffaqiyatli. Yangi urinish oldingi muvaffaqiyatli asosiy natijalarni qayta ishlatmaydi. `blocked` bajarilmagan tekshiruvni bildiradi; `failed` xato; `interrupted` to‘xtatilgan jarayon. Exit code 0 — muvaffaqiyat, 2 — servis/konfiguratsiya yetishmaydi, boshqa noldan farqli kod — xato yoki uzilish.

Haqiqiy HTTP ssenariysi alohida processda ishlaydi va uning qamrovi pytest coverage foiziga kiritilmagan. Natijalarni baholashda bu ikkala dalilni birga ko‘ring.

## GitHub CI

Loyiha fayllari [GitHub repozitoriy](https://github.com/xurshidsarayevb-alt/ai-buxgalter) ildizida joylashgan. Tayyor `.github/workflows/backend.yml` backend/runner o‘zgarishlariga push yoki pull request bo‘lganda ishlaydi; Actions sahifasidan qo‘lda ham boshlash mumkin. `Backend verification` workflow `python3 scripts/verify.py`ni bajaradi. `backend-verification` artifactida natijalar saqlanadi.

Workflow uchun production DB yoki bank credentiallari kerak emas. [06.10.2026dagi workflow](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37431944734) muvaffaqiyatli yakunlandi. Tekshirilgan commit: `33e880d6bae9c9ec37972a0f0f8730dde99d5878`. Artifactlar 14 kun saqlanadi; doimiy natija qaydi `phase-4-verification.json` va `test-results.txt`da.

## Docker ishlatmaydigan dasturchi uchun

Oldindan alohida PostgreSQL/Redis test xizmatlari mavjud bo‘lsa, quyidagi to‘rtta environment variable’ni sozlang:

| O‘zgaruvchi | Talab |
|---|---|
| `TEST_DATABASE_URL` | Admin credentialli `postgresql+psycopg` URL, baza nomi `_test` bilan tugaydi |
| `TEST_OWNER_DATABASE_URL` | Xuddi shu host/port/baza; user `ai_buxgalter_owner` |
| `TEST_APP_DATABASE_URL` | Xuddi shu host/port/baza; user `ai_buxgalter_app` |
| `TEST_REDIS_URL` | Alohida test Redis; `/15` aniq ko‘rsatilgan |

Owner/app paroli kamida 16 belgi. DB query parametrlaridan faqat `sslmode` va `sslrootcert` ruxsatli; `host`, `dbname`, `service` orqali manzilni almashtirish qabul qilinmaydi. Hech qachon biznes bazasini bermang: migration round-trip jadvallarni o‘chirib qayta yaratadi.

Linuxda `backend` ichida:

```bash
uv sync --frozen
uv run --frozen python -m scripts.verify_backend
```

Faqat pytestni ishga tushirish uchun, bootstrap qilingan test rollari bilan:

```bash
uv run --frozen pytest --require-integration -q
```

Servissiz unit/contract ishlari uchun oddiy `pytest -q` qolgan; barcha TEST sozlamalari yo‘q bo‘lsa integration testlar SKIPPED bo‘ladi. Bu natija to‘liq tekshiruv deb belgilanmaydi.

## Joriy sessiyadagi dalil

06.10.2026: **167 passed, 0 failed, 0 skipped/xfail**, 1 Starlette TestClient deprecation warning. Barcha 56 integration test haqiqiy PostgreSQL/Redis bilan bajarildi; umumiy line/branch coverage 95%. Lock/lint/format/bootstrap, live HTTP smoke (26 hisoblangan API so‘rovi va readiness/OpenAPI), Docker launcher va cleanup o‘tdi.

Birinchi CI topgan CASHIER → VIEWER ruxsatlar tarqalishi immutable grantlar bilan tuzatildi; savdo va mijoz yaratish uchun ikki regression test qo‘shildi. Oldingi 109 passed / 56 skipped natijasi 04.10.2026dagi servissiz muhitga tegishli tarixiy qayddir.

## Ishlatilgan rasmiy qo‘llanmalar

- [pytest hook API](https://docs.pytest.org/en/stable/reference/reference.html)
- [Docker Compose up va exit-code-from](https://docs.docker.com/reference/cli/docker/compose/up/)
- [GitHub checkout](https://github.com/actions/checkout)
- [GitHub upload-artifact](https://github.com/actions/upload-artifact)
