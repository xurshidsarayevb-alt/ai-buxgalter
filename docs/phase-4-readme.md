# AI Buxgalter — PHASE 4

Versiya **0.4.1** · 06.10.2026 · Savdo va kassa backend, PostgreSQL/Redis bilan tekshirilgan.

Mahsulot sotish, sotilgan tovar tannarxi (COGS), satr va umumiy chegirma, naqd/bank/karta hisoblariga bo‘lib to‘lash, nasiya qarzining boshlang‘ich yozuvi, mijozlar, hisoblarning boshlang‘ich qoldig‘i va ichki pul o‘tkazmalari qo‘shildi. Paket PHASE 1–3 kodlarini ham o‘z ichiga oladi.

**Tekshiruv holati: 167 passed, 0 failed, 0 skipped/xfail.** Barcha 56 PostgreSQL/Redis integratsion test bajarildi. Umumiy line/branch coverage **95%**; savdo hisoblash domeni va posting servisi **100%**. Alohida Uvicorn orqali haqiqiy HTTP smoke ham o‘tdi. [GitHub CI natijasi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37431944734) · tekshirilgan commit `33e880d6bae9c9ec37972a0f0f8730dde99d5878`. Production deployment va yuklama testi hali bajarilmagan.

0.4.1da test ulanishlari xavfsizligi tuzatildi: admin, owner va app bir xil `_test` bazasiga ulanishi hamda Redis DB 15 ajratilgani tekshiriladi. To‘liq tekshiruvda birorta skip/xfail ham muvaffaqiyat hisoblanmaydi. Docker runner, GitHub Actions workflow va haqiqiy Uvicorn orqali savdo/kassa smoke ssenariysi qo‘shildi. API va biznes migratsiyasi o‘zgarmadi.

Birinchi CI tekshiruvi umumiy o‘zgaruvchan ruxsatlar to‘plami sabab CASHIER yozish ruxsatlari VIEWERga ham o‘tishini aniqladi. Bazaviy ruxsatlar `frozenset` bilan o‘zgarmas qilindi; savdo va mijoz yaratish uchun ikki regression test hamda haqiqiy API rol tekshiruvlari qo‘shildi. VIEWER endi bu amallarda 403 oladi, o‘qish huquqi saqlanadi. Lokal PostgreSQL cheklovi GitHub Actionsdagi alohida test konteynerlari orqali hal qilindi.

## To‘liq tekshiruvni qayta bajarish

Python 3.10+ va Docker Compose v2 bor kompyuterda repozitoriyning `ai-buxgalter` papkasida:

```bash
python scripts/verify.py
```

Windowsda kerak bo‘lsa `py scripts/verify.py` ishlating. Runner PostgreSQL 17 va Redis 7 bilan har safar alohida test muhitini yaratadi; tugagach faqat o‘sha test konteynerlarini tozalaydi. Testlar bazani downgrade/upgrade qiladi; haqiqiy biznes bazasiga yo‘naltirmang. Muvaffaqiyat mezoni — **167 test, 0 skipped/xfail**, so‘ng haqiqiy HTTP smoke muvaffaqiyati. 06.10.2026dagi CI shu mezondan o‘tdi; backend, launcher va cleanup holati `passed`.

Natijalar `artifacts/verification/`ga yoziladi: `launcher.json`, `verification.json`, `junit.xml`, `coverage.xml`, `smoke.json` va bosqich loglari. `passed` faqat barcha bosqich tugaganda yoziladi; Docker yo‘q bo‘lsa `blocked` va exit code 2 qaytadi. `docs/phase-4-verification-guide.md`da to‘liq tartib bor.

Kod [yopiq GitHub repozitoriyda](https://github.com/xurshidsarayevb-alt/ai-buxgalter). `Backend verification` workflow backend/runner o‘zgarishlariga push/PRda ishlaydi. `backend-verification` artifacti 14 kun saqlanadi; joriy natijaning doimiy qaydi `docs/phase-4-verification.json` va `docs/test-results.txt`da.

## Lokal ilovani ishga tushirish

Python 3.12+ va Docker Compose v2 mavjud bo‘lsa:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Windowsda kerak bo‘lsa `python` o‘rniga `py` ishlating. Setup mavjud `.env`ni almashtirmaydi. Eski muhitdan yangilaganda `.env` va PostgreSQL volumeni saqlang; real ma’lumotga migratsiya qilishdan oldin zaxira nusxa va integratsion tekshiruv kerak.

- Swagger: [http://localhost:8000/docs](http://localhost:8000/docs)
- Tayyorlik: [http://localhost:8000/api/v1/health/ready](http://localhost:8000/api/v1/health/ready)
- OpenAPI: `docs/openapi.json` — 0.4.1, 45 path / 60 HTTP amal.

Compose bootstrap → Alembic `0004_sales_cash` → backend ketma-ketligini bajaradi. Backend app roli superuser/BYPASSRLS/table-owner bo‘la olmaydi. PostgreSQL va Redis hostga port ochmaydi; backend localhost:8000da.

To‘xtatish: `docker compose --env-file .env -f infra/compose.yaml down`. `down -v` ma’lumotni o‘chiradi; oddiy to‘xtatishda `-v` ishlatmang. Migratsiya downgrade ham yangi biznes jadvallarini o‘chiradi.

## Birinchi savdo

1. Register va login qilib, Swagger Authorize maydoniga access tokenni bering.
2. Kompaniya, filial, ombor va mahsulot yarating. Keyingi so‘rovlarda `X-Company-ID` shart.
3. `/inventory/openings` yoki `/inventory/receipts` orqali omborga qoldiq kiriting.
4. OWNER `/financial-accounts` orqali CASH/BANK/CARD/OTHER hisobini yaratsin.
5. Nasiya savdosi uchun `/customers` orqali mijoz yarating.
6. `/sales`ga miqdorlar va haqiqatan qabul qilingan to‘lovlarni yuboring. Moliyaviy POSTlarda har bir yangi amal uchun yangi `Idempotency-Key` kerak.

To‘liq JSON misollar: `docs/phase-4-api-examples.md`. Oldingi auth va ombor ko‘rsatmalari: `docs/phase-2-readme.md`, `docs/phase-3-readme.md`.

Pul/miqdorlar oddiy decimal string yoki butun son bilan yuboriladi. Float, eksponent, minglik ajratgich va vergul qabul qilinmaydi. Javobda moliyaviy qiymatlar string: `"25000.00"`.

## Yangi endpointlar

Barcha yo‘llarga `/api/v1` qo‘shiladi.

| Method | Yo‘l | Vazifa |
|---|---|---|
| GET, POST | `/customers` | Umumiy mijozlar katalogi; `q` qidirish |
| GET, PATCH | `/customers/{id}` | Mijoz va `version` bilan tahrirlash/arxivlash |
| GET, POST | `/financial-accounts` | Vakolatdagi hisoblar; yangi hisobni OWNER yaratadi |
| GET, PATCH | `/financial-accounts/{id}` | Balans, holat va kassir biriktirish |
| POST | `/financial-accounts/{id}/opening` | Hali harakat bo‘lmagan hisobning boshlang‘ich qoldig‘i |
| GET, POST | `/account-transfers` | Ichki pul o‘tkazmalari |
| GET | `/account-transfers/{id}` | Ikkala hisobga vakolat bilan o‘tkazmani ko‘rish |
| GET | `/money-transactions` | Pul harakatlari; `account_id` filtri |
| GET | `/payments`, `/payments/{id}` | Savdoda qabul qilingan to‘lovlar va taqsimot |
| GET, POST | `/sales` | Savdolar; `branch_id`, `customer_id` filtrlari |
| GET | `/sales/{id}` | Savdo, muzlatilgan satrlar, to‘lovlar va debt ID |
| GET | `/debts`, `/debts/{id}` | Dastlabki debitor qarzlar; `party_id`, `overdue` filtrlari |

Listlarda `limit=1..100`, UUID `after` cursori va `meta.next_cursor` bor. Tartib ID bo‘yicha; vaqt bo‘yicha emas. Real to‘lov jo‘natish yoki bank API ulanishi yo‘q — bank/karta hisobi hozir qo‘lda yuritiladigan ichki hisobdir.

## Savdo hisoblash qoidalari

- Miqdor × birlik narxi har satrda 2 xonagacha `ROUND_HALF_UP` bilan yaxlitlanadi.
- Satr `discount_amount`i shu satrning umumiy chegirmasi; birlikka chegirma yoki foiz emas.
- Hujjat `discount_amount`i satr chegirmalaridan keyingi summalarga mutanosib taqsimlanadi. Integer tiyinlar va eng katta qoldiq usuli ishlatiladi; teng qoldiqlarda mahsulot UUIDsi hal qiladi. Taqsimot yig‘indisi aynan chegirmaga teng, hech bir satr manfiy bo‘lmaydi.
- `price` berilmasa amaldagi katalog narxi olinadi. Klient ko‘rsatayotgan narxni yuborishi narx o‘zgarganini aniqlashga yordam beradi. Katalogdan boshqa narx va chegirma uchun alohida rol ruxsati kerak.
- Backend jami summa va COGSni o‘zi hisoblaydi. Body orqali `total_amount`, COGS, branch ID yoki statusni belgilab bo‘lmaydi.
- COGS omborning saqlangan qiymatidan miqdorga mutanosib chiqariladi. Tovar nomi, SKU, birlik, narx va tannarx savdo satriga snapshot bo‘lib yoziladi.
- `payments` bo‘sh bo‘lishi yoki 1–10 hisobni ko‘rsatishi mumkin. Bir hisob takrorlanmaydi; summa musbat. To‘lovlar jami savdodan oshmaydi. Qaytimni alohida hisoblamaydi: sof qabul qilingan pulni yuboring.
- To‘liq to‘lanmagan savdoda `customer_id` shart. To‘lanmagan qism uchun RECEIVABLE qarz yaratiladi. `due_date` ixtiyoriy; to‘liq to‘langan savdoga berilmaydi.
- Sale `paid_amount`, `debt_amount`, `payment_status` — posting paytidagi holat. Dastlabki to‘lov `PaymentAllocation` bilan salega biriktiriladi; boshlang‘ich debt summasi faqat qolgan qismdir. Keyingi qarz to‘lovlari PHASE 5da qo‘shiladi.
- `is_overdue` kompaniyaning Asia/Tashkent sanasi bilan hisoblanadi. Settlement status va muddati o‘tganlik alohida. Hozir yangi qarz OPEN bo‘ladi.
- Savdo darhol POSTED, server vaqti bilan. Manfiy qoldiq, bekor qilingan mahsulot/ombor/hisob/mijoz va ortiqcha to‘lov rad etiladi. Narxi nol bo‘lgan yoki vakolatli rol to‘liq chegirma bergan tovar ham real COGS bilan yoziladi.

Sale, satrlar, inventory ledger, stock projection, payment/allocation, money ledger, account projection, debt, idempotency va audit bitta SQLAlchemy tranzaksiyasida yaratiladi. Kompaniya qatori locki yozuvlarni ketma-ketlaydi; ombor va hisob qatorlari barqaror UUID tartibida qulflanadi. Bir satr yoki audit xato bo‘lsa hammasi rollback qilinadi; PostgreSQL testlari bu holatlarni, parallel retry va qoldiqni ortiqcha sarflash himoyasini tasdiqladi.

## Hisoblar va xavfsizlik

| Rol | Savdo | Narx/chegirma | Hisob yaratish/biriktirish | Opening / transfer | Moliyaviy o‘qish |
|---|---|---|---|---|---|
| OWNER | Ha | Ha | Ha | Ha | Hammasi |
| DIRECTOR | Yo‘q | Yo‘q | Yo‘q | Yo‘q | Vakolatdagi filiallar |
| ACCOUNTANT | Ha | Ha | Yo‘q | Ha | Vakolatdagi filiallar |
| MANAGER | Ha | Ha | Yo‘q | Yo‘q | Vakolatdagi filiallar, COGS yashirin |
| CASHIER | Ha | Yo‘q | Yo‘q | Yo‘q | O‘z savdolari va biriktirilgan hisoblari |
| VIEWER | Yo‘q | Yo‘q | Yo‘q | Yo‘q | Vakolatdagi filiallar, COGS yashirin |
| WAREHOUSE_MANAGER | Yo‘q | Yo‘q | Yo‘q | Yo‘q | Ombor vakolatlari saqlanadi |

OWNER kassaga `cashier_membership_id` biriktiradi. Bu user ID emas, kompaniyadagi faol CASHIER a’zoligi UUIDsi. Kassir hisobi filialga tegishli bo‘lishi kerak. Kassirning filial scope’i ham shu filialni ochishi shart; bo‘sh ASSIGNED ruxsat bermaydi. O‘ziga biriktirilmagan hisobga to‘lov qabul qila olmaydi.

`branch_id=null` umumiy hisob faqat ALL scope bilan ko‘rinadi. Scope/assignment tekshiruvi har retryda ham qayta bajariladi. Savdo detailida barcha to‘lov hisoblariga vakolat kerak; filiallararo o‘tkazma detailida ikkala hisobga ham vakolat kerak. Pul harakatlari ro‘yxati ruxsatdagi hisob satrini ko‘rsatadi.

Mijoz katalogi kompaniya uchun umumiy. Kamida bitta filial yoki ALL vakolati bilan mijoz yaratish mumkin. Mavjud mijozni global tahrirlash/arxivlash ALL talab qiladi. Kassir va VIEWERga address/notes berilmaydi; kassir bu maydonlarni yozolmaydi. Tannarx va yalpi foydani OWNER/DIRECTOR/ACCOUNTANT ko‘radi.

Hisob boshlang‘ich qoldig‘i faqat oldin hech bir pul harakati bo‘lmaganida yoziladi. Balans nolga qaytishi qayta opening huquqini bermaydi. Metadata o‘zgarishi openingni bloklamaydi. Hisoblar manfiy bo‘lolmaydi; yopishdan oldin qoldiqni nolga tushirish kerak. Ichki transferda bir OUT va bir IN yoziladi; ular daromad/xarajat emas.

Moliyaviy idempotency doirasi: kompaniya + user + amal turi + kalit. Kalit 8–128 belgili A–Z/a–z/0–9/underscore/defis. Retryda xuddi shu body va kalit kerak. Decimal ortiqcha nollari, mahsulot va to‘lov satrlari tartibi normallashtiriladi. Boshqa body bilan shu kalit 409; muvaffaqiyatsiz tranzaksiya kalitni band qilmaydi. Opening kaliti account IDga ham bog‘langan.

## Migratsiya, testlar va chegaralar

`0004_sales_cash` o‘nta jadval qo‘shadi: parties, financial_accounts, money_transactions, account_transfers, payments, payment_allocations, sales, sale_items, debts, command_keys. Yangi tenant jadvallarda FORCE RLS, composite foreign keylar va summaga CHECKlar yozilgan. DB app roliga moliyaviy hujjatlarni UPDATE/DELETE qilish granti berilmagan; faqat party va account projectionlari yangilanadi. Grant/RLS/lock ishlashi, migratsiya downgrade/upgrade round-trip va Alembic schema drift haqiqiy PostgreSQLda tekshirildi.

Servislarsiz tekshirish:

```bash
cd backend
uv sync --frozen
uv run --frozen ruff check app tests migrations scripts
uv run --frozen ruff format --check app tests migrations scripts
uv run --frozen pytest -q --cov=app --cov-report=term-missing
```

Oxirgi buyruqda barcha test servis sozlamalari yo‘q bo‘lsa integration testlar SKIPPED bo‘ladi. Qisman yoki noto‘g‘ri sozlama esa darhol xato. To‘liq test uchun README boshidagi `python scripts/verify.py`ni ishlating. Barcha testlar, live HTTP smoke va cleanup birga o‘tishi shart; 06.10.2026dagi CI natijasi 167 passed bo‘ldi.

Qaytarish/reversal, keyingi debt payment, xarajat, kreditor, to‘liq buxgalteriya, soliq, fiskal chek, bank integratsiyasi, UI va AI bu bosqichga kirmaydi. Qaytarishning pul/qarz siyosati kelishilmagani sababli returns posting yoqilmadi. Auth verifikatsiya, recovery va MFA ham hali yo‘q.

Kod va tekshiruv qaydi: `docs/phase-4-handoff.md`. Natijalar: `docs/test-results.txt`. Fayllar: `docs/files.md`. PHASE 4 tekshiruvi yakunlandi. Keyingi bosqich — **PHASE 5: Expenses + Debts**.
