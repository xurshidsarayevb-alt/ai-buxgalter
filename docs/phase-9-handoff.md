# 9-bosqich — Web interfeys

Next.js 16.4, React 19.3, TypeScript, Tailwind 4.3 va TanStack Query. Barcha
dependency versiyalari `web/package.json` va `package-lock.json` da belgilangan.
Backend 0.9.0: DDL migratsiya yo‘q, `0007_documents_ocr` saqlanadi.

## Foydalanuvchi oqimlari

`/uz/{section}` va `/ru/{section}` yo‘llarida dashboard, sales, products,
inventory, finance, debts, customers, reports, ai, documents, settings mavjud.
Desktopda sidebar, telefonda pastki navigatsiya va barcha bo‘limlar menyusi bor.
Login/ro‘yxatdan o‘tish, parolni ko‘rsatish, kompaniya yaratish va tanlash,
filial/ombor/mahsulot/hisob yaratish interfeysdan bajariladi. Namuna raqamlar
foydalanuvchi hisobotiga aralashtirilmaydi; bo‘sh holat alohida ko‘rsatiladi.

Savdo bir nechta mahsulot va bo‘lingan to‘lovlarni, chegirma, mijoz va nasiya
muddatini qo‘llaydi. Omborda boshlang‘ich qoldiq, kirim, hisobdan chiqarish,
transfer va inventarizatsiya bor. Web ombor shakli har amal uchun bitta mahsulot
qabul qiladi; backendning ko‘p satrli API si saqlanadi. Inventarizatsiya joriy
stock version bilan yuboriladi. Xarajat va qarzda to‘liq/qisman to‘lov,
boshlang‘ich qarz, to‘lov va reversal alohida amallar.

Hisobotlarda filial/sana/kun-oy filtrlari, sakkiz hisobot (rolga ko‘ra), XLSX va
PDF yuklash bor. Dashboarddagi operatsion natija soliqlarni hisobga olgan sof
foyda yoki to‘liq akkruel P&L deb nomlanmaydi. Savdoning to‘langan/nasiya summasi
savdo vaqtidagi snapshot; keyingi tushum Qarzlar bo‘limida va pul oqimida ko‘rinadi.

AI suhbatlari foydalanuvchiga tegishli; qoidalar rejimi aniq yorliq bilan
ko‘rsatiladi. Javoblar HTML sifatida bajarilmaydi. Taklifning summa, kontragent,
filial va hisoblari ko‘rsatiladi; checkbox va alohida tasdiq kerak. OCR rasm
yuklash → o‘qilgan maydon/ball → qo‘lda tekshirish → taklif → tasdiq oqimini
ishlatadi. Rasm private API orqali olinib vaqtinchalik blob URL da ko‘rsatiladi.

## Sessiya va vakolat

Brauzer access/refresh token olmaydi. HttpOnly SameSite=Lax cookie tasodifiy
256-bit BFF session ID saqlaydi; productionda `__Host-`, Secure va Path=/
ishlatiladi. Redisda kalit SHA-256 bilan nomlanadi, qiymati mustaqil
`BFF_SESSION_KEY` bilan AES-256-GCM shifrlanadi. AAD sessiya kalitiga bog‘langan:
boshqa session qatoriga encrypted blob ko‘chirish rad qilinadi.

Har o‘zgartiruvchi so‘rov exact `APP_ORIGIN`, Fetch Metadata va sessiyaga
bog‘langan CSRF header bilan tekshiriladi. Login/register ham exact Origin
talab qiladi. Proxy faqat OpenAPI dan yaratilgan yo‘l/method allowlistni o‘tkazadi;
auth refresh va ixtiyoriy URL brauzerga ochilmagan. Redirect kuzatilmaydi.
JSON 128 KiB, document 10 MiB, body o‘qish 20 soniya bilan cheklangan.
API javoblari va shaxsiy sahifalar no-store. Scriptlar request nonce CSP bilan.

Refresh Redis distributed lock ostida amalga oshiriladi. Bir vaqtda kelgan
so‘rovlar yangi juftlikni qayta ishlatadi. Timeoutdan keyin ehtimol aylantirilgan
refresh token qayta ishlatilmaydi. Yangilash `SET XX`, yaratish `SET NX` bilan:
parallel logout o‘chirilgan sessiyani refresh qayta tiriltirmaydi.

UI menyulari API qaytargan permissionlar asosida. Backendning company RLS,
branch scope va role nazorati asosiy himoya bo‘lib qoladi. Kompaniya yoki scope
o‘zgarsa query cache almashtiriladi. Tannarx vakolatsiz foydalanuvchiga ko‘rsatilmaydi.

## Pul va qayta yuborish

Summalar APIga decimal string sifatida yuboriladi. Decimal.js 60 raqam aniqligi
bilan preview hisoblaydi; backend qayta hisoblaydi. Diagramma balandligi uchun
Number ishlatilishi pul qiymatining saqlanishiga ta’sir qilmaydi; matnlar exact.

Savdo satrida optional `expected_product_version` qo‘shildi. Narx yoki mahsulot
previewdan keyin o‘zgarsa backend 409 `PRODUCT_VERSION_CONFLICT` qaytaradi va
ledgerga yozmaydi. Muvaffaqiyatli oldingi idempotent so‘rov esa eski version bilan
ham ayni natijani qaytaradi. Eski API mijozlari uchun maydon optional. Maydon berilmasa, avvalgi idempotency hash o‘zgarmaydi; release oldidan yozilgan so‘rovni qayta yuborish xavfsiz.

Toifalar bo‘sh bo‘lsa, vakolatli foydalanuvchi xarajat shaklidan standart toifalarni qo‘shadi. Standartlar avtomatik moliyaviy yozuv yaratmaydi.

Moliyaviy amal previewdan so‘ng bitta UUID va muzlatilgan body bilan yuboriladi.
Brauzerning shu tabdagi sessionStorage navbati user/company bo‘yicha ajratilgan.
Yozishdan oldin navbat saqlanmasa so‘rov yuborilmaydi. Noaniq tarmoq xatosida
navbat va kalit saqlanadi, yangi amal bloklanadi; sahifa yangilangach ham ayni
so‘rovni tekshirish tugmasi chiqadi. Brauzer tabini yopish haqida ogohlantirish
bor. Bu web navbati to‘liq offline rejim emas: tab yopilganda sessionStorage
yo‘qolishi mumkin. Flutterning doimiy lokal outboxi 10-bosqichda.

## Ishga tushirish

Yangi muhit: `python scripts/setup_env.py`, so‘ng
`docker compose --env-file .env -f infra/compose.yaml up --build -d`.
Web: `http://localhost:3000/uz/dashboard`. Avvalgi `.env` faylni almashtirmang:
unga `APP_ORIGIN`, alohida Redis DB uchun `WEB_REDIS_URL`, mustaqil 64 hex
`BFF_SESSION_KEY` qo‘shing. Kalit yaratish:
`python -c "import secrets; print(secrets.token_hex(32))"`.
Hech biri `NEXT_PUBLIC_` o‘zgaruvchi bo‘lmasin.

Host development uchun `web/.env.example` dan mahalliy konfiguratsiya,
`npm ci`, `npm run dev`. Build `npm run build`, `npm run start`.
`npm run start` standalone serverni ishga tushiradi; build static fayllarni unga ko‘chiradi.
Backend OpenAPI o‘zgarsa `npm run api:types` yo‘l allowlisti va TypeScript
schema turlarini qayta yaratadi. `npm run format` formatlaydi.

Oddiy Compose development uchun. Staging/production APP_ORIGIN HTTPS, Redis
TLS/password, private S3 va backendning qat’iy DB/security sozlamalarini talab
qiladi. Public domain/server hamda email/SMS/LLM/S3 haqiqiy credentials berilmagan.
Public release account verification/recovery va keyingi xavfsizlik gate dan keyin.

## Tekshirish

`npm test`: pul aniqligi, AES authentication/AAD, production config, Origin/CSRF,
body limit va proxy allowlist. `npm run typecheck`, `npm run build`.
GitHub `Web verification`: haqiqiy PostgreSQL/Redis, role bootstrap, Alembic,
Uvicorn, production Next build va Chromium orqali besh kompleks ssenariy.
`Backend verification` mahsulot version konflikti/replay va avvalgi barcha
RLS/ledger/OCR testlarini bajaradi. Yakuniy sonlar va CI manbalari
`phase-9-verification.json` da saqlanadi; test o‘tmasdan bosqich tayyor deyilmaydi.

Texnik manbalar: [Next.js CSP](https://nextjs.org/docs/app/guides/content-security-policy),
[Route handlers](https://nextjs.org/docs/app/getting-started/route-handlers),
[Redis Node client](https://redis.io/docs/latest/develop/clients/nodejs/),
[Playwright CI](https://playwright.dev/docs/ci).

## Fayllar va API o‘zgarishi

- `web/src/components/`: auth/kompaniya qobig‘i, umumiy maydonlar, command preview va retry.
- `web/src/features/`: 11 biznes bo‘limining sahifalari.
- `web/src/app/api/`: login, logout, session, health va cheklangan backend proxy.
- `web/src/lib/server/`: shifrlangan Redis sessiyasi, refresh lock va konfiguratsiya.
- `backend/app/modules/sales/schemas.py` va `service.py`: optional mahsulot version tekshiruvi.
- `web/tests/`, `.github/workflows/web.yml`, `scripts/verify_web.py`: unit va haqiqiy brauzer tekshiruvlari.
- `infra/compose.yaml`, `web/Dockerfile`: frontendni backend bilan birga ishga tushirish.

To‘liq ro‘yxat `docs/files.md` da. FastAPI uchun yangi endpoint yo‘q; `POST /api/v1/sales` satri `expected_product_version` qabul qiladi. BFF manzillari backenddagi biznes API bilan bir xil emas: brauzer token olmasdan `/api/backend/*` orqali ishlaydi.

Keyingi bosqich — Flutter: shifrlangan SQLite, doimiy outbox, server bilan tasdiqlangan sync va foydalanuvchi ko‘radigan konfliktlar.
