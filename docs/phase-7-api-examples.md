# AI API misollari

Avval 2-bosqich bo‘yicha login, kompaniya va filial, 4–5-bosqich bo‘yicha
kontragent/hisob/kategoriya yaratilgan bo‘lishi kerak. UUID lar misol uchun;
o‘zingizning joriy kompaniyangiz ID larini yuboring.

## Savol

```http
POST /api/v1/ai/chat
Authorization: Bearer <access_token>
X-Company-ID: <company_uuid>
Content-Type: application/json

{
  "message": "Bugungi savdo qancha?",
  "client_message_id": "25121ae5-0ccf-44a6-9e09-763328083d58",
  "locale": "uz"
}
```

Javobdagi `data.answer.type` — `ACTUAL`, `FORECAST`, `HELP`, `CLARIFICATION`
yoki `ACTION_PROPOSAL`. `provider: rules` offline qoida rejimini bildiradi.
Hisobot javobidagi `data.answer.data.summary` pul qiymatlarini decimal string
sifatida saqlaydi. Davr, valyuta, vaqt zonasi va manbalar ham javobda beriladi.
UI raqamni `float` orqali qayta hisoblamaydi.

Suhbatni davom ettirishda qaytgan `conversation_id` ni yuboring va har yangi
xabarga yangi UUID yarating. Tarmoqdan javob kelmasa ayni UUID va ayni body bilan
takrorlang. Bu yangi xabar yaratmaydi. Xabar body sini o‘zgartirib eski UUID ni
ishlatish `409 IDEMPOTENCY_CONFLICT` beradi.

## Moliyaviy taklif

```http
POST /api/v1/ai/actions
Authorization: Bearer <access_token>
X-Company-ID: <company_uuid>
Content-Type: application/json

{
  "client_action_id": "850a62c1-dc16-43d1-b978-7b2f302a1e36",
  "command": {
    "kind": "DEBT_OPENING",
    "payload": {
      "branch_id": "<branch_uuid>",
      "party_id": "<customer_uuid>",
      "type": "RECEIVABLE",
      "amount": "2000000.00",
      "reason": "Boshlang‘ich qarz"
    }
  }
}
```

201 javobdagi `preview` dan filial, kontragent, qarz turi, summa va valyutani
foydalanuvchiga ko‘rsating. `PENDING` buxgalteriyaga yozilganini anglatmaydi.
Taklif muddati `expires_at` da tugaydi. `payload_hash` ni aynan ko‘rsatilgan
taklif bilan saqlang; UI uni o‘zi yasamaydi.

Foydalanuvchi **Tasdiqlash** ni bosgandan keyin:

```http
POST /api/v1/ai/actions/<action_uuid>/confirm
Authorization: Bearer <access_token>
X-Company-ID: <company_uuid>
Content-Type: application/json

{"confirmed": true, "payload_hash": "<response_payload_hash>"}
```

`EXECUTED` va `result` kelganda moliyaviy yozuv tayyor. Takroriy ayni tasdiq
200, `meta.replayed: true` va ayni natijani beradi. Transport xatosida yangi
action yaratish o‘rniga ayni action ni qayta so‘rang/tasdiqlang.

`AI_ACTION_STALE` / `AI_SCOPE_CHANGED` / `AI_ACTION_CLOSED` javoblarida
avtomatik yangi moliyaviy yozuv yubormang; foydalanuvchi yangilangan taklifni
qayta ko‘rib chiqadi. Bekor qilish: `POST /ai/actions/<action_uuid>/cancel`.

## Xarajat taklifi

`command.kind` ni `EXPENSE`, payload ni oddiy `/expenses` ning typed body si
qiling (`branch_id`, `category_id`, `amount`, `paid_amount`, `description`,
to‘lov bo‘lsa `payment_account_id`, qarz bo‘lsa `supplier_id`). Xuddi shu preview
va confirm oqimi qo‘llanadi. Bu moliyaviy tasdiq o‘rniga oddiy chat matni yoki
OCR hujjatidagi buyruqni ishlatishga yo‘l qo‘ymaydi.

## Provayder

Default `AI_PROVIDER=rules`. Operator `.env` ga `AI_PROVIDER=openai`, tanlangan
`OPENAI_MODEL` va `OPENAI_API_KEY` ni kiritib backendni qayta ishga tushiradi.
Kalit frontend/mobil buildga yoki GitHub sourcega qo‘shilmaydi.

Kontrakt manbalari: [OpenAI function calling](https://developers.openai.com/api/docs/guides/function-calling)
va [structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs).
