# PHASE 5 — Xarajatlar va qarzdorlik

0.5.0, Alembic head `0005_expenses_debts`. GitHub CI [37755799887](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/37755799887) `d7559be5c43a97041d871f1792e26d7c0dfc30a1` kodida muvaffaqiyatli tugadi. Migratsiya, FORCE RLS, parallel yozuvlar, rollback, RBAC va haqiqiy Uvicorn HTTP ssenariysi tekshirildi. Aniq coverage foizi da’vo qilinmaydi: artifact yuklash imkoni bo‘lmadi. CI holati va digest `phase-5-verification.json`da.

## API

Yo‘llarga `/api/v1` prefiksi qo‘shiladi. Bearer token va `X-Company-ID` talab qilinadi. Moliyaviy POSTlarda har yangi amal uchun `Idempotency-Key` (8–128 A–Z/a–z/0–9/_/-) yuboring; takrorlashda aynan shu kalit va body saqlanadi.

| Yo‘l | Method | Maqsad |
|---|---|---|
| `/expense-categories` | GET, POST | Xarajat toifalari |
| `/expense-categories/defaults` | POST | 9 standart toifani takrorsiz yaratish |
| `/expense-categories/{id}` | PATCH | Version bilan tahrirlash/arxivlash |
| `/expenses` | GET, POST | Xarajat, haqiqiy to‘lov va qolgan kreditor qarz |
| `/expenses/{id}` | GET | O‘zgarmas xarajat hujjati |
| `/suppliers` | GET, POST | Yetkazib beruvchilar |
| `/suppliers/{id}` | GET, PATCH | Version bilan ko‘rish/tahrirlash |
| `/debts/openings` | POST | Pul/omborga ta’sirsiz boshlang‘ich debitor yoki kreditor |
| `/debts`, `/debts/{id}` | GET | To‘lovlardan keyingi joriy qoldiq/status |
| `/debts/{id}/payments` | POST | Qisman yoki to‘liq qarz to‘lovi |
| `/debt-payments`, `/debt-payments/{id}` | GET | To‘lov tarixi |
| `/debt-payments/{id}/reversals` | POST | Sabab bilan butun to‘lovni qaytaruvchi yozuv |

Xarajat misoli (UUIDlarni o‘z katalogingizdan oling):

```json
{"branch_id":"BRANCH_UUID","category_id":"CATEGORY_UUID","amount":"100000.00","paid_amount":"40000.00","payment_account_id":"ACCOUNT_UUID","supplier_id":"SUPPLIER_UUID","description":"Ijara to‘lovi","due_date":"2026-11-01"}
```

To‘lov: `{"account_id":"ACCOUNT_UUID","amount":"20000.00","reason":"Qarz to‘lovi"}`. To‘lov reversal: `{"reason":"To‘lov xato kiritilgan"}`. Opening debt: `{"branch_id":"BRANCH_UUID","party_id":"PARTY_UUID","type":"RECEIVABLE","amount":"100000.00","reason":"Tizimga o‘tish qoldig‘i"}`. Aniq schema va optional maydonlar `openapi.json`da.

## Moliyaviy qoidalar

- Xarajat to‘liq summasi bir marta yoziladi. `paid_amount` haqiqiy chiqim; farq PAYABLE qarz. To‘lanmagan qism bo‘lsa supplier shart. To‘lov nol bo‘lsa hisob berilmaydi. To‘liq to‘langan xarajatga due_date berilmaydi.
- Sana berilmasa kompaniyaning joriy sanasi olinadi; kelajak yoki o‘tgan sana postingi bu bosqichda yopiq. `Tovar` toifasi omborni o‘zgartirmaydi; stock receipt alohida. Tovar sotib olish va xarajatni takror hisobga olishdan saqlaning.
- RECEIVABLE to‘lovi IN; PAYABLE to‘lovi OUT. Qoldiqdan ortiq to‘lov va manfiy hisob balansi rad etiladi.
- Qarzni boshlang‘ich kiritish daromad, xarajat, pul yoki omborni o‘zgartirmaydi. Keyingi to‘lov savdo yoki xarajat summalarini o‘zgartirmaydi.
- Reversal asl to‘lovga bog‘langan yangi qarama-qarshi pul yozuvi; asl hujjat o‘chmaydi. Faqat bir marta, to‘liq summa; reversalning reversaliga ruxsat yo‘q. Pul qaytarishga qoldiq yetishi kerak.
- Debt bazasidagi `remaining_amount` va `settlement_status` posting paytidagi o‘zgarmas snapshot. Joriy API qoldig‘i `original_amount - net(debt_payments)` bilan olinadi. Hisobotlar `remaining_expression()` yoki `balances()`dan foydalanishi kerak. Saqlangan snapshotni joriy qoldiq deb jamlamang.
- Sale `paid_amount/debt_amount/payment_status` dastlabki posting snapshotligicha qoladi; keyingi to‘lovlar `/debt-payments`da. `/payments` faqat savdo paytidagi to‘lovlarni beradi.
- Pul, qarz, command key va audit bitta tranzaksiya; kompaniya locki parallel to‘lovlarni ketma-ketlaydi. Ruxsatlar har retryda qayta tekshiriladi.

## Ruxsatlar

OWNER/ACCOUNTANT xarajat, opening, kreditor to‘lovi va reversal qiladi. CASHIER faqat o‘zi yaratgan savdoning qarzini o‘ziga biriktirilgan hisobga yig‘adi. MANAGER supplier yaratishi mumkin, xarajat post qila olmaydi. DIRECTOR/VIEWER moliyaviy o‘qish vakolatiga ega; WAREHOUSE_MANAGER moliyaviy endpointlarga kira olmaydi. Barcha amallarda kompaniya va filial scope saqlanadi. Umumiy katalogni tahrirlash ALL scope talab qiladi.

## Migratsiya va ishga tushirish

`python scripts/setup_env.py`, so‘ng `docker compose --env-file .env -f infra/compose.yaml up --build`. Mavjud biznes bazasidan oldin backup oling. `0005` eski savdo qarzlariga filialni to‘ldiradi va uchta RLS jadval qo‘shadi: expense_categories, expenses, debt_payments. Posted jadvallarda UPDATE/DELETE grant yo‘q.

Downgrade yangi bosqich postinglari bor bo‘lsa rad etiladi; financial yozuvlarni yo‘qotib eski qoldiqqa qaytarmaydi. Bunday tiklash izchil backupdan amalga oshiriladi. Faqat bo‘sh disposable test bazada downgrade/upgrade bajariladi.

To‘liq tekshiruv: `python scripts/verify.py` (Docker Compose v2). Servissiz unit tekshiruvi: `cd backend`, `uv sync --frozen`, `uv run --frozen pytest -q`; integratsiyalar mahalliy servis bo‘lmasa skip bo‘lishi tabiiy, to‘liq gate uchun qabul qilinmaydi.

Keyingi bosqich: dashboard/hisobotlar. Xarajatni bekor qilish va savdo qaytarish siyosati hali yoqilmagan; to‘lov reversali faqat debt paymentga tegishli. Soliq/fiskal hisobot va real bank to‘lovlari kirmaydi.
