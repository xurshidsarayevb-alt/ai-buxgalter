# PHASE 4 — savdo va kassa API misollari

Barcha yo‘llar `/api/v1` prefiksi bilan. Har so‘rovda `Authorization: Bearer <access token>` va `X-Company-ID: <kompaniya UUID>` kerak. POST savdo/opening/transferda `Idempotency-Key` shart. Placeholderlarni avval yaratilgan haqiqiy IDlar bilan almashtiring.

Bu misollar implementatsiya kontraktidir. Ushbu bosqichning PostgreSQL integratsion sinovlari muhit cheklovi sabab bajarilmadi; avval README’dagi test Compose’ni ishga tushiring.

## 1. Mijoz va hisob

`POST /customers`:

```json
{"name":"Xurshid","phone":"+998901234567"}
```

OWNER uchun `POST /financial-accounts`:

```json
{"name":"Asosiy kassa","type":"CASH","branch_id":"FILIAL-UUID"}
```

Hisob yaratish balansni oshirmaydi. Bor pulni kiritish kerak bo‘lsa `POST /financial-accounts/HISOB-UUID/opening`, `Idempotency-Key: cash-opening-001`:

```json
{"amount":"1000000.00","reason":"Tizimga o‘tishdagi sanov"}
```

Kassir ishlasa hisob yaratish body’siga `cashier_membership_id` qo‘shiladi. Kassir avval company membership va filial scope olgan bo‘lishi kerak. Yangi hisob yarata oladigan rol — OWNER.

## 2. To‘liq to‘langan savdo

Omborda mahsulotning qoldig‘i bor, katalog narxi 25000.00 deb olamiz. `POST /sales`, `Idempotency-Key: sale-20261004-001`:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"2","price":"25000.00"}],
  "payments":[{"account_id":"KASSA-UUID","amount":"50000.00"}]
}
```

Server 50000.00 savdo, 50000.00 payment, debt 0 va ombordan 2 birlik chiqimni hisoblaydi. `customer_id` shart emas. `price` berilmasa amaldagi katalog narxi olinadi; UI ko‘rsatgan narxni yuborishi afzal.

## 3. Naqd + karta + nasiya

Xuddi shu 50000.00 savdoga `customer_id` bilan:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "customer_id":"MIJOZ-UUID",
  "due_date":"2026-10-15",
  "items":[{"product_id":"MAHSULOT-UUID","quantity":"2","price":"25000.00"}],
  "payments":[
    {"account_id":"KASSA-UUID","amount":"10000.00"},
    {"account_id":"KARTA-HISOB-UUID","amount":"15000.00"}
  ]
}
```

Kutiladigan hisob: paid 25000.00, debt 25000.00, payment_status PARTIAL. Ikkita payment va ikkita hisob kirimi, bitta debt yaratiladi. To‘lov usuli hisobning CASH/BANK/CARD/OTHER turidan olinadi; tashqi karta operatsiyasi yuborilmaydi.

Faqat nasiya uchun `payments: []` bering; mijoz shart. Qarzni ko‘rish: `GET /debts/{debt_id}`. Keyingi to‘lovni qabul qilish endpointi PHASE 5da qo‘shiladi. Dastlabki paymentni qayta `/sales` orqali yozish yangi savdo bo‘ladi — bunday qilmang.

## 4. Chegirma

OWNER/ACCOUNTANT/MANAGER uchun:

```json
{
  "warehouse_id":"OMBOR-UUID",
  "items":[
    {"product_id":"MAHSULOT-A-UUID","quantity":"2","price":"25000.00","discount_amount":"5000.00"},
    {"product_id":"MAHSULOT-B-UUID","quantity":"1","price":"10000.00"}
  ],
  "discount_amount":"5000.00",
  "payments":[{"account_id":"KASSA-UUID","amount":"50000.00"}]
}
```

Gross 60000.00 − satr chegirmasi 5000.00 − umumiy chegirma 5000.00 = 50000.00. Umumiy chegirma satrlarga tiyin aniqligida taqsimlanadi. Kassir chegirma bera olmaydi va katalog narxini o‘zgartira olmaydi.

## 5. Hisoblararo o‘tkazma

`POST /account-transfers`, yangi `Idempotency-Key`:

```json
{
  "from_account_id":"KASSA-UUID",
  "to_account_id":"BANK-HISOB-UUID",
  "amount":"100000.00",
  "reason":"Kassadan bankka topshirish"
}
```

Manba balansidan 100000.00 kamayadi, qabul hisobiga shuncha qo‘shiladi. Kompaniya pulining jami o‘zgarmaydi. Transfer daromad yoki xarajat sifatida belgilanmaydi. Hisoblar turlicha va ikkalasi ham vakolatda bo‘lishi kerak. Yetarli pul bo‘lmasa 409 INSUFFICIENT_FUNDS.

## 6. Tekshirish va retry

| So‘rov | Nimani ko‘rsatadi |
|---|---|
| `GET /sales/{id}` | Original savdo satrlari, paymentlar, debt ID; ruxsat bo‘lsa COGS/yalpi foyda |
| `GET /financial-accounts/{id}` | Hisobning joriy balansi va version |
| `GET /money-transactions?account_id=...` | Ruxsatdagi hisob pul harakatlari |
| `GET /payments/{id}` | Payment va sale allocation |
| `GET /debts?overdue=true` | Tashkent sanasi bo‘yicha muddati o‘tgan qarzlar |

Javob yo‘qolsa aynan oldingi kalit va body bilan retry qiling. Bir xil muvaffaqiyatli amal original hujjat bilan qaytadi, `meta.replayed=true`. Yangi kalit yangi savdo/transfer sifatida qaraladi. Bir kalit bilan boshqa body 409 IDEMPOTENCY_CONFLICT beradi.

Posting sanasi, paid_amount, total_amount, COGS, branch va statusni klient belgilamaydi; schema’da ko‘rsatilmagan maydonlar 422 beradi. Sale `due_date` faqat qarzning muddati, posting sanasi emas. Mahsulot va payment hisoblarini har satrda faqat bir martadan ko‘rsating.
