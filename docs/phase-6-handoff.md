# PHASE 6 — Dashboard va hisobotlar

Versiya 0.6.0. Migratsiya qo‘shilmadi; Alembic head `0005_expenses_debts`. Hisobotlar mavjud o‘zgarmas savdo, xarajat, pul, qarz to‘lovi va ombor yozuvlaridan olinadi.

## Endpointlar

`GET /api/v1/dashboard`: tanlangan davr savdosi, xarajatlar, pul oqimi, qarzdorlik, ombor qiymati va ruxsat bo‘lsa foyda. Savdo kunlik/oylik qatori ham qaytadi.

`GET /api/v1/reports/{name}`: `sales`, `expenses`, `profit-loss`, `cashflow`, `debts`, `inventory`, `product-sales`, `product-profitability`.

`GET /api/v1/reports/{name}/export/xlsx` va `/export/pdf`: aynan shu ruxsatlar va filtrlar bilan yuklash.

Barcha endpointlarda Bearer token va X-Company-ID majburiy. Parametrlar: `date_from`, `date_to` (ISO sana), `branch_id`, `group_by=day|month`, `limit=1..100`, `after=UUID`. Odatiy davr shu oyning boshidan kompaniyaning bugungi sanasigacha. Davr 1–366 kun, 1970-yildan boshlab, kelajaksiz. Noma’lum parametr yoki noto‘g‘ri davr 422; begona/vakolatsiz filial 404.

Savdo kun/oy qatorlari bo‘sh kunlarni nol bilan to‘ldiradi. Boshqa listlar UUID cursori bilan; summary butun filtrlangan natijani jamlaydi, joriy sahifani emas. Excel maksimum 5000, PDF 1000 satr; oshsa filtrni toraytirish uchun 422 qaytadi. Eksport `after` qabul qilmaydi va yashirin truncation qilmaydi. Og‘ir fayl renderi threadpoolda.

## Hisoblash qoidalari

- Daromad — tanlangan davrning to‘liq posted savdo summasi (chegirmalardan keyin), shu jumladan nasiya. `paid_at_sale/credit_at_sale` dastlabki posting snapshotlari.
- COGS — sale item/sale postingidagi muzlatilgan tannarx. Joriy katalog narxidan olinmaydi.
- Yalpi foyda = daromad − COGS. Xarajatlar to‘liq expense summasi bilan bir marta tan olinadi; keyingi kreditor to‘lovi yana xarajat emas.
- Operatsion natija = yalpi foyda − xarajat + ombor write-off/adjustmentining imzolangan qiymati. Receipt, opening va ichki transfer P&Lga kirmaydi.
- Bu boshqaruv P&Lidir; amortizatsiya, soliq, to‘liq davr yopish va bosh kitob mavjud emas. Rasmiy soliq yoki balans hisoboti deb ishlatilmaydi. Tovar receiptini yana expense qilib kiritish xarajatni takrorlaydi; ular alohida biznes operatsiyalaridir.
- Pul oqimi: oldingi yozuvlar davr boshidagi qoldiqni beradi. Davrning OPENING va TRANSFER summalari alohida, oddiy kirim/chiqimga qo‘shilmaydi. Barcha turlar bilan davr oxiri qoldig‘i reconcile qilinadi. To‘lov reversalining qarama-qarshi pul harakati hisoblanadi.
- Cashflow filial filtri **hisob egasi filialiga** tegishli; savdo/xarajat filtri hujjat filialiga tegishli. Umumiy kompaniya hisoblari filial filtri bilan kiritilmaydi, ASSIGNED scopega ham ochilmaydi.
- Qarzlar — date_to oxirigacha yaratilgan debt minus o‘sha vaqtgacha yozilgan net to‘lov/reversal. Posting snapshotidagi remaining_amount ishlatilmaydi. Muddati aynan date_toda bo‘lsa hali overdue emas. Yosh guruhlari: muddat yo‘q, muddati kelmagan, 1–30, 31–60, 61–90, 90+ kun. Boshlang‘ich qarzlar kiradi; pul/P&Lga avtomatik ta’sir qilmaydi.
- Ombor — date_to oxirigacha ledger deltalari, vakolatdagi omborlar bo‘yicha mahsulot kesimida. Turli birlikdagi mahsulot miqdorlari umumiy dona sifatida qo‘shilmaydi. Minimal qoldiq va nomlar joriy katalogdan; tarixiy narxlar qayta hisoblanmaydi.
- Mahsulot hisobotida summalar sale-line snapshotlaridan. Nom/SKU joriy katalog nomidir; turli davrda o‘zgargan birliklar miqdori jamlanmaydi.
- Davr chegaralari kompaniyaning vaqt zonasida lokal yarim tun: [start, keyingi kun). Har hisobot barcha SELECTlar uchun bitta REPEATABLE READ, READ ONLY tranzaksiyasida ishlaydi; parallel posting bir javobning turli summalariga aralashmaydi.

## Xavfsizlik va eksport

OWNER/DIRECTOR/ACCOUNTANT hamma hisobotlarni o‘z scope doirasida ko‘radi. MANAGER/VIEWERda tannarx, ombor qiymati va foyda API/dashboard/eksportda yashiriladi; foyda endpointi 403. CASHIER/WAREHOUSE_MANAGERga umumiy moliyaviy reportlar ochilmaydi. Tenant RLS va filial cheklovlari SQL aggregationdan oldin qo‘llanadi.

Excel matn kataklari formulaga aylantirilmaydi, hatto nom `=HYPERLINK` bilan boshlansa ham. Pul/miqdor decimal string sifatida saqlanadi, Excelning 15 xonali raqam cheklovi summani buzmaydi. PDFda barcha nomlar markupdan escape qilinadi, URL/rasmlar bajarilmaydi. Unicode DejaVu Sans fonti Docker imagelarida o‘rnatiladi. Javoblar `Cache-Control: no-store`.

## Tekshiruv va ishga tushirish

`python scripts/verify.py`. Readme’dagi Docker Compose ishga tushirish tartibi saqlanadi. openpyxl/reportlab va ularning dependencylari uv.lock bilan mahkamlangan. Birinchi CI 37804392067, commit 736fee73cc8e7c884c58059fef59b1714e9f5d84: 228 passed, 0 failed/error/skipped, 82 integratsiya, 39 haqiqiy HTTP so‘rov. Line coverage 96.77%, branch 88.45%. Yakuniy sana/eksport tuzatishlari bilan CI 37805166982, commit 650f315921aa24151beac16f1c8299c95b9ba77d: 229 passed, 0 failed/error/skipped. Doimiy qayd phase-6-verification.jsonda.

Sinovlar nasiya va qisman to‘lov, reversal, manual opening, ichki transfer, write-off, P&L/pul ajratilishi, tarixiy cutoff, pagination summary, rollar, filial, begona tenant, Excel formula injection va Unicode PDFni tekshiradi. PDF namunasi render qilinib vizual ko‘rildi.

Keyingi bosqich: ruxsatli tool layer bilan AI Buxgalter; moliyaviy amal faqat aniq draft tasdiqlangandan keyin.
