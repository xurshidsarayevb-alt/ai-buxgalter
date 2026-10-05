# PHASE 1 topshirish qaydi

Sana: 03.10.2026. Bosqich: Backend Foundation.

## Yaratilgan natija

FastAPI app factory va lifespan boshqaruvi, PostgreSQL async engine/session, explicit transaction helper, Redis connection, Pydantic settings, Alembic baseline, health API, yagona JSON xato formati, request ID, redacted structured log, CORS/host cheklovlari, Docker va test muhiti yaratildi.

Dependencylar `backend/uv.lock`da aniq versiyalar va hashlar bilan qotirildi. Docker builder uv 0.12.19 ishlatadi. Container non-root user bilan ishlaydi, read-only filesystem, tmpfs va no-new-privileges sozlangan. Migration alohida one-shot servis.

## Database migration

Revision: `0001_foundation`. Parent: yo‘q. Bu bosqichda faqat Alembic version table yaratiladi; domain jadvallari yo‘q. Upgrade, downgrade, qayta upgrade va `alembic check` haqiqiy test bazasida bajarildi. Startup avtomatik `create_all` yoki migration bajarmaydi.

## API

- GET `/api/v1/health/live` — process tirikligi.
- GET `/api/v1/health/ready` — DB revision + Redis.
- GET `/docs`, `/openapi.json` — development hujjatlari.

`docs/openapi.json` haqiqiy ishlayotgan API’dan olingan snapshot.

## Test natijasi

36 ta test muvaffaqiyatli o‘tdi, skipped test yo‘q. Foundation kodi bo‘yicha statement/branch coverage yaxlitlangan ko‘rsatkichda 96%. Ruff lint va format tekshiruvlari ham o‘tdi.

## Tekshirish chegarasi

Python 3.12.14 bilan tekshirildi. Izolyatsiyalangan PostgreSQL 16.2 va Redis 6.2.14 jarayonlarida integration testlar bajarildi, so‘ng servislar to‘xtatildi. Bu vaqtinchalik test dependencylari mahsulot lock-fayliga qo‘shilmagan.

Development Compose PostgreSQL 17 va Redis 7 image oilalarini ishlatadi. Ushbu bajarish muhitida Docker mavjud bo‘lmagani uchun Docker image build va Compose boot bajarilmadi; Compose fayllari statik tekshirildi. Shuning uchun aynan container image kombinatsiyasining to‘liq integration testi hali kerak. `infra/compose.test.yaml` uni alohida bazada bajarish uchun berilgan.

HTTP smoke tekshiruvida Uvicorn process ishga tushdi, `/api/v1/health/ready` va `/openapi.json` 200 qaytardi. Testlar natijasi `test-results.txt`da. Foundation coverage butun kelajakdagi ERP coverage ko‘rsatkichi emas.

Test dependencylarida Starlette’ning httpx TestClient yo‘liga oid bitta deprecation warning bor; testlar ishladi. Bu runtime endpoint xatosi emas; kelgusi dependency yangilashda yangi tavsiya etilgan test transportiga ko‘chirish tekshiriladi.

## Ishga tushirish

Loyiha ildizida `.env.example`ni `.env`ga nusxalang, keyin:

```bash
docker compose --env-file .env -f infra/compose.yaml up --build
```

To‘liq ko‘rsatmalar READMEda. Phase 1da web/mobile interfeys va login mavjud emas.

## Keyingi bosqich

PHASE 2 — Authentication + Company + RBAC/RLS. Bu bosqichda tenant identity, ruxsatlar, user/company modellari va xavfsiz login ishlanadi. Savdo yoki AI funksiyasi hozir mavjud deb ko‘rsatilmaydi.

## Rasmiy texnik manbalar

- [FastAPI lifespan](https://fastapi.tiangolo.com/advanced/events/)
- [SQLAlchemy asyncio](https://docs.sqlalchemy.org/en/20/orm/extensions/asyncio.html)
- [Alembic asyncio cookbook](https://alembic.sqlalchemy.org/en/latest/cookbook.html#using-asyncio-with-alembic)

Ular lifecycle, async session va migration mexanizmlariga asos bo‘ldi; loyihaning test natijalari alohida yuqoridagi faylda saqlangan.
