# PHASE 4 — topshirish va ochiq tekshiruvlar

Sana: **04.10.2026**. Versiya: **0.4.1**. Holat: **kod va majburiy test runner tayyor; PostgreSQL integratsion tekshiruvi yakunlanmagan**.

## 0.4.1 yangilanishi

Oldingi test fixturelari faqat ayrim DB URLlarining `_test` nomini tekshirar edi. Endi har qanday integration konfiguratsiyasi mavjud bo‘lsa, barcha admin/owner/app URLlari bir xil host, port va `_test` bazasiga tegishli bo‘lishi tekshiriladi. App va owner uchun alohida rol nomlari talab qilinadi; libpq query parametrlari orqali boshqa host/bazaga yo‘naltirish rad etiladi. Redis faqat ajratilgan DB 15 bilan qabul qilinadi. Tekshiruv tarmoqqa ulanish va migratsiyadan oldin bajariladi.

`--require-integration` rejimida yetishmayotgan sozlamalar, integration test tanlanmaganligi, collect-only, skip va xfail muvaffaqiyat qaytarmaydi. Bu holatlar hamda to‘liq runnerning skip/HTTP xatosida to‘xtashi **25 yangi regression test** bilan tekshirildi. Ushbu testlardagi sun’iy pytest probe’lar yoki runner stublari haqiqiy PostgreSQL sinovi sifatida hisoblanmaydi.

`scripts/verify.py` alohida Compose project yaratadi va tozalaydi. `backend/scripts/verify_backend.py` lock/lint/format → role bootstrap → barcha testlar → live HTTP ketma-ketligini bajarib, JSON/JUnit/coverage/log natijalarini saqlaydi. `backend/scripts/smoke_http.py` alohida Uvicorn process orqali login, kirim, bo‘lib to‘langan savdo, nasiya, retry, transfer va qoldiq yetishmasligidagi rollbackni tekshirish uchun yozildi. API processiga faqat cheklangan app DB roli beriladi.

GitHub Actions workflow shu runnerga ulangan. **Docker/CI va live HTTP ssenariysining haqiqiy servislar bilan muvaffaqiyatli ishlashi hali tasdiqlanmagan.** Lokal preflightda backend runner ham, Docker launcher ham to‘g‘ri `blocked`, exit code 2 qaytardi. Migratsiya head’i hamon `0004_sales_cash`; yangi biznes jadvali yoki endpoint yo‘q.

## Natija

Savdo postingi, chegirma taqsimoti, COGS snapshot, bo‘lib to‘lash, dastlabki nasiya qarzi, mijozlar katalogi, CASH/BANK/CARD/OTHER hisoblar, boshlang‘ich pul qoldig‘i, ichki transferlar va ularning API ro‘yxatlari qo‘shildi. Oldingi auth, company, RBAC, inventory va Decimal qoidalari saqlangan.

Yangi modullar: `customers`, `cash`, `sales`, `debts`. `accounting`ga durable `CommandKey` qo‘shildi. Umumiy pagination/headerlar `common/api.py`, canonical request hash `common/idempotency.py`ga ajratildi. PHASE 3 inventory idempotency kalitlari o‘z jadvalida qoldi; ularning hash shakli saqlandi.

## Amalga oshirilgan hisoblash qoidalari

Sale/items, inventory ledger, stock projection, payment/allocation, money ledger, financial account, debt, command key va audit bitta transaction sessiondan foydalanadi. Ichki servicelar commit qilmaydi. Tenant mutatsiyalari company row lock orqali ketma-ketlanadi; stock va account locklari deterministik UUID tartibida olinadi.

Satr chegirmasi va hujjat chegirmasi alohida. Hujjat chegirmasi integer tiyinlar bilan mutanosib taqsimlanadi. Eng katta qoldiq usuli kichik summalarda oxirgi satrning manfiy chiqishiga yo‘l qo‘ymaydi: to‘rtta 0.01 satrga 0.02 chegirma to‘g‘ri taqsimlanadi. Bu PHASE 0dagi oddiy oxirgi-satr qoldig‘i g‘oyasini aniqlashtiradi.

Server jami summani hisoblaydi. Klient COGS, total, paid_amount, debt_amount, branch yoki statusni tayinlay olmaydi. Katalogdan farqli narx yoki chegirmaga OWNER/ACCOUNTANT/MANAGER ruxsatli. CASHIER faqat joriy katalog narxi bilan ishlaydi. `price` tashlab ketilsa serverdagi amaldagi narx olinadi.

Ombor COGS qiymati va mahsulot rekvizitlari savdoda muzlatiladi. Keyingi kirim yoki katalog o‘zgarishi eski savdoni o‘zgartirmaydi. Partial payment uchun jami qabul qilingan puldan qolgan qismga debt yaratiladi. Sale moliyaviy maydonlari posting paytidagi snapshot; qarzning keyingi to‘lov lifecycle’i PHASE 5 vazifasi.

Pul o‘tkazmasi ikki ledger satridan iborat: OUT va IN. U daromad/xarajat deb tasniflanmaydi. Manba yoki qabul hisobida xato bo‘lsa ikkalasi rollback qilinishi uchun yozilgan. Hisob balansi manfiy bo‘lolmaydi; boshqa tenant hisobiga composite FK va application scope to‘sqinlik qiladi.

## Migratsiya

Revision: `0003_inventory → 0004_sales_cash`.

| Yangi jadval | Vazifa |
|---|---|
| parties | Hozir customer; supplier kengaytmasi uchun umumiy kontragent modeli |
| financial_accounts | Hisob, filial/kassir biriktirish va balance projection |
| money_transactions | O‘zgarmas pul harakatlari |
| account_transfers | Ichki o‘tkazma hujjati |
| payments | Savdoda qabul qilingan to‘lov |
| payment_allocations | Paymentni salega biriktirish |
| sales | O‘zgarmas savdo sarlavhasi |
| sale_items | Narx, rekvizit va COGS snapshotlari |
| debts | Nasiya uchun dastlabki RECEIVABLE |
| command_keys | Muvaffaqiyatli moliyaviy buyruqlarning idempotency yozuvi |

Har bir yangi tenant jadvalida FORCE RLS va tegishli composite FK bor. App roliga SELECT/INSERT; UPDATE faqat party va financial account uchun. Posted sale/payment/debt/ledger/command hujjatlariga UPDATE/DELETE granti yo‘q. Hozir debt o‘zgarmas boshlang‘ich yozuv; keyingi lifecycle uchun yangi migration zarur.

Offline upgrade/downgrade SQL yaratish unit testi o‘tdi. **Haqiqiy PostgreSQLda yangi migratsiyani qo‘llash, downgrade/upgrade round-trip va Alembic schema drift tekshiruvi bu safar bajarilmadi.**

## Bajarilgan tekshiruvlar

| Tekshiruv | Natija |
|---|---|
| Pytest | **109 passed, 56 skipped**, 1 deprecation warning |
| Sof savdo hisoblash domeni | **100%** line/branch coverage |
| Umumiy backend coverage | **57%**, integration testlar kirmagan |
| 500 deterministik savatdagi chegirma invariantlari | O‘tdi |
| 0.01 satrlar, maksimal summalar, nol chegirma | O‘tdi |
| Qisman/to‘liq/nol to‘lov va nasiya validatsiyasi | O‘tdi, sof domen testi |
| Request hash: decimal, sana, satr tartibi, opening target | O‘tdi |
| Schema: duplicate items/accounts, float, client total | O‘tdi |
| Ruff lint va format | O‘tdi |
| `uv lock --check --offline` | O‘tdi |
| OpenAPI generatsiyasi | 0.4.1, **45 path / 60 amal** |
| Majburiy test rejimi va runner himoyalari | 25 yangi regression test o‘tdi |
| Servissiz backend/Docker runner | Ikkalasi `blocked`, exit code 2; kutilgan natija |
| Haqiqiy DB bilan Uvicorn readiness / HTTP smoke | **Bajarilmadi** |

`test-results.txt` joriy natijadir. PHASE 3ning 96 passed / 96% hisoboti `phase-3-test-results.txt`da tarixiy qayd sifatida saqlangan; u yangi kodni tekshirgan deb ko‘rsatilmaydi. Starlette TestClient/httpx deprecation warningi testni to‘xtatmadi.

## Nega PostgreSQL sinovlari ochiq qoldi

Yangi execution muhiti UID/GID xaritasida faqat rootga ega. PostgreSQL initdb/pg_ctl oddiy foydalanuvchi talab qiladi. Test katalogini `nobody` foydalanuvchisiga berish muvaffaqiyatsiz bo‘ldi; oddiy user namespace yaratish ham Operation not permitted qaytardi. Docker bajariluvchi fayli yo‘q. PostgreSQLning root himoyasi o‘zgartirilmadi. Shu sabab live DB/Redis testlari o‘tgan deb da’vo qilinmaydi.

## Yozilgan, ammo bu safar bajarilmagan integratsion testlar

Yangi `tests/integration/test_sales_cash.py`da 17 ta test holati bor. Barcha bosqichlar bilan birga 56 integration test kutmoqda.

- Savdo + split payment + nasiya + weighted COGS + stock qiymati.
- Payment allocation yig‘indisi, balansning pul ledgeriga mosligi.
- Bir kalit uchun 4 parallel savdo retry; 10 qoldiqdan parallel chiqim.
- Ikkinchi mahsulotda yetishmovchilik va audit xatosida to‘liq rollback.
- Original javob, o‘zgargan body uchun conflict va tarixiy snapshot.
- Opening bir marta, parallel transfer, destination overflowda source rollback.
- Kassirning o‘z hisoblari, filial scope’i, narx/chegirma/private field cheklovi.
- Yetti rol, boshqa tenant IDlari, scope o‘zgarganda retry himoyasi.
- Customer/account archive, version conflict va sale pagination.
- Kontekstsiz RLS, moliyaviy hujjatlarni UPDATE/DELETE qilish taqiqi, nonnegative balance.

Bular yozilgan testlardir; ishlashi hali haqiqiy PostgreSQLda tekshirilishi shart.

## Keyingi aniq qadam

Python va Docker bo‘lgan muhitda loyiha ildizidan:

```bash
python scripts/verify.py
```

Kutiladigan muvaffaqiyat mezoni: **165 passed, 0 skipped/xfail va live HTTP smoke passed**. Muammo chiqsa kod va testni haqiqiy sababga ko‘ra tuzating; testni skip qilish yoki app roliga superuser/BYPASSRLS berish bilan yopmang. `artifacts/verification/verification.json` va `launcher.json` ikkalasi `passed` bo‘lishi kerak. Qo‘shimcha ko‘rsatma: `phase-4-verification-guide.md`. Shundan keyin PHASE 4 tekshiruv darvozasi yopiladi.

Keyingi reja: **PHASE 5 — Expenses + Debts**, jumladan xarajatlar, qarzni qisman to‘lash va nazoratli reversal. Joriy `remaining_amount`ni qo‘lda o‘zgartirib yoki eski savdoga yana POST yuborib to‘lov yozilmaydi.

## Hali qo‘shilmaganlar

Returns/refund siyosati oldingi arxitekturada kelishish uchun ochiq qoldirilgan. Ushbu bosqich returns postingni yoqmaydi. Expense, payable, keyingi debt payment/reversal, draft/backdating, fiscal receipt, tax, bank API, full double entry, AI va UI hali yo‘q. CASH/BANK/CARD/OTHER faqat ichki qo‘lda yuritiladigan hisoblar. Auth verifikatsiya/recovery/MFA ham avvalgi cheklov bo‘lib qoladi. Production deployment va load test bajarilmadi.
