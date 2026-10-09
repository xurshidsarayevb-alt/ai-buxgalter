# 7-bosqich — AI Buxgalter

## Ishlaydigan oqim

Savol → bitta typed tool tanlash → backend vakolat/scope tekshiruvi → bazadan
hisoblash → manbasi va davri ko‘rsatilgan javob. Modelga SQL yozish yoki bajarish
imkoniyati berilmagan. Moliyaviy raqamlarni model generatsiya qilmaydi.

`rules` rejimi internet yoki LLM kalitisiz ishlaydigan, cheklangan so‘rovlarni
taniydigan offline yordamchi. Bu rejim jonli LLM deb ko‘rsatilmaydi. `openai`
rejimi uchun operator `OPENAI_API_KEY` va `OPENAI_MODEL` ni serverda sozlaydi;
real kalit yo‘qligi sababli jonli provayder chaqiruvi amalga oshirilmagan.
Provayder interfeysi almashtiriladi; HTTP kontrakti MockTransport bilan sinaladi.

OpenAI Responses API ga faqat savol va kompaniyaning bugungi sanasi yuboriladi,
hisobdagi pullar, tranzaksiyalar, rollar yoki kirish tokenlari yuborilmaydi.
`store=false`, bitta majburiy strict function, parallel tool calls o‘chirilgan,
20 soniyalik timeout, 256 KiB javob chegarasi va foydalanuvchi/kompaniya kesimida
daqiqalik limit mavjud. To‘liq kelmagan, noto‘g‘ri yoki ruxsatsiz tool javobi
moliyaviy amaliyotga aylantirilmaydi. Provayder xatosi/kaliti API javobiga chiqmaydi.

## API

Barcha so‘rovlar `Authorization: Bearer …` va `X-Company-ID` talab qiladi.

| Endpoint | Vazifa |
|---|---|
| POST `/api/v1/ai/chat` | Savol, `client_message_id`, optional `conversation_id`, `branch_id`, `locale` |
| GET `/api/v1/ai/conversations` | Faqat o‘z suhbatlari |
| GET `/api/v1/ai/conversations/{id}` | Faqat o‘z xabarlari, limit/after pagination |
| POST `/api/v1/ai/actions` | Typed qarz/xarajat taklifi, `client_action_id` |
| GET `/api/v1/ai/actions/{id}` | Taklifni qayta o‘qish |
| POST `/api/v1/ai/actions/{id}/confirm` | `confirmed: true`, ekranda ko‘rsatilgan `payload_hash` |
| POST `/api/v1/ai/actions/{id}/cancel` | Hali bajarilmagan taklifni bekor qilish |

Pagination UUID bo‘yicha; UI xabarlarni `created_at` bilan tartiblaydi.
UUID qayta yuborilishi bir xil so‘rovga ayni natijani qaytaradi, boshqa mazmun
409 beradi. Qayta yuborilgan chat yangi provayder chaqiruvi yoki taklif yaratmaydi.
Bir vaqtdagi chat so‘rovlari provayderni ikki marta chaqirishi mumkin, ammo bitta
xabar/taklif saqlanadi. Limit buni ham hisobga oladi.

## Ruxsat etilgan read tools

`get_sales_summary`, `get_profit_summary`, `get_inventory_status`,
`get_customer_debts`, `get_expense_analysis`, `get_cash_flow`,
`get_top_products`, `compare_periods`, `get_stock_forecast`, `help`.

Hisobotlar 6-bosqich formulalarini ishlatadi. Jadval tafsilotlari 10 qator bilan
cheklangan; summary butun filtrlangan davr bo‘yicha, `next_cursor` bo‘lsa qolgan
tafsilotlar hisobotdan ochiladi. Top mahsulotlar butun filtrlangan savdoni tushum
bo‘yicha saralaydi va birinchi 5 mahsulotni oladi. Mahsulot nomi joriy metadata;
pul qiymati o‘zgarmas savdo satrlaridan olinadi.

Taqqoslash oldingi va joriy davrning haqiqiy sana/kun sonini chiqaradi; farq
sababni isbotlamaydi. Nol bazadan foiz o‘sishi `null`. P&L boshqaruv hisobi,
to‘liq soliq/accrual hisobi emas.

Forecast: oxirgi 28 **tugagan** kun savdosining oddiy o‘rtachasi, mahsulot uchun
kamida 14 turli savdo kuni va bir xil o‘lchov birligi talab qilinadi. Joriy
qoldiq/o‘rtacha kunlik sotuv ≤5 kun bo‘lgan dastlabki 5 mahsulot chiqariladi.
Bu `FORECAST`, kafolat emas; kirim, mavsumiylik va yetishmagan zaxira tufayli
yo‘qotilgan savdolar modellashmagan. Tarix yetishmasa `INSUFFICIENT_HISTORY`.

## Tasdiqlash xavfsizligi

`propose_debt` faqat taklif tayyorlaydi. Masalan: **Ali akaga 2 million qarz yoz**.
Filial bir nechta bo‘lsa tanlash, kontragent nomi noaniq bo‘lsa aniqlashtirish
so‘raladi. Taxmin bilan yangi mijoz yoki qarz yaratilmaydi.

Action turlari: `DEBT_OPENING` va `EXPENSE`. Preview yaratish posting xizmatini
hatto rollback ichida ham chaqirmaydi. Tasdiqda:

1. Foydalanuvchi, kompaniya, amaldagi rol va filiallar tekshiriladi.
2. Taklif 10 daqiqadan eski, bekor qilingan yoki hash o‘zgargan bo‘lsa rad etiladi.
3. Kontragent/kategoriya/hisob versiyasi, filial, mablag‘ va sana qayta tekshiriladi.
4. Oldingi posting xizmati bir xil tranzaksiya va company lock ichida ishlaydi.
5. Action natijasi va audit ham shu tranzaksiyada saqlanadi.

Takroriy/concurrent tasdiq bitta business operation yaratadi. Moliyaviy yozuv
tasdiqdan keyin ham o‘zgarmas. Bajarilgan taklifni cancel qilish mumkin emas.
Hisobdagi har qanday versiya o‘zgarishi eski xarajat taklifini yangilashni talab
qiladi; bu foydalanuvchiga eski preview bilan post qilishdan saqlaydi.

## Shaxsiylik va ma’lumotlar bazasi

Migratsiya: `0006_ai_assistant`, uchta yangi jadval. `ai_conversations`,
`ai_messages`, `ai_action_proposals` uchun **FORCE RLS: company_id AND user_id**.
Hatto boshqa OWNER ham birovning suhbatini o‘qimaydi. App roli xabar/taklif
payloadlarini o‘zgartira yoki o‘chira olmaydi; action update granti faqat
status/operation_id/result ustunlari uchun. Bajarilgan actionlar bor bo‘lsa
downgrade tarixni yo‘qotishni rad etadi.

Rol yoki filiallar o‘zgarsa eski javoblar yashiriladi, eski takliflar tasdiqlanmaydi.
Tool reportlari amaldagi scope bilan SQL darajasida filtrlanadi. AI read:
OWNER/DIRECTOR/ACCOUNTANT/MANAGER/VIEWER; foyda faqat OWNER/DIRECTOR/ACCOUNTANT.
Moliyaviy taklif va tasdiq: OWNER/ACCOUNTANT. Audit savol matni yoki to‘liq
shaxsiy javobni saqlamaydi; tool nomi va taklif/operatsiya ID sini saqlaydi.

## Ishga tushirish va tekshirish

`docker compose --env-file .env -f infra/compose.yaml up --build -d`
loyiha ildizidan bajariladi, avval README dagi environment setup kerak.
CI `python3 scripts/verify.py`: haqiqiy PostgreSQL/Redis, migrations round-trip,
RLS/grant, parallel confirm, rollback, scoped history, API va live HTTP.

7-bosqich test dalillari yakuniy CI natijasi bilan `phase-7-verification.json`
fayliga yoziladi. Keyingi bosqich: OCR; tasvir natijasi odam tekshiruvidan keyin
shu typed expense proposal/confirmation oqimiga ulanadi.
