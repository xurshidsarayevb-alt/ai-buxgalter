# AI Buxgalter — PHASE 3

Versiya **0.3.0** · 03.10.2026 · Python 3.12 / FastAPI / PostgreSQL / Redis.

Mahsulotlar katalogi, kategoriyalar, filial omborlari, boshlang‘ich qoldiq, kirim, hisobdan chiqarish, ko‘chirish va inventarizatsiya yaratildi. Har bir ombor hujjati qoldiq, harakatlar reyestri, biznes operatsiyasi, idempotency yozuvi va audit bilan bitta DB tranzaksiyasida saqlanadi. Paket oldingi bosqichlardagi auth va kompaniya kodlarini ham o‘z ichiga oladi.

**96 ta test o‘tdi; umumiy coverage 96%.** Test chiqishi `docs/test-results.txt`da.

Bu lokal/pilot **backend API**. Web/mobile interfeys, savdo, kassa, qarzlar, umumiy buxgalteriya provodkalari va AI hali yo‘q. Keyingi bosqich — PHASE 4: Sales + Cash.

## Ishga tushirish

Python 3.12+ va Docker Compose v2 mavjud kompyuterda ZIPni ochib, `ai-buxgalter` papkasida:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build
```

Windowsda kerak bo‘lsa `python` o‘rniga `py` ishlating. Setup script mustaqil tasodifiy secretlar yaratadi va mavjud `.env`ni almashtirmaydi. `.env.example`dagi GENERATE qiymatlari bilan ishga tushirmang.

- Swagger: [http://localhost:8000/docs](http://localhost:8000/docs)
- Tayyorlik: [http://localhost:8000/api/v1/health/ready](http://localhost:8000/api/v1/health/ready)
- Schema: `docs/openapi.json`

Compose PostgreSQL → bootstrap → Alembic `0003_inventory` → backend ketma-ketligini bajaradi. Backend oddiy app roli bilan ishlaydi; superuser, BYPASSRLS yoki table-owner hisob bilan startup bloklanadi. Migratsiya owner hisobi bilan bajariladi. Redis tayyor bo‘lishi shart.

PHASE 2 muhitini yangilashda `.env` va PostgreSQL volumeni saqlang, zaxira nusxa oling, keyin yangi paketdan yuqoridagi Compose buyrug‘ini bajaring. `setup_env.py` mavjud `.env`ni saqlaydi. Odatdagi to‘xtatish:

```bash
docker compose --env-file .env -f infra/compose.yaml down
```

`down -v` ma’lumotni o‘chiradi. Downgrade ham yangi jadvallardagi ma’lumotlarni o‘chiradi; u faqat alohida test bazasida tekshirildi.

## Birinchi ombor kirimi

1. `POST /api/v1/auth/register` orqali email yoki +998 telefon, ism va 12–128 belgili parol bilan user yarating.
2. `POST /api/v1/auth/login`ga `identifier` va `password` bering. Swagger Authorize maydoniga `access_token`ni kiriting.
3. `POST /api/v1/companies`ga `{"name":"Mening do‘konim"}` yuboring. Siz OWNER bo‘lasiz.
4. Keyingi so‘rovlarda `X-Company-ID` headeriga yaratilgan kompaniya UUIDsini bering.
5. `POST /branches` orqali filial, `POST /warehouses` orqali uning omborini yarating.
6. `POST /products` orqali mahsulot yarating.
7. `POST /inventory/openings` yoki `/inventory/receipts`ga quyidagi hujjatni yuboring. Har bir yangi amal uchun yangi `Idempotency-Key`, tarmoq xatosidan keyingi retry uchun aynan oldingi kalit va body ishlatiladi.

Quyidagi qisqa yo‘llarning hammasiga `/api/v1` prefiksi qo‘shiladi. To‘liq ketma-ket misollar: `docs/phase-3-api-examples.md`.

```json
{
  "warehouse_id": "OMBOR-UUID",
  "reason": "Dastlabki qoldiq",
  "items": [
    {"product_id": "MAHSULOT-UUID", "quantity": "10", "unit_cost": "15000.00"}
  ]
}
```

Pul, narx va miqdorlar oddiy decimal **string** yoki butun son bilan yuboriladi; javobda string qaytadi. Float, eksponent yozuvi, vergul va guruh ajratgichlar qabul qilinmaydi. Masalan, `"15000.25"` to‘g‘ri, `15000.25` yoki `"1.5e4"` noto‘g‘ri.

## PHASE 3 API

| Method | Yo‘l | Vazifa |
|---|---|---|
| GET, POST | `/product-categories` | Kategoriyalar va ichki kategoriya yaratish |
| GET, POST | `/products` | Katalog; `q`, `category_id`, `is_active` filtrlari |
| GET, PATCH | `/products/{id}` | Mahsulot; `version` bilan tahrirlash/arxivlash |
| GET, POST | `/warehouses` | Vakolatdagi omborlar; `branch_id` filtri |
| GET, PATCH | `/warehouses/{id}` | Ombor; faol holatini o‘zgartirish |
| PATCH | `/memberships/{id}/scope` | OWNER tomonidan filial vakolatini tayinlash |
| POST | `/inventory/openings` | Harakat bo‘lmagan ombor-mahsulot uchun boshlang‘ich qoldiq |
| POST | `/inventory/receipts` | Kirim va o‘rtacha tannarxni yangilash |
| POST | `/inventory/write-offs` | Sababli hisobdan chiqarish |
| POST | `/inventory/transfers` | Ikki ombor orasida qoldiq va qiymatni ko‘chirish |
| POST | `/inventory/adjustments` | Sanov natijasiga moslashtirish; `expected_version` shart |
| GET | `/inventory/stocks` | `warehouse_id` shart; `low_stock` filtri |
| GET | `/inventory/documents` | Hujjat sarlavhalari; `warehouse_id` filtri |
| GET | `/inventory/documents/{id}` | Hujjat va mahsulot satrlari |
| GET | `/inventory/transactions` | Ombor harakatlari; `warehouse_id`, `product_id` filtrlari |

Listlarda `limit=1..100`, `after` UUID cursori va `meta.next_cursor` mavjud. Cursor ID bo‘yicha tartiblanadi, vaqt bo‘yicha emas. Stock cursor mahsulot IDsi bo‘yicha ishlaydi. Hali kirim bo‘lmagan mahsulotlar ham nol qoldiq bilan ko‘rinadi; arxivlangan mahsulotlar standart holda kiritiladi, `include_inactive=false` bilan filtrlanadi.

Mahsulotda SKU, barkod, nom, tavsif, kategoriya, birlik, xarid narxi, sotish narxi va minimal qoldiq bor. Birliklar: `dona`, `kg`, `gram`, `litr`, `metr`, `quti`, `paket`. SKU va birlik yaratishdan keyin o‘zgarmaydi. Mahsulot o‘chirilmaydi, `is_active=false` orqali arxivlanadi. Arxivlangan mahsulotga yangi ombor hujjati o‘tkazish uchun avval uni qayta faollashtiring. Omborni faqat qoldig‘i nol bo‘lganda yopish mumkin. Kategoriya uchun hozir yaratish/o‘qish mavjud; tahrirlash va o‘chirish yo‘q.

## Ruxsatlar

Quyidagi jadval PHASE 3 vakolatlarini ko‘rsatadi. Avvalgi kompaniya va a’zolik vakolatlari saqlangan.

| Rol | Katalogni o‘qish | Katalog/ombor yaratish | Kirim / boshlang‘ich / sanov | Chiqim / ko‘chirish | Tannarx |
|---|---|---|---|---|---|
| OWNER | Ha | Ha | Ha | Ha | Ha |
| DIRECTOR | Ha | Yo‘q | Yo‘q | Yo‘q | Ha |
| ACCOUNTANT | Ha | Yo‘q | Ha | Ha | Ha |
| MANAGER | Ha | Ha | Yo‘q | Ha | Yo‘q |
| WAREHOUSE_MANAGER | Ha | Yo‘q | Yo‘q | Ha | Yo‘q |
| CASHIER | Ha | Yo‘q | Yo‘q | Yo‘q | Yo‘q |
| VIEWER | Ha | Yo‘q | Yo‘q | Yo‘q | Yo‘q |

Filial doirasi rol ruxsatlarini qo‘shimcha cheklaydi. `scope_mode=ALL` barcha filiallarni, `ASSIGNED` faqat biriktirilgan filiallarni ochadi. Bo‘sh ASSIGNED ro‘yxati hech bir omborni ochmaydi. Yangi CASHIER va WAREHOUSE_MANAGER a’zolari dastlab bo‘sh ASSIGNED oladi; boshqa rollar ALL oladi. OWNER doimo ALL. PHASE 2dan ko‘chgan a’zolar orqaga moslik uchun ALL oladi — yangilashdan keyin kerakli filiallarni OWNER tayinlashi kerak.

Katalog kompaniya uchun umumiy. Uni va yangi filialni yaratish/tahrirlash uchun ALL vakolati shart. Biriktirilgan MANAGER o‘z filialida ombor yarata oladi. Ko‘chirish uchun ikkala omborga ham vakolat kerak. Ko‘chirish hujjati ikkala filialga vakolat bo‘lganda ko‘rinadi; harakatlar ro‘yxatida faqat ruxsatdagi ombor satri ko‘rinishi mumkin. Global audit va a’zolik ro‘yxati ALL talab qiladi.

Tannarx huquqi bo‘lmagan rollarga xarid narxi, o‘rtacha tannarx, ombor qiymati va hujjat qiymatlari yuborilmaydi. MANAGER xarid narxini o‘rnata olmaydi. Filial va narx cheklovlari API qatlamida; kompaniya chegarasi qo‘shimcha PostgreSQL RLS va composite FK orqali himoyalangan. DB app hisobi faqat ishonchli backend uchun, klientlarga berilmaydi.

## Hisoblash va tranzaksiya qoidalari

- Miqdor `NUMERIC(18,6)`, qiymat/narx `NUMERIC(18,2)`, birlik tannarxi `NUMERIC(24,8)`. Hisoblash Python Decimal bilan; pul 2 xonagacha `ROUND_HALF_UP` qilinadi.
- Kirim qiymati = miqdor × birlik tannarxi, satr bo‘yicha 2 xonaga yaxlitlanadi. Yangi o‘rtacha tannarx = yangi umumiy qiymat / yangi miqdor, 8 xona. Katalogdagi xarid narxi avtomatik ravishda ombor tannarxi bo‘lib qolmaydi; kirimdagi `unit_cost` ishlatiladi.
- Chiqim qiymati saqlangan umumiy qiymatdan miqdorga mutanosib hisoblanadi. Oxirgi qoldiq to‘liq chiqsa, barcha qolgan qiymat ham chiqadi. Saqlangan o‘rtacha tannarxga ko‘paytirib yaxlitlash xatosi yig‘ilmaydi.
- Ko‘chirishda manbadan chiqqan qiymat aynan qabul qiluvchi omborga kiradi. Kompaniya ichidagi umumiy qiymat o‘zgarmaydi. Manba va qabul qiluvchi bir ombor bo‘lishi mumkin emas.
- Manfiy qoldiq taqiqlangan. Har qanday satr xato bo‘lsa, hujjatning barcha satrlari va audit/idempotency/ledger yozuvlari rollback bo‘ladi.
- Boshlang‘ich qoldiq faqat shu ombor-mahsulotda avval umuman harakat bo‘lmagan bo‘lsa kiritiladi. Keyin qoldiq nolga tushishi bu huquqni qaytarmaydi.
- Sanov `counted_quantity` va joriy stock `expected_version`ni oladi. Ortiqcha miqdor uchun `unit_cost` shart; kamomad joriy qiymatdan chiqariladi va `unit_cost` berilmaydi. O‘zgarishsiz sanov 409 beradi.
- Har hujjatda 1–100 ta takrorlanmaydigan mahsulot va sabab shart. Hujjat darhol POSTED, server vaqti bilan. Draft, orqaga sana qo‘yish, tahrirlash, bekor qilish va reversallar hali yo‘q. Sanov hujjatidagi `total_value` — ijobiy va salbiy tuzatishlarning mutlaq qiymatlari yig‘indisi.
- Yozuvlar kompaniya qatori locki orqali ketma-ketlanadi; stock qatorlari barqaror UUID tartibida lock qilinadi. Bu pilot uchun konservativ yondashuv; bir kompaniyadagi yuqori yozish yuklamasi uchun hali throughput kafolati yo‘q.
- `Idempotency-Key`: 8–128 belgi, A–Z/a–z/0–9/underscore/defis. Doirasi kompaniya + user + operatsiya turi + kalit. Bir xil body qayta yuborilsa original hujjat va `meta.replayed=true`; boshqa body bilan shu kalit 409. Decimalning ortiqcha nollari va satrlar tartibi hashda normallashtiriladi. Har safar joriy rol va filial ruxsati tekshiriladi. Kalit faqat muvaffaqiyatli commit bilan band bo‘ladi; xato tugagan so‘rov keyin takrorlanishi mumkin.

`business_operations` hozir ombor postingining yagona identifikatori. U double-entry buxgalteriya jurnali, kreditorlik yoki kassa o‘tkazmasi emas.

## Test va topshirish

Natijalar: `docs/test-results.txt`. Texnik topshirish: `docs/phase-3-handoff.md`. Fayllar: `docs/files.md`. Oldingi bosqichlar hujjatlari tarixiy qayd sifatida saqlangan.

```bash
cd backend
uv sync --frozen
uv run --frozen ruff check app tests migrations scripts
uv run --frozen ruff format --check app tests migrations scripts
uv run --frozen pytest -q --cov=app --cov-report=term-missing
```

DB/Redis manzillari bo‘lmasa integration testlar SKIPPED bo‘ladi. Barcha testlar uchun loyiha ildizida:

```bash
docker compose -f infra/compose.test.yaml up --build --abort-on-container-exit --exit-code-from tests
docker compose -f infra/compose.test.yaml down
```

Yoki alohida `_test` PostgreSQL bazasini bootstrap qilib, `TEST_DATABASE_URL` (admin), `TEST_OWNER_DATABASE_URL`, `TEST_APP_DATABASE_URL`, `TEST_REDIS_URL` bering. Testlar bazani to‘liq downgrade/upgrade qiladi; haqiqiy biznes bazasida ishlatmang. Coverage SQLAlchemy greenletlari va TestClient threadlarini hisobga oladi.

Bu topshirishda PostgreSQL **16.2**, Redis **6.2.14** va haqiqiy Uvicorn HTTP smoke ishlatildi. Docker mavjud emasligi sababli Compose’dagi PostgreSQL 17 / Redis 7 kombinatsiyasi containerda tekshirilmagan. Production deployment bajarilmagan.

Authning avvalgi cheklovlari saqlanadi: email/telefon tasdiqlash, OTP, recovery va MFA yo‘q; `verified_at=null`. Batafsil auth/refresh qoidalari `docs/phase-2-readme.md`da. Ushbu kod hozir lokal/pilot foydalanish uchun.
