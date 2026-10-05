# PHASE 3 topshirish qaydi

Sana: 03.10.2026. Versiya: **0.3.0**. Holat: lokal/pilot backend bosqichi yakunlangan.

## Yetkazilgan natija

Mahsulot/kategoriya katalogi, SKU/barkod uniqueness, filial omborlari, rol va filial doirasidagi vakolatlar, boshlang‘ich qoldiq, kirim, hisobdan chiqarish, ichki ko‘chirish, inventarizatsiya, qoldiq va kam qolgan mahsulotlar ro‘yxati, hujjat va harakatlar tarixi.

Hujjat o‘tkazish atomik: `BusinessOperation` + `StockDocument` + satrlar + `InventoryTransaction` + `InventoryStock` + `IdempotencyRecord` + audit. Posting jadvallarini DB app roli UPDATE/DELETE qila olmaydi. Xato yoki audit muvaffaqiyatsiz bo‘lsa butun tranzaksiya qaytariladi. Ombor qiymati uchun float ishlatilmaydi. Kiritishdagi katta eksponentli satrlar Decimalni ulkan satrga yoyishidan oldin bloklanadi.

Migratsiya: **0002_auth_tenants → 0003_inventory**. O‘nta yangi jadval va `company_memberships.scope_mode` qo‘shildi. Hamma yangi tenant jadvalida FORCE RLS, tenant foreign keylarda composite `(company_id, id)` mavjud. Bu DB darajasida kompaniyalar aralashishini cheklaydi; filial/field ruxsatlari API qatlamida.

## Tekshiruv dalillari

| Tekshiruv | Natija |
|---|---|
| To‘liq pytest | **96 passed**, integration testlar skipped emas |
| Umumiy line + branch coverage | **96%** |
| Ombor hisoblash domeni | **100%** coverage |
| Ombor posting service | **98%** coverage |
| Ruff lint / format | O‘tdi |
| `uv lock --check --offline` | O‘tdi; dependency versiyalari saqlangan |
| Alembic upgrade → downgrade base → upgrade → check | O‘tdi, schema drift yo‘q |
| PostgreSQL | 16.2, alohida vaqtinchalik `_test` baza |
| Redis | 6.2.14, alohida vaqtinchalik process |
| HTTP Uvicorn smoke | readiness 200, OpenAPI 200 |
| OpenAPI | Versiya 0.3.0; **31 path / 40 HTTP amal** |

To‘liq pytest chiqishi `test-results.txt`da. Coverage thread va SQLAlchemy greenletlarini kuzatadigan qilib sozlandi. Starlette TestClientning httpx bo‘yicha bitta deprecation warningi bor; testlar muvaffaqiyatli. Dependency almashtirish bu bosqichga kiritilmadi.

Asosiy integration ssenariylar:

- 10 × 10 va 10 × 20 kirimidan 20 dona / 300 qiymat / 15 tannarx.
- Ko‘chirishda manba va qabul qiymatlarining aynan tengligi; stock qiymati va miqdorining ledger yig‘indilariga mosligi.
- Bir kalit bilan 4 parallel retry: faqat bitta hujjat va bitta posting.
- 10 donadan ikki parallel 7 donalik chiqim: bittasi 201, ikkinchisi 409; qoldiq 3.
- Ikkinchi satrda qoldiq yetishmasa, birinchi satr ham rollback; o‘sha kalitni keyin ishlatish mumkin.
- Audit yozishda sun’iy xato: allaqachon flush qilingan hujjat/ledger/stock/biznes operatsiyasi rollback.
- Qisman va oxirgi chiqimda yaxlitlash qoldig‘i, version conflict, ortiqcha sanov tannarxi, boshlang‘ich qoldiqni takrorlashni bloklash.
- Kompaniya va filial IDlarini almashtirish, boshqa tenant FKsi, RLS kontekstsiz o‘qish, UPDATE/DELETE va manfiy stock cheklovlari.
- Yetti rol; narx/tannarxni yashirish, filial vakolati bekor qilingandan keyin retry bloklanishi.
- SKU/barkod/kategoriya uniqueness, kategoriya ota IDsi, qidirish, cursor pagination, kirim bo‘lmagan mahsulotlarning low-stock ro‘yxati, arxiv holatlari.
- Oldingi auth, refresh rotation/replay, company, session, rate limit va audit regression testlari.

## Muhim chegaralar

Bu bosqich barcha biznes funksiyalari yoki production tizim tayyor degani emas. UI, savdo, kassa, qarz, soliq/VAT, double-entry jurnal, AI, OCR va mobil ilova hali yo‘q. Ombor kirimi yetkazib beruvchi qarzini yaratmaydi.

Bir kompaniyadagi yozuvlar company row lock bilan ketma-ketlanadi. Bu serializable biznes natijani soddalashtiradi, lekin SQL isolation darajasi odatdagi READ COMMITTED; umumiy serializable isolation yoki katta yuklama benchmarki da’vo qilinmaydi. Ombor qatorlari ham deterministik tartibda lock qilinadi. Lockni maydaroq qilish keyingi optimizatsiya bo‘lishi mumkin.

Hujjatlar darhol POSTED, server sanasi bilan. Bekor qilish/reversal, draft, backdating, partiya/seriya, yaroqlilik muddati, manfiy stock rejimi va avtomatik qarz/kassa integratsiyasi yo‘q. Kategoriya tahriri/o‘chirish va omborni boshqa filialga ko‘chirish yo‘q. Mahsulotning SKU/birligi o‘zgarmaydi; satrlarda unit snapshot yo‘qligi sababli birlikni o‘zgartirishga API ruxsat bermaydi.

Tannarx xarid narxidan mustaqil: kirimning `unit_cost` maydoni bilan belgilanadi. Sanovdagi hujjat qiymati mutlaq o‘zgarishlar yig‘indisi. Kurs, valyuta konvertatsiyasi va FIFO qo‘llanmaydi. UZS, 2 kasrli pul hisoblash ishlatiladi.

Yangi CASHIER/WAREHOUSE_MANAGER bo‘sh ASSIGNED bilan boshlaydi. Oldingi PHASE 2 a’zolari ALL bo‘lib qoladi. OWNER yangilashdan keyin filial doiralarini tekshirishi kerak. API app DB credentials ishonchli serverda qoladi; app roli o‘ziga berilgan `app.company_id` kontekstini ishlatadi.

Docker bu muhitda mavjud emas edi; Compose’dagi PostgreSQL 17 / Redis 7 image kombinatsiyasi ishga tushirib tekshirilmagan. Production joylashtirish bajarilmadi. Auth verifikatsiya/recovery/MFA cheklovlari oldingi bosqichdan saqlanadi.

## Keyingi bosqich

**PHASE 4 — Sales + Cash**: savdo hujjati, savdo satrlari, kassalar/to‘lovlar va qoldiqni kamaytirishni yagona operatsiya/idempotency/audit modeli bilan ulash. Savdo qaytarmalari va bekor qilish qoidalarini mavjud ombor tarixini o‘zgartirmaydigan kompensatsion postinglar bilan belgilash.

Bu paketda PHASE 4 bajarilgan deb ko‘rsatilmagan. To‘liq kod, dependency lock, migratsiyalar, Docker sozlamalari, testlar, README va API misollari mavjud.
