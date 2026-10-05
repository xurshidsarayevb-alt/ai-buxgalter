# AI Buxgalter — PHASE 2

Versiya: **0.2.0** · 03.10.2026 · Python/FastAPI backend.

PHASE 1 ustiga telefon/email bilan ro‘yxatdan o‘tish va login, Argon2id password hash, JWT access/refresh, refresh rotation, kompaniyalar, yettita rol, a’zolik boshqaruvi, filiallar, audit va PostgreSQL RLS qo‘shildi. Bu paket oldingi kodni ham o‘z ichiga oladi.

**64 ta test o‘tdi; joriy backend coverage ko‘rsatkichi 87%.** Natijalar: `docs/test-results.txt`. To‘liq topshirish qaydi: `docs/phase-2-handoff.md`.

Web/mobile interfeys, savdo, ombor mahsulotlari va AI modullari hali yaratilmagan. Hozir API orqali ishlanadi. Keyingi bosqich — PHASE 3: Products + Inventory.

## 1. Yangi lokal muhitni ishga tushirish

Python 3.12+ va Docker Compose v2 o‘rnatilgan kompyuterda ZIPni oching, `ai-buxgalter` papkasiga kiring:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Windowsda `python` buyrug‘i topilmasa `py scripts/setup_env.py` ishlating. Script `.env` uchun mustaqil tasodifiy admin/owner/app parollar va JWT kalit yaratadi. Mavjud `.env`ni almashtirmaydi va secretlarni terminalga chiqarmaydi. `.env.example`dagi GENERATE qiymatlarini o‘zgartirmasdan ishlatish mumkin emas.

Compose ketma-ketligi: PostgreSQL healthcheck → `bootstrap` (DB rollari) → `migrate` (`0002_auth_tenants`gacha) → backend. Redis ham tayyor bo‘lishi kerak. Backend faqat localhost portiga ochiladi; PostgreSQL va Redis hostga port ochmaydi.

| Manzil | Vazifa |
|---|---|
| [http://localhost:8000/docs](http://localhost:8000/docs) | Swagger orqali API bilan ishlash |
| [http://localhost:8000/api/v1/health/live](http://localhost:8000/api/v1/health/live) | Process javob berishi |
| [http://localhost:8000/api/v1/health/ready](http://localhost:8000/api/v1/health/ready) | Schema revision va Redis holati |

API startup paytida baza roli tekshiriladi. Superuser, BYPASSRLS, schema yaratish yoki table-owner vakolatli hisob bilan API ishga tushmaydi. Shuning uchun authsiz Phase 1dan farqli ravishda startup ham DBga ulana olishi kerak.

Ma’lumotni saqlagan holda to‘xtatish:

```bash
docker compose --env-file .env -f infra/compose.yaml down
```

`down -v` ishlatish bazadagi ma’lumotni o‘chiradi. Oddiy to‘xtatishda `-v` qo‘shmang.

## 2. Swaggerda birinchi kompaniyani yaratish

1. `POST /api/v1/auth/register`ga ism, email yoki +998 telefon va 12–128 belgili parol yuboring. Email ham, telefon ham berilishi mumkin.
2. `POST /api/v1/auth/login`ga `identifier` va `password` yuboring.
3. Javobdan `access_token`ni oling. Swagger **Authorize** tugmasiga faqat tokenni kiriting; HTTP Bearer prefiksini Swagger qo‘shadi.
4. `POST /api/v1/companies`ga `{"name":"Mening do‘konim"}` yuboring. Yaratgan user OWNER bo‘ladi.
5. Filial yoki a’zolik endpointlarida kompaniya ID sini `X-Company-ID` headeriga kiriting. Kompaniya ma’lumotlarini olish/tahrirlashda ID endpoint yo‘lida beriladi.
6. Boshqa user avval ro‘yxatdan o‘tadi. OWNER uning UUIDsi bilan `POST /memberships` orqali rol beradi. Email yoki SMS taklif yuborilmaydi.

Ro‘yxatdan o‘tish misoli:

```json
{"name":"Xurshid","email":"xurshid@example.com","password":"Ozingiz-tanlagan-uzun-parol"}
```

Login misoli:

```json
{"identifier":"xurshid@example.com","password":"Ozingiz-tanlagan-uzun-parol"}
```

Refresh qilishda yangi access va refresh juftligi qaytariladi. Eski refresh tokenni qayta ishlatmang. Mobil/BFF bir session uchun refresh so‘rovlarini navbatlashtirishi kerak: parallel replay aniqlansa butun session bekor qilinadi. Access TTL 15 daqiqa; session/refresh oilasining absolut muddati 30 kun. Rotation bu muddatni uzaytirmaydi.

## 3. Endpointlar

Prefiks: `/api/v1`. Har bir list `limit=1..100` va UUID `after` cursorini qabul qiladi; response `meta.next_cursor` beradi. Cursor tartibi ID bo‘yicha, vaqt bo‘yicha emas. Yuqori hajmdagi sync protokoli keyingi bosqichda alohida ishlanadi.

| Method | Yo‘l | Vazifa |
|---|---|---|
| POST | `/auth/register` | User yaratish |
| POST | `/auth/login` | Access/refresh JWT olish |
| POST | `/auth/refresh` | Rotation; reuse bo‘lsa sessionni revoke qilish |
| GET | `/auth/me` | Joriy userning xavfsiz profili |
| POST | `/auth/logout` | Joriy sessionni revoke qilish |
| GET | `/auth/sessions` | Faqat o‘z sessionlari |
| DELETE | `/auth/sessions/{id}` | Faqat o‘z sessionini revoke qilish |
| GET, POST | `/companies` | O‘z faol kompaniyalari; yangi kompaniya |
| GET, PATCH | `/companies/{id}` | Profil, rol/ruxsatlar; nomni version bilan tahrirlash |
| GET, POST | `/memberships` | A’zolik ro‘yxati; mavjud userni qo‘shish |
| PATCH | `/memberships/{id}` | Rol va ACTIVE/INACTIVE holati |
| GET, POST | `/branches` | Filiallar va filial yaratish |
| GET | `/branches/{id}` | Tanlangan kompaniyadagi filial |
| GET | `/audit-events` | Vakolatli user uchun kompaniya tarixi |
| GET | `/health/live`, `/health/ready` | Health holati |

Ushbu API OpenAPI’da 16 ta path va 20 ta HTTP amal sifatida ko‘rsatiladi. `/docs` va `/openapi.json` yordamchi manzillar.

Company PATCH hozir `name` va `version`ni oladi. Yaratishda qabul qilinadigan legal_name/STIR/contact maydonlarini tahrirlash keyingi kengaytma. Mavjud bo‘lmagan CRUD amallari tayyor deb ko‘rsatilmaydi.

## 4. Rollar

| Rol | PHASE 2 vakolatlari |
|---|---|
| OWNER | Kompaniya, a’zolik, filial va audit boshqaruvi |
| DIRECTOR | Kompaniya, filial, a’zolik va auditni o‘qish |
| ACCOUNTANT | Kompaniya, filial va auditni o‘qish |
| MANAGER | Kompaniya/filialni o‘qish va filial yaratish |
| CASHIER | Kompaniya/filialni o‘qish |
| WAREHOUSE_MANAGER | Kompaniya/filialni o‘qish |
| VIEWER | Kompaniya/filialni o‘qish |

Savdo, kassa va ombor write-permissionlari shu modullar yaratilganda qo‘shiladi. PHASE 2da rollar kompaniya doirasida ishlaydi; alohida filialga biriktirish hali yo‘q. Kassir/ombor modullari ishga tushishidan oldin branch scope qo‘shiladi.

Oxirgi faol OWNERni deaktivatsiya qilish yoki rolini tushirish rad etiladi. Kompaniya yozish amallari parent qatorni lock qilib, kutishdan keyin membershipni qayta tekshiradi. Ikki OWNER bir vaqtda o‘z rolini tushirganda kamida bittasi qoladi. PATCH orqali role o‘zgargach, keyingi so‘rov joriy bazadagi ruxsatni oladi; JWTda rol saqlanmaydi.

## 5. Baza va tenant isolation

Yangi migration: `backend/migrations/versions/0002_auth_tenants.py`.

| Jadval | Vazifa |
|---|---|
| `users` | Global login identity; Argon2id password hash |
| `auth_sessions` | Session oilasi, expiry va revocation |
| `refresh_tokens` | JWTning SHA-256 hashi, used_at, session havolasi |
| `companies` | Tenant profili va optimistic version |
| `company_memberships` | User → company → role/status |
| `branches` | Tenantga tegishli filial |
| `audit_events` | Kompaniya va membership/branch o‘zgarishlari |

Tenant jadvallarida `ENABLE` va `FORCE ROW LEVEL SECURITY` yoqilgan. `company_id` backenddan olinadi; request bodydagi ortiqcha company_id rad etiladi. `X-Company-ID`ga ishonib kirish berilmaydi: avval user/session va faol membership tekshiriladi. Shundan keyin transaction-local `app.user_id` va `app.company_id` o‘rnatiladi. Connection poolga qaytganda tenant konteksti qolmaydi.

RLS ishonchli backend o‘rnatgan contextni himoya qiladi. App DB credentiali o‘g‘irlangan yoki arbitrary SQL bajarish huquqi olingan holatni to‘liq izolyatsiya deb da’vo qilmaymiz: PostgreSQL custom contextini faqat backend boshqarishi kerak. Role permissionlari application qatlamida tekshiriladi. Company ro‘yxati va membershipni aniqlash uchun o‘z membershipini o‘qish istisnosi mavjud. Global auth jadvallari kompaniya RLSiga kirmaydi; user/session endpointlari ularni joriy user bo‘yicha chegaralaydi.

Audit INSERT/SELECT vakolatlari bilan append-only; app roli UPDATE/DELETE qila olmaydi. Auditning `(company_id,membership_id)` kompozit FKsi begona tenant a’zoligiga ulanishni cheklaydi. App roli schema/table yaratolmaydi. No-context branch query natijasi bo‘sh bo‘ladi.

DB credentiallari uchga ajratilgan:

- **Admin:** faqat bir martalik provisioning.
- **Owner:** Alembic migration; jadval egasi, superuser emas.
- **App:** odatiy API; schema yaratish va owner/BYPASSRLS vakolatisiz.

Admin va owner parollari backend container environmentiga uzatilmaydi. Ular faqat bootstrap/migrate servislarida ishlatiladi. Bu Compose lokal development uchun; production secrets va TLS alohida sozlanadi.

## 6. PHASE 1dan yangilash

Avval mavjud baza backupini oling va eski `.env`ni saqlang. PHASE 2 kodini olib kelganda mavjud database volume va `.env`ni o‘chirmang.

Eski POSTGRES_DB, POSTGRES_USER va POSTGRES_PASSWORD qiymatlarini saqlang. Eski DATABASE_URLni `ADMIN_DATABASE_URL` sifatida foydalaning. Mustaqil random owner/app parollari va JWT key yarating, `.env.example`dagi yangi kalitlarni qo‘shing. `MIGRATION_DATABASE_URL` ownerga, yangi `DATABASE_URL` appga yo‘nalsin. Har ikkala URLdagi parol tegishli DB_OWNER_PASSWORD yoki DB_APP_PASSWORD bilan bir xil bo‘lishi kerak; maxsus belgilar URLda encode qilinadi.

`setup_env.py` eski `.env`ni avtomatik konvertatsiya qilmaydi. Sozlamalar tayyorlangach asosiy Compose buyrug‘ini bajaring. Bootstrap mavjud Phase 1 `alembic_version` jadvalining egaligini ownerga o‘tkazadi, keyin migration 0002 ishlaydi. Hech qanday volume reset kerak emas.

Migrationni ortga qaytarish PHASE 2 jadvallari va ma’lumotlarini o‘chiradi. Bu faqat izolyatsiyalangan test bazasida tekshirildi; oddiy yangilashda downgrade qilmang.

## 7. Testlar

Dependencylar `uv.lock`da qotirilgan. Servislarsiz:

```bash
cd backend
uv sync --frozen
uv run --frozen ruff check app tests migrations scripts
uv run --frozen ruff format --check app tests migrations scripts
uv run --frozen pytest -q --cov=app --cov-report=term-missing
```

Servislar berilmasa integration testlar SKIPPED bo‘ladi. Bu ularning muvaffaqiyatli tekshirilganini bildirmaydi.

Barcha testlarni alohida PostgreSQL va Redis bilan, loyiha ildizidan:

```bash
docker compose -f infra/compose.test.yaml up --build --abort-on-container-exit --exit-code-from tests
docker compose -f infra/compose.test.yaml down
```

Bu environment biznes bazasidan ajratilgan. Docker bo‘lmasa, izolyatsiyalangan `_test` bazasi uchun `TEST_DATABASE_URL` (admin), `TEST_OWNER_DATABASE_URL`, `TEST_APP_DATABASE_URL`, `TEST_REDIS_URL` bering. Avval `backend/scripts/bootstrap_db.py`ni ADMIN_DATABASE_URL, DB_OWNER_PASSWORD va DB_APP_PASSWORD bilan bajaring. Keyin pytest ishga tushiriladi. Testlar bazani downgrade va qayta upgrade qiladi; haqiqiy ma’lumotga yo‘naltirmang.

Tekshirilgan holatlar: normalized email/phone login, password/token hashlar, token imzosi/audience/issuer/expiry, refresh replay va parallel refresh, logout, boshqa user sessionini revoke qila olmaslik, barcha yetti rol, tenant ID almashtirish, RLS read/write bloklash, context reset, last-owner concurrency, audit append-only, rate limit, Redis uzilishida authni bloklash, schema drift va migration round-trip.

Joriy bajarishda PostgreSQL 16.2 va Redis 6.2.14 vaqtinchalik processlari ishlatildi. Docker mavjud emas edi: PostgreSQL 17/Redis 7 Compose image kombinatsiyasi hali containerda ishga tushirib tekshirilmagan. Uvicorn orqali haqiqiy HTTP readiness va OpenAPI 200 javobi tekshirildi.

## 8. Auth chegaralari va keyingi ish

Email/telefon tasdiqlash, OTP, password recovery va MFA hali yo‘q. `verified_at=null` bu holatni ochiq bildiradi. Ommaviy foydalanuvchilar uchun chiqarishdan oldin email/phone verifikatsiyasi va recovery yakunlanishi kerak. Hozirgi bosqich lokal/pilot backenddir.

Auth Bearer token ishlatadi; cookie login sessiyasi va web BFF hali yo‘q. Mobil klient tokenlarni secure storage’da, keyingi web esa server BFF’da saqlashi kerak. Auth rate limit Redisda IP va HMAC qilingan identifier bo‘yicha ishlaydi; Redis bo‘lmasa auth 503 beradi. Reverse proxy qo‘shilganda forwarded IP faqat ishonchli proxylar uchun sozlanishi kerak; hozir Uvicorn proxy headersga ishonmaydi.

Ilova loglariga password, token, request payload, SQL parametrlari va raw exception matni kirmaydi. Refresh tokenlarning ishlatilgan hashlarini session expiryga qadar saqlash replay aniqlash uchun zarur. Expired sessionlarni arxivlash/tozalash jobi hali qo‘shilmagan.

PHASE 3: mahsulot, ombor, boshlang‘ich qoldiq, kirim va average cost, manfiy stock himoyasi, ledger hamda filial doirasidagi vakolatlar. Bu bosqichda pul uchun Decimal va ombor postingida atomic/idempotent amallar yaratiladi.

Fayllar ro‘yxati: `docs/files.md`. Hamma kod paket ichida to‘liq. Git branch tavsiyasi: main/develop/feature; tashqi repository va production deployment hali yo‘q.
