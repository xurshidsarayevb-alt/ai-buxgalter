# PHASE 2 — topshirish qaydi

03.10.2026 · Backend v0.2.0 · O‘zbekcha.

## 1. Nima yaratildi

PHASE 1 saqlanib, auth va kompaniya boshqaruvi qo‘shildi. Argon2id hash; JWT access/refresh; DBda faqat refresh hash; rotation va replayda session revocation; 7 rol uchun permission xaritasi; company membership; branch API; append-only audit; PostgreSQL FORCE RLS; alohida DB owner/app rollari ishlaydi.

Mutatsiyalar explicit transaction bilan commit qilinadi. Bir xil refresh tokenning parallel so‘rovlari session qatorida lock olinishi orqali tartiblanadi. Replay topilganda session revocation avval commit qilinib, keyin 401 qaytariladi. Company yozuvlari parent row lock va membershipni qayta tekshirish bilan himoyalanadi; oxirgi faol OWNER saqlanadi.

## 2. Fayllar va kod

To‘liq ro‘yxat `files.md`da. Asosiy yangi fayllar:

| Yo‘l | Vazifa |
|---|---|
| `backend/app/core/security.py` | Argon2/JWT/hash |
| `backend/app/core/permissions.py` | RBAC |
| `backend/app/core/tenant.py` | Session va tenant transaction context |
| `backend/app/core/rate_limit.py` | Redisda auth limit |
| `backend/app/modules/auth/` | Models, schemas, service va router |
| `backend/app/modules/companies/` | Company/member/branch/audit |
| `backend/migrations/versions/0002_auth_tenants.py` | 7 ta jadval, constraint, RLS va GRANT |
| `backend/scripts/bootstrap_db.py` | Administrator bilan cheklangan DB rollarini tayyorlash |
| `scripts/setup_env.py` | Yangi dev muhit uchun random secretlar |
| `backend/tests/integration/test_auth_tenants.py` | Real DB bilan xavfsizlik va concurrency testlari |
| `backend/tests/unit/test_auth_security.py` | Token, input va Redis uzilishi sinovlari |

Config, app factory, API router, Alembic model importlari, lock-file, Docker/Compose va README ham yangilandi. Kodning o‘rniga pseudo-code berilmagan.

## 3. Migration

Zanjir: `0001_foundation` → `0002_auth_tenants`.

Yangi jadvallar: users, auth_sessions, refresh_tokens, companies, company_memberships, branches, audit_events. Tenant jadvallarida RLS enabled+forced. Audit membership havolasi composite FK bilan himoyalangan. Unique constraint nomlari barcha ustunlarni hisobga oladi.

Downgrade oldidan membership jadvaliga havola qiluvchi company SELECT policy olib tashlanadi. Haqiqiy test bazasida upgrade → downgrade → upgrade → `alembic check` o‘tdi. App kredensiallari schema/table yaratmaydi; yuqori vakolatli account API startupda rad etiladi.

## 4. API

`/api/v1` ostida 16 path, 20 HTTP amal: auth register/login/refresh/me/logout/sessions; company; memberships; branches; audit; health. To‘liq jadval READMEda, ishlayotgan API’dan olingan snapshot `openapi.json`da. Swagger orqali login qilib Bearer token bilan tekshirish mumkin.

## 5. Bajarilgan testlar

**64 passed, 0 skipped; coverage 87%.** Ruff lint va format tekshiruvlari o‘tdi. Xom natija: `test-results.txt`.

Muhim dalillar:

- Begona company header yoki resource IDsi bilan data olinmaydi; bodydan company_id qo‘shish rad etiladi.
- Cheklangan DB app roli RLS kontekstsiz branchlarni ko‘rmaydi; boshqa tenantga INSERT/UPDATE bloklanadi.
- Transaction tugagach kontekst reset qilinadi; audit UPDATE taqiqlangan.
- Refresh replay va parallel refresh session oilasini bekor qiladi; bekor session access tokeni ham ishlamaydi.
- Boshqa user sessionini revoke qilish mumkin emas.
- Parallel ikki OWNER demotionida kamida bitta OWNER qoladi.
- Rol/status o‘zgargach keyingi request yangi membership holati bilan tekshiriladi.
- Foydalanuvchi paroli Argon2id, refresh JWT SHA-256 hash ko‘rinishida saqlanadi.
- Noto‘g‘ri issuer/audience/imzo/expiry tokenlari rad etiladi; Redis uzilishida auth fail-closed.

Coverage butun rejalashtirilgan ERPga tegishli emas; faqat hozirgi backend fayllari. Testlar production xavfsizlik auditi o‘rnini bosmaydi.

Muhit: Python 3.12.14, PostgreSQL 16.2, Redis 6.2.14. Vaqtinchalik processlar sinovdan keyin to‘xtatildi. PostgreSQL 17/Redis 7 Docker tasvirlari uchun build/boot bu muhitda Docker yo‘qligi sabab bajarilmadi; Compose tuzilishi va fayl yo‘llari statik tekshirildi. Haqiqiy Uvicorn HTTP readiness va OpenAPI 200 qaytardi.

Test kutubxonasida httpx TestClient yo‘liga oid bitta deprecation warning bor; test muvaffaqiyatiga ta’sir qilmadi.

## 6. Ishga tushirish

Yangi muhitda loyiha ildizida:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

PHASE 1 bazasi mavjud bo‘lsa READMEdagi yangilash tartibiga amal qilinadi; mavjud `.env` va volume o‘chirilmaydi.

## 7. Chegaralar

Auth jadvallari global identity ma’lumotlaridir. Tenant RLS server tomonidan tekshirilgan transaction-local contextga tayanadi, RBAC application service’da bajariladi. DB login foydalanuvchiga berilmaydi. Membershipni aniqlash va kompaniya ro‘yxati uchun current-user read yo‘li mavjud.

Rollar hozir kompaniya darajasida. Branch assignment/scope keyingi ombor/savdo bosqichidan oldin qo‘shiladi. Email/telefon ownership verifikatsiyasi, recovery va MFA mavjud emas; user verified_at null. Cookie/BFF sessiyasi yo‘q, transport Bearer. Company PATCH hozir faqat nom/versionni yangilaydi. Web/mobile, mahsulot, moliyaviy operatsiyalar, OCR va AI hali yo‘q.

## 8. Keyingi bosqich

PHASE 3 — Products + Inventory: katalog, ombor, filial scope, stock ledger, opening/receipt, Decimal tannarx, manfiy qoldiq himoyasi, idempotency va concurrent stock testlari.

## Texnik manbalar

- [PyJWT usage](https://pyjwt.readthedocs.io/en/stable/usage.html)
- [Argon2-cffi password hashing](https://argon2-cffi.readthedocs.io/en/stable/howto.html)
- [PostgreSQL row security](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)

Mexanizmlar rasmiy hujjatlar bilan tekshirildi; loyiha uchun qo‘llangan xavfsizlik qoidalari va amalda bajarilgan testlar yuqorida alohida berilgan.
