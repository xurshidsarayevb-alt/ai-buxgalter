# PHASE 4 — topshirish va tekshiruv natijalari

Sana: **06.10.2026**. Versiya: **0.4.1**. Holat: **PostgreSQL/Redis integratsion tekshiruvi va haqiqiy HTTP smoke muvaffaqiyatli yakunlandi**.

[GitHub CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37431944734) · tekshirilgan commit `33e880d6bae9c9ec37972a0f0f8730dde99d5878`. **167 passed, 0 failed, 0 skipped/xfail**, 1 deprecation warning. Backend, launcher va cleanup: `passed`.

## 0.4.1 yangilanishi

Oldingi test fixturelari faqat ayrim DB URLlarining `_test` nomini tekshirar edi. Endi har qanday integration konfiguratsiyasi mavjud bo‘lsa, barcha admin/owner/app URLlari bir xil host, port va `_test` bazasiga tegishli bo‘lishi tekshiriladi. App va owner uchun alohida rol nomlari talab qilinadi; libpq query parametrlari orqali boshqa host/bazaga yo‘naltirish rad etiladi. Redis faqat ajratilgan DB 15 bilan qabul qilinadi. Tekshiruv tarmoqqa ulanish va migratsiyadan oldin bajariladi.

`--require-integration` rejimida yetishmayotgan sozlamalar, integration test tanlanmaganligi, collect-only, skip va xfail muvaffaqiyat qaytarmaydi. Bu holatlar hamda to‘liq runnerning skip/HTTP xatosida to‘xtashi **25 yangi regression test** bilan tekshirildi. Ushbu testlardagi sun’iy pytest probe’lar yoki runner stublari haqiqiy PostgreSQL sinovi sifatida hisoblanmaydi.

`scripts/verify.py` alohida Compose project yaratadi va tozalaydi. `backend/scripts/verify_backend.py` lock/lint/format → role bootstrap → barcha testlar → live HTTP ketma-ketligini bajarib, JSON/JUnit/coverage/log natijalarini saqlaydi. `backend/scripts/smoke_http.py` alohida Uvicorn process orqali login, kirim, bo‘lib to‘langan savdo, nasiya, retry, transfer va qoldiq yetishmasligidagi rollbackni tekshirish uchun yozildi. API processiga faqat cheklangan app DB roli beriladi.

GitHub Actions workflow shu runnerni Ubuntu 24.04da PostgreSQL 17 va Redis 7 konteynerlari bilan bajardi. Lock/lint/format, role bootstrap, pytest, live HTTP va cleanup o‘tdi. Migratsiya head’i `0004_sales_cash`; ushbu tuzatishda yangi biznes jadvali yoki endpoint qo‘shilmadi.

## CI aniqlagan ruxsat xatosi

05.10.2026dagi birinchi CI: **164 passed, 1 failed, 0 skipped**. `CASHIER` va `VIEWER` bir xil mutable `READ` setiga murojaat qilgan; kassir uchun `|=` bilan qo‘shilgan savdo/mijoz yozish ruxsatlari VIEWERga ham o‘tgan. `READ` va undan hosil bo‘lgan rol grantlari `frozenset` qilindi. Ikki yangi unit regression testi eski kodda xatoni qaytardi va tuzatishdan keyin o‘tdi. Mavjud integratsion rol testi endi mijoz yaratishni ham tekshiradi. Keyingi to‘liq CI barcha 167 test va live HTTP bilan o‘tdi. Hech bir test skip qilinmadi, DB app huquqlari kengaytirilmadi.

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

Offline SQL yaratish, haqiqiy PostgreSQLda migratsiyani qo‘llash, downgrade/upgrade round-trip va Alembic schema drift tekshiruvi o‘tdi.

## Bajarilgan tekshiruvlar

| Tekshiruv | Natija |
|---|---|
| Pytest | **167 passed, 0 failed, 0 skipped/xfail**, 1 deprecation warning |
| Sof savdo hisoblash domeni | **100%** line/branch coverage |
| Umumiy backend coverage | **95%** birlashgan line/branch; line 96.61%, branch 87.21% |
| Savdo posting servisi | **100%** line/branch coverage |
| PostgreSQL/Redis integratsion testlari | **56/56 o‘tdi** |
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
| Haqiqiy DB bilan Uvicorn readiness / HTTP smoke | **O‘tdi**, 26 hisoblangan API so‘rovi va readiness/OpenAPI |
| Docker launcher va test konteynerlarini tozalash | Ikkalasi **passed** |

`test-results.txt` joriy natijadir. PHASE 3ning 96 passed / 96% hisoboti `phase-3-test-results.txt`da tarixiy qayd sifatida saqlangan; u yangi kodni tekshirgan deb ko‘rsatilmaydi. Starlette TestClient/httpx deprecation warningi testni to‘xtatmadi.

## Oldingi lokal tekshiruv

04.10.2026dagi lokal tekshiruv 109 passed / 56 skipped / 57% coverage edi: muhit faqat root UIDni qo‘lladi va Docker yo‘q edi. Bu tarixiy natija endi joriy tekshiruv hisoblanmaydi. 06.10.2026da GitHub Actionsdagi alohida test muhiti barcha haqiqiy servis testlarini bajardi; PostgreSQL root himoyasi chetlab o‘tilmadi.

## Muvaffaqiyatli bajarilgan integratsion testlar

`tests/integration/test_sales_cash.py`dagi 17 ta holat va oldingi bosqichlar bilan jami **56 integration test** haqiqiy PostgreSQL/Redisda o‘tdi.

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

Live HTTP ssenariysi pytestdan alohida Uvicorn processda o‘tdi; uning coverage’i 95% pytest ko‘rsatkichiga qo‘shilmagan. To‘liq JSON qaydi: `phase-4-verification.json`.

## Qayta tekshirish va keyingi bosqich

Python va Docker bo‘lgan muhitda loyiha ildizidan:

```bash
python scripts/verify.py
```

Joriy muvaffaqiyat mezoni: **167 passed, 0 skipped/xfail va live HTTP smoke passed**. `artifacts/verification/verification.json`, `launcher.json` va cleanup holati `passed` bo‘lishi kerak. Runner bu mezondan o‘tdi; PHASE 4 tekshiruvi yopildi. Qo‘shimcha ko‘rsatma: `phase-4-verification-guide.md`.

Keyingi reja: **PHASE 5 — Expenses + Debts**. Ketma-ket ishlar:

1. Xarajat kategoriyalari, xarajat hujjati va kreditor yozuvlari uchun model/migratsiya.
2. Debitor/kreditor qarzini qisman yoki to‘liq to‘lash: alohida payment/allocation, pul ledgeri va qarz projectioni bitta tranzaksiyada.
3. Scope/RBAC, idempotency, ortiqcha to‘lov va parallel to‘lov himoyalari; nazoratli kompensatsion reversal qoidalari.
4. Haqiqiy PostgreSQL/Redis testlari, HTTP ssenariysi, API misollari va topshirish hujjatlari.

Joriy `remaining_amount`ni qo‘lda o‘zgartirib yoki eski savdoga yana POST yuborib to‘lov yozilmaydi. PHASE 5 kodi ushbu topshirishga kirmaydi.

## Hali qo‘shilmaganlar

Returns/refund siyosati oldingi arxitekturada kelishish uchun ochiq qoldirilgan. Ushbu bosqich returns postingni yoqmaydi. Expense, payable, keyingi debt payment/reversal, draft/backdating, fiscal receipt, tax, bank API, full double entry, AI va UI hali yo‘q. CASH/BANK/CARD/OTHER faqat ichki qo‘lda yuritiladigan hisoblar. Auth verifikatsiya/recovery/MFA ham avvalgi cheklov bo‘lib qoladi. Production deployment va load test bajarilmadi.
