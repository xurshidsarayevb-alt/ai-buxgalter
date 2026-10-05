# PHASE 3 — API misollari

Barcha yo‘llar `/api/v1` bilan boshlanadi. Swagger `http://localhost:8000/docs`da. Avval register → login → Authorize → company yarating. Quyidagi UUID placeholderlarni haqiqiy javoblardagi ID bilan almashtiring. Auth va kompaniya yaratishdan tashqari so‘rovlarda `Authorization: Bearer <token>` va `X-Company-ID: <company UUID>` kerak.

## Katalog va ombor

`POST /branches`:

```json
{"name":"Chilonzor filiali","address":"Toshkent"}
```

`POST /warehouses`:

```json
{"branch_id":"FILIAL-UUID","name":"Asosiy ombor"}
```

`POST /product-categories`:

```json
{"name":"Oziq-ovqat","parent_id":null}
```

`POST /products`:

```json
{
  "sku":"GURUCH-001",
  "barcode":"4780000000001",
  "name":"Guruch",
  "category_id":"KATEGORIYA-UUID",
  "unit":"kg",
  "purchase_price":"12000.00",
  "sale_price":"16000.00",
  "minimum_stock":"5.000000"
}
```

Katalog xarid narxini kiritish uchun OWNER kerak; MANAGER `purchase_price` maydonini yubormaydi. Narx o‘zgarishi mavjud ombor qiymatini qayta baholamaydi.

## Boshlang‘ich qoldiq va kirim

`POST /inventory/openings`, `Idempotency-Key: opening-20261003-001`:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "reason":"Tizimga o‘tishdagi sanov",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"10","unit_cost":"12000.00"}]
}
```

`POST /inventory/receipts`, boshqa kalit `receipt-20261003-001`:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "reason":"Yetkazib beruvchidan kirim",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"10","unit_cost":"14000.00"}]
}
```

Natija: 20 kg, 260000.00 qiymat, 13000.00000000 o‘rtacha tannarx. Bu hujjat hali yetkazib beruvchi qarzi yoki kassa to‘lovini yaratmaydi.

`GET /inventory/stocks?warehouse_id=OMBOR-UUID` orqali qoldiq va `version`ni oling. `low_stock=true` minimal chegaradan past mahsulotlarni ko‘rsatadi.

## Hisobdan chiqarish

`POST /inventory/write-offs`, yangi `Idempotency-Key`:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "reason":"Shikastlangan qadoq",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"2"}]
}
```

Natija: 2 kg × 13000 = 26000.00 chiqim; omborda 18 kg va 234000.00 qoladi. `unit_cost` yuborilmaydi.

## Ko‘chirish

Ikkinchi omborni yarating. `POST /inventory/transfers`, yangi kalit:

```json
{
  "warehouse_id":"MANBA-OMBOR-UUID",
  "destination_warehouse_id":"QABUL-OMBOR-UUID",
  "reason":"Filialga tovar berish",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"3"}]
}
```

Hujjatdagi `quantity_delta` manba tomonini ko‘rsatadi: -3. Ledgerda manba -3/-39000.00, qabul +3/+39000.00 satrlari yaratiladi. Qabul omborining mavjud qiymati bilan uning o‘rtacha tannarxi qayta hisoblanadi.

## Inventarizatsiya

Avval joriy stockni oling. `expected_version`ni aynan shu javobdan kiriting. `POST /inventory/adjustments`, yangi kalit:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "reason":"Inventarizatsiyada kamomad",
  "items":[{"product_id":"MAHSULOT-UUID","counted_quantity":"14.500000","expected_version":4}]
}
```

Bu misoldagi 4 faqat avvalgi to‘rtta muvaffaqiyatli harakat ketma-ket bajarilgan bo‘lsa mos keladi. Boshqa kirim/chiqim sodir bo‘lsa VERSION_CONFLICT 409 keladi — yangi stockni oling va qayta sanovni tekshiring. Ortiqcha miqdor kiritishda `unit_cost` ham shart.

## Filial ruxsati

OWNER boshqa ro‘yxatdan o‘tgan userni `POST /memberships` bilan WAREHOUSE_MANAGER qilib qo‘shadi. U avval hech bir filialga kira olmaydi. `PATCH /memberships/AZOLIK-UUID/scope`:

```json
{"scope_mode":"ASSIGNED","branch_ids":["FILIAL-UUID"]}
```

Ikki filial orasida ko‘chirish uchun ikkalasi ham shu ro‘yxatda bo‘lishi kerak. Barcha filiallarni ochish: `{"scope_mode":"ALL","branch_ids":[]}`. OWNERning o‘z scope’ini ASSIGNEDga o‘tkazib bo‘lmaydi.

## Retry va xatolar

| Holat | HTTP / code | Klient amali |
|---|---|---|
| Tarmoq javobi yo‘qolgan | Natija noma’lum | Xuddi shu kalit va body bilan qayta yuborish |
| Shu kalitga boshqa body | 409 / IDEMPOTENCY_CONFLICT | Avvalgi amalni tekshirish; yangi amal bo‘lsa yangi kalit |
| Omborda yetishmovchilik | 409 / INSUFFICIENT_STOCK | Qoldiqni tekshirish |
| Eskirgan sanov/product versiyasi | 409 / VERSION_CONFLICT | Yangilangan ma’lumotni olish |
| Takroriy boshlang‘ich qoldiq | 409 / OPENING_EXISTS | Keyingi harakat uchun kirim/sanovdan foydalanish |
| Boshqa tenant/filial IDsi | 404 / NOT_FOUND | Kompaniya/filial vakolatini tekshirish |
| Rolga ruxsat yo‘q | 403 / FORBIDDEN | Vakolatli user bajarishi kerak |
| Float yoki noto‘g‘ri decimal | 422 | Oddiy decimal string yuborish |

Retry 201 va `meta.replayed=true` qaytaradi. Bu yangi hujjat yaratilganini bildirmaydi. Muvaffaqiyatsiz posting kalitni band qilmaydi. Faqat hujjat yaratish endpointlari idempotent kalit talab qiladi; katalog yaratishda SKU/barkod uniqueness ishlaydi.
