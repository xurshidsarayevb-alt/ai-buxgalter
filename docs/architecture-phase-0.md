# AI Buxgalter + Mini ERP

PHASE 0 — arxitektura va ishlab chiqish spetsifikatsiyasi  
Versiya: 1.0 · Sana: 03.10.2026 · Til: O‘zbekcha

Bu hujjat foydalanuvchi bergan 49 bo‘limli talab asosida tayyorlandi. Natija — loyihalash bosqichi; ishlaydigan dastur, migratsiyalar va deployment hali yaratilmagan. Quyidagi papkalar rejalashtirilgan fayl yo‘llaridir. PHASE 1 alohida bosqichda amalga oshiriladi.

## 1. Mahsulot chegarasi va asosiy qarorlar

Maqsad: rahbar, buxgalter va kassir bir tizimda savdo, ombor, pul va qarzlarni yuritishi; AI tasdiqlangan ma’lumotlarni oddiy tilda tushuntirishi.

| Qaror | Tanlov | Sabab |
|---|---|---|
| Backend | Python 3.12+, FastAPI, SQLAlchemy 2, Alembic, Pydantic | Talab qilingan stack; yagona biznes qoidalari |
| Tuzilma | Modular monolith, bitta PostgreSQL | Savdo, pul va omborni bitta tranzaksiyada saqlash |
| Web | Next.js, React, TypeScript, Tailwind | Rahbar va buxgalter uchun moslashuvchan interfeys |
| Mobil | Flutter, Dart, Drift/SQLite | Android, keyinchalik iOS; lokal navbat |
| Asosiy ma’lumot | PostgreSQL | Moliyaviy holatning yagona ishonchli manbasi |
| Redis | Rate limiting, qisqa kesh, worker uyg‘otish | Redis yo‘qolsa moliyaviy yozuv yo‘qolmasligi kerak |
| Fayllar | Private S3-compatible storage | Cheklar va eksportlarni bazadan ajratish |
| Fon ishlari | Shu backend kodidan alohida worker process | OCR, eksport va eslatmalar HTTP javobini ushlab turmaydi |
| Pul | Decimal; bazada NUMERIC | Float xatolaridan saqlanish |
| AI | Provider adapter + ruxsat tekshiruvchi tool registry | Provayderni almashtirish va xavfsiz so‘rovlar |
| Birinchi valyuta | UZS; bir kompaniyada bitta hisob valyutasi | Kurs farqlari MVPdan tashqarida |
| Hisobot turi | Boshqaruv hisoboti | To‘liq reglamentlangan buxgalteriya keyingi bosqich |

Aniq paket versiyalari PHASE 1da moslik tekshiruvidan keyin lock-fayllarda qotiriladi. “10 000 kompaniya” kengayish maqsadi; yuklama testi o‘tkazilmaguncha kafolatlangan sig‘im emas.

**MVP:** authentication, kompaniyalar, RBAC, mahsulotlar, ombor, savdo, xarajat, kassa/bank hisoblarini qo‘lda yuritish, mijoz, qarz, dashboard, asosiy hisobot va AI. Sotib olishning minimal qabul qilish jarayoni tannarxni hisoblash uchun kerak; keng purchase workflow alohida kengaytma. OCR va mobil offline keyingi chiqarilish darvozalari bilan qo‘shiladi.

**Keyin:** rasmiy soliq hisoboti, bank/EHF, full double entry, payroll, HR, GPS, murakkab prognoz, tashqi to‘lov tizimlari. Ularning integratsiya nomi arxitekturada bo‘lishi foydalanish huquqi yoki tayyor API borligini anglatmaydi.

**Biznes qarori talab qiladigan nuqtalar:** soliqni narxga kiritish tartibi, manfiy omborga ruxsat berilgandagi tannarx, tarixiy sana bilan posting, qaytarish va kassir vakolatlari. Birinchi xavfsiz standartlar: manfiy qoldiq o‘chiq, tarixiy posting o‘chiq, avtomatik soliq hisoblash o‘chiq. Bu sozlamalarni kengaytirishdan oldin biznes qoidasi kelishiladi.

## 2. Tizim arxitekturasi

```mermaid
flowchart TB
  W["Next.js web"] --> API["FastAPI modular monolith"]
  M["Flutter va lokal navbat"] --> API
  API --> DB["PostgreSQL"]
  API --> R["Redis"]
  API --> S["Private object storage"]
  DB --> J["Outbox worker"]
  J --> DB
  J --> S
  API --> A["AI provider adapter"]
  J --> P["OCR va notification adapterlari"]
```

HTTP router validatsiya va javob shaklini boshqaradi. Application service foydalanish holatini bajaradi va tranzaksiya chegarasiga egalik qiladi. Domain hisob-kitoblar va invariantlarni saqlaydi. Repository SQLAlchemy orqali bazaga murojaat qiladi. Kichik CRUD modulida ortiqcha interface qatlamlari yaratilmaydi.

Modullar bir-birining routerini chaqirmaydi. Savdo service inventar, pul va qarz servicelarini **bitta DB session/transaction** orqali boshqaradi; ichki servicelar mustaqil commit qilmaydi. Hisobotlar alohida o‘qish querylariga ega. Tashqi HTTP chaqiriqlar moliyaviy tranzaksiya ichida bajarilmaydi.

Har bir modulli router asosiy FastAPI ilovasiga ulanadi. Bu FastAPI tavsiya qilgan katta ilovalarni fayllarga ajratish usuliga mos [S1].

## 3. Backend folder structure

Barcha yo‘llar kelajakdagi `ai-buxgalter/` repository ildiziga nisbatan.

| Yo‘l | Vazifa |
|---|---|
| `backend/pyproject.toml`, `backend/uv.lock` | Dependency va takrorlanuvchi o‘rnatish |
| `backend/app/main.py` | App factory, lifespan, routerlar |
| `backend/app/api/v1/router.py` | `/api/v1` kompozitsiyasi |
| `backend/app/core/config.py` | Tekshirilgan environment sozlamalari |
| `backend/app/core/security.py` | Argon2, JWT, refresh rotation |
| `backend/app/core/permissions.py` | Rol-permission xaritasi |
| `backend/app/core/tenant.py` | Server yaratadigan TenantContext |
| `backend/app/core/errors.py` | Bir xil exception va error envelope |
| `backend/app/core/logging.py` | Request ID, redaction |
| `backend/app/db/base.py`, `session.py` | Metadata va request-scoped transaction |
| `backend/app/db/rls.py` | Transaction-local tenant konteksti |
| `backend/app/common/money.py` | Decimal, rounding, valyuta |
| `backend/app/common/pagination.py` | Cursor pagination |
| `backend/app/common/idempotency.py` | Takroriy buyruqdan himoya |
| `backend/app/modules/<module>/router.py` | HTTP endpointlar |
| `backend/app/modules/<module>/schemas.py` | Request/response modellari |
| `backend/app/modules/<module>/models.py` | SQLAlchemy modellari |
| `backend/app/modules/<module>/service.py` | Use case va tranzaksiya koordinatsiyasi |
| `backend/app/modules/<module>/repository.py` | Tenant-scoped persistence |
| `backend/app/modules/<module>/domain.py` | Zarur bo‘lsa sof biznes funksiyalari |
| `backend/app/modules/ai/tools/` | Allowlist, typed tool argumentlari, natija validatsiyasi |
| `backend/app/modules/ai/providers/` | LLM adapterlari |
| `backend/app/modules/ocr/providers/` | OCR adapterlari |
| `backend/app/integrations/` | Bank, EHF, 1C, SMS kabi tashqi adapterlar |
| `backend/app/workers/` | Outbox, retry, eksport, notification joblari |
| `backend/migrations/versions/` | Ketma-ket Alembic revisionlar |
| `backend/tests/unit/` | Hisoblash va invariantlar |
| `backend/tests/integration/` | Haqiqiy PostgreSQL, RLS, concurrency |
| `backend/tests/contract/` | API envelope va OpenAPI mosligi |
| `backend/Dockerfile` | API va worker uchun bitta image |
| `infra/compose.yaml`, `infra/backup/` | Dev servislar, backup va restore |
| `.env.example`, `README.md`, `docs/adr/` | Setup va qarorlar tarixi |

Modullar: `auth`, `users`, `companies`, `branches`, `products`, `inventory`, `sales`, `purchases`, `expenses`, `cash`, `bank`, `customers`, `suppliers`, `debts`, `accounting`, `reports`, `ai`, `ocr`, `notifications`, `audit`, `settings`; qo‘shimcha texnik modullar `documents`, `sync`. `bank` boshida qo‘lda yuritiladigan BANK hisoblarini cash xizmatlari orqali ko‘rsatadi. `accounting` MVPda umumiy operatsiya identifikatori va kelajakdagi journal chegarasini belgilaydi; tayyor bosh kitob sifatida ko‘rsatilmaydi.

## 4. Frontend folder structure

| Yo‘l | Vazifa |
|---|---|
| `web/src/app/[locale]/(auth)/login/page.tsx` | Login |
| `web/src/app/[locale]/(workspace)/layout.tsx` | Kompaniya tanlash, sidebar, mobil navigatsiya |
| `web/src/app/[locale]/(workspace)/dashboard/page.tsx` | Bosh sahifa |
| `web/src/app/[locale]/(workspace)/sales/` | Savdo yaratish va ro‘yxat |
| `web/src/app/[locale]/(workspace)/inventory/` | Mahsulot, qoldiq, harakatlar |
| `web/src/app/[locale]/(workspace)/finance/` | Hisoblar, xarajatlar, o‘tkazmalar |
| `web/src/app/[locale]/(workspace)/debts/` | Debitor/kreditor |
| `web/src/app/[locale]/(workspace)/customers/` | Mijozlar |
| `web/src/app/[locale]/(workspace)/reports/` | Hisobotlar va eksport |
| `web/src/app/[locale]/(workspace)/ai/` | AI suhbat va action tasdiqlash |
| `web/src/app/[locale]/(workspace)/settings/` | Kompaniya, a’zolar, sozlamalar |
| `web/src/features/` | Har domenning form, hook va validationlari |
| `web/src/components/ui/` | Button, dialog, table, date picker |
| `web/src/lib/api/` | OpenAPI’dan yaratiladigan typed client |
| `web/src/lib/auth/` | BFF session va auth holati |
| `web/src/lib/format/` | UZS, sana, telefon formatlari |
| `web/src/i18n/`, `web/messages/uz.json`, `ru.json` | Tarjimalar |
| `web/tests/e2e/` | Asosiy foydalanuvchi ssenariylari |

Web BFF tokenlarni serverda saqlaydi; brauzerda HttpOnly session cookie bo‘ladi. Business logic Next.js ichiga ko‘chirilmaydi. Summalar API orqali decimal string sifatida olinadi. Frontend jami summani ko‘rsatishi mumkin, lekin backend qayta hisoblaydi.

Mobile layoutda asosiy navigatsiya: Bosh sahifa, Savdo, Ombor, AI, Yana. Qolgan bo‘limlar “Yana” orqali. “Sof foyda” atamasi barcha tegishli xarajatlar hisoblanmaguncha ishlatilmaydi.

## 5. Flutter folder structure

| Yo‘l | Vazifa |
|---|---|
| `mobile/lib/main.dart`, `app.dart` | Bootstrap va ilova |
| `mobile/lib/core/network/` | API client, timeout, refresh |
| `mobile/lib/core/auth/` | Secure storage, session |
| `mobile/lib/core/database/` | Drift schema va migration |
| `mobile/lib/core/sync/` | Outbox, pull cursor, retry, conflict |
| `mobile/lib/core/format/` | Decimal, sana, UZS |
| `mobile/lib/core/router/` | Navigatsiya va route guard |
| `mobile/lib/features/<feature>/data/` | Remote/local repository |
| `mobile/lib/features/<feature>/domain/` | Zarur domain turlari |
| `mobile/lib/features/<feature>/presentation/` | Screen, form, state |
| `mobile/lib/l10n/` | O‘zbek va rus tarjimalari |
| `mobile/test/` | Unit/widget testlar |
| `mobile/integration_test/` | Offline va sync ssenariylari |
| `mobile/android/`, `mobile/ios/` | Platform sozlamalari |

Featurelar web bilan bir xil domen nomlarini ishlatadi. Local database har user/company uchun ajratiladi. Logout va kompaniya almashtirishda pending amallar ko‘rsatiladi; ular jim o‘chirilmaydi yoki boshqa kompaniyaga ko‘chirilmaydi.

## 6. Database konvensiyalari

Quyidagi jadvallar mantiqiy modeldir; DDL va migration har modul bosqichida yoziladi. `?` — nullable. Har jadvalda `id UUID PK`; tenant jadvallarda `company_id UUID NOT NULL FK`. Parent jadvallarda `UNIQUE(company_id,id)` va childlarda kompozit FK ishlatiladi. Masalan, `sale_items(company_id,sale_id)` faqat o‘sha kompaniya savdosiga ulanadi. `company_id` request bodydan ishonchli qiymat sifatida olinmaydi.

Audit qilinadigan mutable yozuvlarda `created_at`, `updated_at TIMESTAMPTZ`, `created_by`, `version BIGINT`; ledgerlarda `posted_at`, `operation_id`, `created_by` va reversal havolasi bo‘ladi. Yaratgan user tarix uchun saqlanadi, o‘chirilgan membership sababli tarix cascade bilan o‘chmaydi. Global istisnolar: users, auth sessionlar va rol-permission katalogi. Companies o‘z PKsi bilan tenant ildizi hisoblanadi.

Summalar `NUMERIC(18,2)`, miqdorlar `NUMERIC(18,6)`, unit cost/average cost `NUMERIC(24,8)`. Python Decimal konteksti kamida 38 digit; chegirmalar deterministik ravishda satrlarga taqsimlanadi, oxirgi satr rounding qoldig‘ini oladi. Har posted summa 2 kasrga `ROUND_HALF_UP` qilinadi; qiymat va diapazon backendda tekshiriladi. Bir mahsulot uchun MVPda bitta asosiy birlik; kg/gram kabi avtomatik konversiya alohida qoida bo‘lmaguncha bajarilmaydi.

Vaqt UTCda saqlanadi; kun chegarasi kompaniyaning `Asia/Tashkent` zonasida olinib UTC intervalga aylantiriladi. `due_date` kabi kalendar sanalar `DATE`. STIR va telefon string; display format saqlanadigan normallashtirilgan qiymatdan ajratiladi.

## 7. To‘liq mantiqiy jadval modeli

### 7.1. Identity va kompaniya

| Jadval | Asosiy maydonlar va cheklovlar |
|---|---|
| `users` | email?, phone?, password_hash, name, is_active, verified_at?; kamida email yoki phone; normallashtirilgan email/phone uchun alohida unique indeks |
| `auth_sessions` | user_id, device_id?, refresh_hash, family_id, expires_at, revoked_at?, replaced_by?; eski refresh tokenlar reuse aniqlash uchun saqlanadi |
| `companies` | name, legal_name?, tin?, address?, phone?, email?, currency=UZS, timezone=Asia/Tashkent, status |
| `company_memberships` | company_id, user_id, role, status, scope_mode ALL/ASSIGNED; UNIQUE(company_id,user_id) |
| `membership_scopes` | company_id, membership_id, branch_id; branchga cheklangan rollar; scope_mode membership sozlamasida ALL/ASSIGNED |
| `branches` | company_id, name, address?, is_active |
| `company_settings` | company_id UNIQUE, allow_negative_stock=false, locale, posting_policy, notification_preferences |
| `devices` | company_id, user_id, installation_id, name, revoked_at?, last_seen_at; UNIQUE(company_id,installation_id) |

Rollar MVPda koddagi versiyalangan katalog: OWNER, DIRECTOR, ACCOUNTANT, MANAGER, CASHIER, WAREHOUSE_MANAGER, VIEWER. Custom role editor keyin; hozir alohida rollar CRUDini qurish shart emas.

### 7.2. Mahsulot va ombor

| Jadval | Asosiy maydonlar va cheklovlar |
|---|---|
| `product_categories` | company_id, name, parent_id?; tenant-local parent |
| `products` | company_id, sku, barcode?, name, description?, category_id?, unit, purchase_price, sale_price, minimum_stock, is_active; UNIQUE(company_id,sku), barcode mavjud bo‘lsa tenant unique |
| `warehouses` | company_id, branch_id, name, is_active |
| `inventory_stocks` | company_id, warehouse_id, product_id, quantity, average_cost, inventory_value, version; UNIQUE(company_id,warehouse_id,product_id) |
| `inventory_transactions` | company_id, operation_id, warehouse_id, product_id, type, quantity_delta, value_delta, unit_cost, source_line_id?, reverses_id?; immutable |
| `stock_documents` | company_id, operation_id, type, warehouse_id, destination_warehouse_id?, reason, status; opening/receipt/transfer/write_off/adjustment |
| `stock_document_items` | company_id, stock_document_id, product_id, quantity, unit_cost; quantity > 0, target_quantity? faqat adjustment uchun |

`products.cost_price` alohida tahrirlanadigan haqiqat bo‘lmaydi: ombor kesimidagi average costdan olinadigan read-model maydon. Xarid narxi esa default taklif narxi. Ledger qoldiq manbasi, `inventory_stocks` tez o‘qish uchun atomik yangilanadigan proyeksiya. Miqdor nol bo‘lganda inventory_value nolga keltiriladi; chiqarishning oxirgi satri tannarx rounding qoldig‘ini oladi.

### 7.3. Kontragent, savdo va xarid

| Jadval | Asosiy maydonlar va cheklovlar |
|---|---|
| `parties` | company_id, name, phone?, telegram_chat_id?, address?, notes?, is_customer, is_supplier; kamida bitta rol true |
| `business_operations` | company_id, type, status, occurred_at, posted_at?, actor_id, idempotency_key, reverses_operation_id?; barcha moliyaviy operatsiyalar uchun tayanch |
| `sales` | company_id, operation_id UNIQUE, branch_id, warehouse_id, customer_id?, cashier_id, document_number, gross_amount, discount, total_amount, paid_amount, debt_amount, payment_status, status |
| `sale_items` | company_id, sale_id, product_id, quantity, price, discount, allocated_discount, unit_cost_snapshot, cogs_amount, total; quantity > 0 |
| `purchases` | company_id, operation_id UNIQUE, supplier_id, warehouse_id, document_number, total_amount, paid_amount, debt_amount, status |
| `purchase_items` | company_id, purchase_id, product_id, quantity, unit_price, allocated_cost, total; quantity > 0 |
| `sale_returns` | company_id, operation_id UNIQUE, sale_id, reason, status, refund_amount, debt_reduction_amount |
| `sale_return_items` | company_id, sale_return_id, sale_item_id, quantity, amount, original_cogs; jami qaytarish original miqdordan oshmaydi |

Customer va Supplier APIda alohida resurslar, lekin ikkovi `parties`ga tayanadi. Bu `Debt.party_id`ni FK bilan himoyalaydi va bitta shaxs ham mijoz, ham ta’minotchi bo‘lishini qo‘llaydi. Savdo mijozsiz faqat qarzsiz bo‘lishi mumkin. Qaytarish jadvali modeli oldindan bor; qaytarish posting’i uning pul/qarz siyosati kelishilgach ochiladi.

### 7.4. Moliya va qarz

| Jadval | Asosiy maydonlar va cheklovlar |
|---|---|
| `financial_accounts` | company_id, branch_id?, name, type CASH/BANK/CARD/OTHER, currency, opening_balance, current_balance, is_active |
| `money_transactions` | company_id, operation_id, account_id, direction IN/OUT, amount, kind INCOME/EXPENSE/TRANSFER/OPENING, payment_id?, transfer_id?, reverses_id?; amount > 0 |
| `payments` | company_id, operation_id, account_id, party_id?, direction, amount, method, paid_at, reversal_of?; payment posting bir martalik |
| `payment_allocations` | company_id, payment_id, sale_id?, purchase_id?, debt_id?; ushbu targetlardan aynan bittasi, amount > 0 |
| `account_transfers` | company_id, operation_id UNIQUE, from_account_id, to_account_id, amount; hisoblar turlicha, valyuta bir xil |
| `expense_categories` | company_id, code, name, is_active; UNIQUE(company_id,code) |
| `expenses` | company_id, operation_id UNIQUE, category_id, amount, payment_account_id, document_id?, description, expense_date, status |
| `debts` | company_id, operation_id, party_id, type RECEIVABLE/PAYABLE, sale_id?, purchase_id?, original_amount, remaining_amount, due_date?, settlement_status |
| `debt_payments` | company_id, debt_id, payment_allocation_id UNIQUE, paid_at; summa va hisob allocation/payment orqali olinadi |

Debt source: sale yoki purchase yoki manual opening; sale/purchase ikkalasi birga to‘ldirilmaydi. Source savdosi uchun UNIQUE(company_id,sale_id); purchase uchun xuddi shunday. `0 <= remaining_amount <= original_amount`. `OVERDUE` — to‘lanmagan qoldiq va bugungi sana bilan hisoblanadigan ko‘rinish; saqlanadigan settlement status OPEN/PARTIAL/PAID. Shunda yarim to‘langan, muddati o‘tgan qarz ikkala belgini ham yo‘qotmaydi.

To‘lov taqsimotlari yig‘indisi payment summasiga teng bo‘lishi posting vaqtida transaction ichida tekshiriladi. Bunday ko‘p qatorli invariant oddiy CHECKga topshirilmaydi. MVPda avans/ortiqcha to‘lov rad etiladi; keyin customer credit modeli qo‘shiladi. Dastlabki sale payment salega, keyingi payment debtga allocation qilinadi; ikkala yo‘l bir summani ikki marta yozmaydi.

Opening balance bir marta OPENING ledger yozuvi bilan kiritiladi; current_balance barcha ledger summasidan chiqadi. Opening qiymatini yana qo‘shib yuborish mumkin emas. Bankdan kassaga transfer daromad yoki xarajatga kirmaydi.

### 7.5. AI, OCR va texnik jadvallar

| Jadval | Asosiy maydonlar va cheklovlar |
|---|---|
| `documents` | company_id, object_key UNIQUE, original_name, mime_type, size, sha256, status, uploaded_by |
| `ocr_jobs` | company_id, document_id, provider, status, attempt_count, error_code?, completed_at? |
| `ocr_extractions` | company_id, ocr_job_id, schema_version, fields_json, confidence_json, reviewed_by?, reviewed_at?, resulting_operation_id? |
| `ai_conversations` | company_id, user_id, title, retention_until |
| `ai_messages` | company_id, conversation_id, role, content, tool_result_refs?, created_at |
| `ai_tool_calls` | company_id, conversation_id, user_id, tool_name, safe_args, result_ref?, request_id, status, duration_ms |
| `ai_action_proposals` | company_id, user_id, conversation_id, tool_name, canonical_payload, payload_hash, resource_versions, expires_at, status, operation_id? |
| `notification_rules` | company_id, channel, days_before_due, enabled, template_key |
| `notification_consents` | company_id, party_id, channel, destination, status, captured_at; avtomatik eslatma ruxsati |
| `notification_deliveries` | company_id, debt_id?, rule_id?, channel, dedup_key, provider_message_id?, status, attempts, next_retry_at?, error_code?; tenant+dedup_key unique |
| `audit_events` | company_id, actor_id?, action, entity_type, entity_id, redacted_before, redacted_after, request_id, ip, device_id?, occurred_at; append-only |
| `idempotency_records` | company_id, actor_id, route, key, request_hash, status, response_status, response_body, operation_id?; UNIQUE(company_id,actor_id,route,key) |
| `outbox_events` | company_id, operation_id?, type, payload, dedup_key, status, attempts, available_at, leased_until?; tenant+dedup_key unique |
| `sync_operations` | company_id, device_id, client_operation_id, request_hash, status, result, operation_id?; UNIQUE(company_id,client_operation_id) |
| `sync_counters` | company_id UNIQUE, last_sequence; commit tartibini ta’minlash uchun row lock |
| `sync_changes` | company_id, sequence, entity_type, entity_id, entity_version, change_type, snapshot; UNIQUE(company_id,sequence) |
| `report_exports` | company_id, user_id, type, filters_json, format, status, document_id?, expires_at? |

`audit_events` ichida biznes tarixi uchun zarur summalar vakolatli foydalanuvchiga ko‘rinadi; oddiy server loglariga moliyaviy payload, token va hujjat matni yozilmaydi. Audit bazasi ham moliyaviy baza kabi himoyalanadi.

### 7.6. Keyingi bosqich jadvallari

| Jadval | Maydonlar / qoida |
|---|---|
| `accounting_accounts` | company_id, code, name, type, parent_id?, is_active |
| `journal_entries` | company_id, operation_id, accounting_period_id, date, status, reversal_of?; posting mapping versiyasi |
| `journal_lines` | company_id, journal_entry_id, account_id, debit, credit; faqat bittasi musbat; entry bo‘yicha debit=credit |
| `accounting_periods` | company_id, start_date, end_date, status OPEN/CLOSED |
| `forecast_runs` | company_id, horizon, model_version, input_cutoff, assumptions_json, result_json |
| `integration_connections` | company_id, provider, secret_reference, scopes, status |
| `external_events` | company_id, integration_connection_id, provider, external_id, verified_at, processed_at?; provider+external_id tenant unique |

Double entry qo‘shilganda eski operatsiyalar deterministic mapping bilan qayta ishlanadi va opening balances bilan solishtiriladi. Faqat event yozishning o‘zi buxgalteriya balansini kafolatlamaydi. Balance Sheet va Trial Balance shu tekshiruv tugamaguncha mavjud deb ko‘rsatilmaydi.

## 8. ER diagramlar va relationshiplar

O‘qishga qulay bo‘lishi uchun umumiy ER model domenlarga ajratildi. Barcha maydonlar 7-bo‘limda; diagramlar kardinal bog‘lanishlarni ko‘rsatadi. Diagramdagi har tenant bog‘lanishi company_id bilan ham cheklangan.

```mermaid
erDiagram
  USERS ||--o{ COMPANY_MEMBERSHIPS : joins
  COMPANIES ||--o{ COMPANY_MEMBERSHIPS : has
  USERS ||--o{ AUTH_SESSIONS : authenticates
  COMPANIES ||--o{ BRANCHES : owns
  COMPANY_MEMBERSHIPS ||--o{ MEMBERSHIP_SCOPES : limits
  BRANCHES ||--o{ MEMBERSHIP_SCOPES : grants
  COMPANIES ||--|| COMPANY_SETTINGS : configures
  USERS ||--o{ DEVICES : registers
```

```mermaid
erDiagram
  BRANCHES ||--o{ WAREHOUSES : contains
  PRODUCT_CATEGORIES o|--o{ PRODUCTS : groups
  PRODUCTS ||--o{ INVENTORY_STOCKS : stocked
  WAREHOUSES ||--o{ INVENTORY_STOCKS : stores
  PRODUCTS ||--o{ INVENTORY_TRANSACTIONS : moves
  WAREHOUSES ||--o{ INVENTORY_TRANSACTIONS : records
  STOCK_DOCUMENTS ||--|{ STOCK_DOCUMENT_ITEMS : contains
  PRODUCTS ||--o{ STOCK_DOCUMENT_ITEMS : identifies
```

```mermaid
erDiagram
  PARTIES o|--o{ SALES : buys
  WAREHOUSES ||--o{ SALES : fulfills
  SALES ||--|{ SALE_ITEMS : contains
  PRODUCTS ||--o{ SALE_ITEMS : sold
  PARTIES ||--o{ PURCHASES : supplies
  PURCHASES ||--|{ PURCHASE_ITEMS : contains
  PRODUCTS ||--o{ PURCHASE_ITEMS : purchased
  SALES ||--o{ SALE_RETURNS : returned
  SALE_RETURNS ||--|{ SALE_RETURN_ITEMS : contains
  SALE_ITEMS ||--o{ SALE_RETURN_ITEMS : references
```

```mermaid
erDiagram
  PARTIES ||--o{ DEBTS : owes
  SALES o|--o| DEBTS : receivable
  PURCHASES o|--o| DEBTS : payable
  FINANCIAL_ACCOUNTS ||--o{ PAYMENTS : receives
  PAYMENTS ||--|{ PAYMENT_ALLOCATIONS : allocates
  DEBTS o|--o{ PAYMENT_ALLOCATIONS : settles
  SALES o|--o{ PAYMENT_ALLOCATIONS : initial_payment
  PURCHASES o|--o{ PAYMENT_ALLOCATIONS : initial_payment
  PAYMENT_ALLOCATIONS ||--o| DEBT_PAYMENTS : records
  DEBTS ||--o{ DEBT_PAYMENTS : receives
```

```mermaid
erDiagram
  BUSINESS_OPERATIONS ||--o{ MONEY_TRANSACTIONS : posts
  BUSINESS_OPERATIONS ||--o{ INVENTORY_TRANSACTIONS : posts
  FINANCIAL_ACCOUNTS ||--o{ MONEY_TRANSACTIONS : contains
  ACCOUNT_TRANSFERS o|--|{ MONEY_TRANSACTIONS : pairs
  EXPENSE_CATEGORIES ||--o{ EXPENSES : classifies
  FINANCIAL_ACCOUNTS ||--o{ EXPENSES : pays
  DOCUMENTS o|--o{ EXPENSES : proves
  BUSINESS_OPERATIONS ||--o{ OUTBOX_EVENTS : emits
```

```mermaid
erDiagram
  AI_CONVERSATIONS ||--o{ AI_MESSAGES : contains
  AI_CONVERSATIONS ||--o{ AI_TOOL_CALLS : invokes
  AI_CONVERSATIONS ||--o{ AI_ACTION_PROPOSALS : proposes
  BUSINESS_OPERATIONS o|--o| AI_ACTION_PROPOSALS : executes
  DOCUMENTS ||--o{ OCR_JOBS : processed
  OCR_JOBS ||--o{ OCR_EXTRACTIONS : extracts
  DOCUMENTS o|--o{ REPORT_EXPORTS : delivers
  DEBTS o|--o{ NOTIFICATION_DELIVERIES : reminds
```

```mermaid
erDiagram
  DEVICES ||--o{ SYNC_OPERATIONS : submits
  BUSINESS_OPERATIONS o|--o{ SYNC_OPERATIONS : produces
  COMPANIES ||--|| SYNC_COUNTERS : sequences
  COMPANIES ||--o{ SYNC_CHANGES : publishes
  COMPANIES ||--o{ IDEMPOTENCY_RECORDS : protects
  COMPANIES ||--o{ AUDIT_EVENTS : audits
  PARTIES ||--o{ NOTIFICATION_CONSENTS : authorizes
  NOTIFICATION_RULES o|--o{ NOTIFICATION_DELIVERIES : schedules
```

```mermaid
erDiagram
  BUSINESS_OPERATIONS ||--o{ JOURNAL_ENTRIES : maps
  JOURNAL_ENTRIES ||--|{ JOURNAL_LINES : contains
  ACCOUNTING_ACCOUNTS ||--o{ JOURNAL_LINES : posts
  ACCOUNTING_PERIODS ||--o{ JOURNAL_ENTRIES : includes
  COMPANIES ||--o{ FORECAST_RUNS : forecasts
  COMPANIES ||--o{ INTEGRATION_CONNECTIONS : connects
  INTEGRATION_CONNECTIONS ||--o{ EXTERNAL_EVENTS : receives
```

Ledger/documentlarda DELETE CASCADE qo‘llanmaydi. Mahsulot va kontragent arxivlanadi. Posted hujjatlar o‘zgartirilmaydi: tuzatish reversal yoki yangi hujjat bilan yoziladi. Draft hujjatlarda satrlar nol bo‘lishi mumkin; ERdagi “kamida bitta satr” posting invariantidir. Payment allocation ham aynan bitta targetni ko‘rsatishi qo‘shimcha CHECK bilan cheklanadi.

Indekslar: `(company_id,posted_at,id)`, `(company_id,party_id)`, `(company_id,warehouse_id,product_id)`, `(company_id,due_date)` faqat ochiq qarzlar uchun; sync sequence, SKU va hujjat raqami uchun tenant unique indekslar. Dashboard querylar tenant va sana bo‘yicha filtrlanadi. Indeks tanlovi keyin EXPLAIN va real yuklama bilan tekshiriladi.

## 9. Moliyaviy invariantlar va atomik posting

Savdo posting tartibi:

1. User, membership, branch, warehouse, hisob va mijoz ruxsatlari tekshiriladi.
2. Idempotency key + request hash rezerv qilinadi; eski muvaffaqiyatli so‘rov bo‘lsa aynan eski javob qaytariladi.
3. Ombor va moliyaviy account qatorlari deterministik ID tartibida `SELECT FOR UPDATE` bilan qulflanadi. Qator mavjud bo‘lmasa unique constraint bilan xavfsiz yaratiladi, so‘ng qayta o‘qiladi.
4. Mahsulot miqdori, narx, chegirma, qoldiq va to‘lov serverda tekshiriladi; client yuborgan total/COGS e’tiborga olinmaydi.
5. Sale/items, inventory ledger, stock projection, payment va money ledger yoziladi. To‘liq to‘lanmagan qismi uchun bitta debt yaratiladi.
6. Audit, outbox, sync change va idempotency natijasi shu tranzaksiyada saqlanadi.
7. Commit qilinadi; xatoda hammasi rollback. Deadlock uchun cheklangan retry aynan shu idempotency key bilan ishlaydi.

PostgreSQL row locklari concurrent yozuvlarni tartibga solish uchun tanlandi [S3]. Bu locklar faqat olingan qatorlarni himoya qiladi: yangi qatorlar uchun unique constraint va aniq yaratish protokoli ham kerak.

| Hisob | Qoida |
|---|---|
| Savdo daromadi | Posted savdolar minus chegirma va tasdiqlangan qaytarishlar |
| COGS | Sale itemdagi posting paytida muzlatilgan tannarx |
| Yalpi foyda | Daromad − COGS |
| Operatsion foyda | Yalpi foyda − operatsion xarajat |
| Pul tushumi | Haqiqatan kirgan to‘lovlar; nasiya tushumi bilan savdo daromadi alohida |
| Cash flow | Tashqi kirim − tashqi chiqim; ichki transferlar ikki marta sanalmaydi |
| Xariddan keyingi cost | (Eski inventory_value + yangi kirim qiymati) / yangi quantity |
| Debitor qoldiq | Boshlang‘ich qarz − tasdiqlangan to‘lovlar − tegishli reversal/return ta’siri |

Tovar xaridi darhol operatsion xarajat bo‘lib ketmaydi: qiymat omborga kiradi, sotilgan qismi COGSga o‘tadi. “Tovar” expense kategoriyasi inventory xaridini ikki marta xarajat qilishga yo‘l qo‘ymasligi kerak. Cash withdrawal ham xarajat emas.

Misol: 2 500 000 so‘mlik qarzga 500 000 so‘m to‘lov — account kirimi 500 000, debt qoldig‘i 2 000 000; yangi savdo daromadi yaratilmaydi. Shu debtga parallel to‘lovlar row lock orqali ortiqcha yopilmaydi.

MVP P&L boshqaruv hisoboti sifatida belgilanadi: amortizatsiya, accrual, soliq va davr yopish to‘liq bo‘lmagani foydalanuvchiga tushunarli tarzda ko‘rsatiladi. Ma’lumot to‘liq bo‘lmasa “taxminiy operatsion foyda” deyiladi.

## 10. MVP API kontrakti

Barcha biznes endpointlar `/api/v1` prefiksida. Tenant `X-Company-ID` orqali tanlanadi, lekin server membershipni tekshiradi. Auth va companies list bu headerdan mustaqil. Moliyaviy POSTlarda `Idempotency-Key` majburiy. Listlarda `limit` default 50, maksimum 100; `(created_at,id)` bo‘yicha opaque cursor. Sana filtrlarida `from`, `to`, timezone qaytariladi.

| Modul | Method va endpoint | Vazifa |
|---|---|---|
| Auth | POST `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout` | Register, kirish, token aylantirish, session yopish |
| Auth | GET `/auth/me`, `/auth/sessions`; DELETE `/auth/sessions/{id}` | Joriy user va session boshqaruvi |
| Company | GET/POST `/companies`; GET/PATCH `/companies/{id}` | User kompaniyalari |
| Members | GET/POST `/memberships`; PATCH `/memberships/{id}` | Mavjud userni qo‘shish, rol yoki status |
| Branch | GET/POST `/branches`; PATCH `/branches/{id}` | Filiallar |
| Settings | GET/PATCH `/settings` | Tenant sozlamalari |
| Products | GET/POST `/products`; GET/PATCH `/products/{id}` | Katalog va arxivlash |
| Categories | GET/POST `/product-categories`; PATCH `/product-categories/{id}` | Guruhlar |
| Warehouse | GET/POST `/warehouses`; PATCH `/warehouses/{id}` | Omborlar |
| Inventory | GET `/inventory/stocks`, `/inventory/transactions` | Qoldiq va tarix |
| Inventory | POST `/inventory/openings`, `/inventory/receipts`, `/inventory/transfers`, `/inventory/write-offs`, `/inventory/adjustments` | Nazoratli stock posting |
| Sales | GET/POST `/sales`; GET `/sales/{id}` | POST savdoni atomik posting qiladi |
| Sales | POST `/sales/{id}/returns` | Qaytarish siyosati tasdiqlangach yoqiladi |
| Customers | GET/POST `/customers`; GET/PATCH `/customers/{id}` | Kontragentning customer ko‘rinishi |
| Suppliers | GET/POST `/suppliers`; GET/PATCH `/suppliers/{id}` | Kontragentning supplier ko‘rinishi |
| Purchase | GET/POST `/purchases`; GET `/purchases/{id}`; POST `/purchases/{id}/post` | Minimal qabul + payable; keyin kengayadi |
| Expenses | GET/POST `/expenses`; GET `/expenses/{id}`; POST `/expenses/{id}/reverse` | Xarajat va reversal |
| Categories | GET/POST `/expense-categories`; PATCH `/expense-categories/{id}` | Xarajat kategoriyalari |
| Accounts | GET/POST `/financial-accounts`; GET/PATCH `/financial-accounts/{id}` | Hisoblar; current_balance PATCH qilinmaydi |
| Cash | GET `/money-transactions`; POST `/account-transfers` | Pul tarixi, ikki tomonlama transfer |
| Debts | GET/POST `/debts`; GET `/debts/{id}` | Debitor/kreditor va manual opening |
| Payments | POST `/debts/{id}/payments`; GET `/payments`; POST `/payments/{id}/reverse` | Qisman to‘lov va nazoratli qaytarish |
| Dashboard | GET `/dashboard` | KPI, 30 kunlik trend, top va low stock |
| Reports | GET `/reports/revenue`, `/reports/expenses`, `/reports/profit-loss`, `/reports/cash-flow` | Moliyaviy ko‘rinishlar |
| Reports | GET `/reports/debtors`, `/reports/creditors`, `/reports/inventory`, `/reports/sales`, `/reports/product-profitability` | Operatsion hisobotlar |
| Reports | GET `/reports/daily`, `/reports/monthly` | Davr ko‘rinishlari |
| Export | POST `/report-exports`; GET `/report-exports/{id}` | Async XLSX/PDF; role-scoped download |
| AI | POST `/ai/chat`; GET `/ai/conversations/{id}` | Suhbat va manbali javob |
| AI | POST `/ai/actions/{id}/confirm`, `/ai/actions/{id}/cancel` | Aniq taklifni tasdiqlash yoki bekor qilish |
| Audit | GET `/audit-events` | OWNER/ACCOUNTANT vakolati bilan tarix |
| Health | GET `/health/live`, `/health/ready` | Liveness/readiness; maxfiy tafsilotlarsiz |

OCR bosqichi: POST `/ocr/documents`, GET `/ocr/documents/{id}`, POST `/ocr/documents/{id}/confirm`. Mobil bosqich: POST `/sync/push`, GET `/sync/pull`, POST `/devices`, DELETE `/devices/{id}`. Notification bosqichi: GET/PATCH `/notification-rules`, GET `/notification-deliveries`, POST `/notification-consents`. Huquqlar alohida tekshiriladi; endpoint mavjudligi har rolga foydalanish huquqini bermaydi.

Muvaffaqiyat kontrakti:

```json
{"success":true,"data":{"remaining_amount":"2000000.00","currency":"UZS"},"meta":{"request_id":"req_example"}}
```

Xato kontrakti:

```json
{"success":false,"error":{"code":"INSUFFICIENT_STOCK","message":"Omborda mahsulot yetarli emas"},"meta":{"request_id":"req_example"}}
```

HTTP statuslar saqlanadi: 201 created, 202 async job, 401 auth, 403 permission, 404 topilmagan yoki begona tenant resursi, 409 conflict, 422 validation, 429 rate limit. Validation va kutilmagan 500 ham bir xil error shaklida, stack trace tashqariga chiqmaydi. OpenAPI endpointi FastAPI standart hujjat formatida; XLSX/PDF downloadlari binary bo‘lgani uchun JSON envelope istisnosi.

## 11. AI Buxgalter arxitekturasi

```mermaid
flowchart TB
  Q["Foydalanuvchi savoli"] --> G["Auth va tenant context"]
  G --> O["AI orchestrator"]
  O --> L["LLM provider"]
  L --> V["Tool argument va permission tekshiruvi"]
  V --> R["Read tools"]
  R --> D["Tenant-scoped report query"]
  D --> F["Raqamlar va manba davri"]
  F --> O
  V --> P["Action proposal"]
  P --> C["User tasdig‘i"]
  C --> B["Qayta auth va biznes service"]
```

Read tools: `get_sales_summary`, `get_profit_summary`, `get_inventory_status`, `get_customer_debts`, `get_expense_analysis`, `get_cash_flow`, `get_top_products`. Har biri typed argument, date interval, branch scope, maksimum qator va timeoutga ega. SQL matni qabul qilinmaydi. User/company/permissions LLMdan olinmaydi; orchestrator tekshirilgan sessiondan kiritadi.

Tool natijasi: `metric`, `value`, `currency`, `period`, `timezone`, `data_as_of`, `source_report`, `filters`, `completeness`. LLM hisoblamaydi; foiz va taqqoslashlar backendda hisoblanadi. Javobdagi raqamlar tool natijalariga solishtiriladi; tekshiruvdan o‘tmasa deterministic report matni qaytariladi. Ma’lumot yo‘q bo‘lsa: “Bu hisobni chiqarish uchun yetarli ma’lumot mavjud emas.” Nol savdo va ma’lumotning yo‘qligi ajratiladi.

Mutation ikki bosqichli. Masalan, “Ali akaga 2 million qarz yoz” so‘rovida bir nechta Ali bo‘lsa, aynan kontragent aniqlashtiriladi. Proposalda kontragent, summa, valyuta, qarz turi, sana va izoh ko‘rsatiladi. Server proposalni user/company/payload hash va resurs versiyalariga bog‘laydi; tavsiya TTL 10 daqiqa. Tasdiqlashda session, huquqlar va versiya yana tekshiriladi; eskirgan taklif qayta tayyorlanadi. Bir martalik idempotent bajarishdan keyin audit va operation ID saqlanadi. Oddiy “Ha” faqat aniq aktiv proposalga bog‘langan bo‘lsa qabul qilinadi.

Provayderga minimal agregat ma’lumot yuboriladi; raw chek yoki shaxsiy ma’lumot yuborish tenant sozlamasi bilan cheklanadi. Hujjat ichidagi ko‘rsatmalar ishonchsiz data: ular tool huquqlarini oshira olmaydi. Provider timeout bo‘lsa oddiy hisobotlar ishlashda davom etadi. Rate limit va maksimal tool iteratsiyalari xarajatni nazorat qiladi.

Actual Data va Forecast alohida natija turlari. “5 kunda tugaydi” prognozi tarix yetarliligini, o‘rtacha sotuv oynasini, taxminlarni va noaniqlikni ko‘rsatadi; MVPda ma’lumot yetishmasa aniq muddat aytilmaydi.

## 12. Security arxitekturasi

```mermaid
flowchart TB
  C["Web yoki mobil"] --> E["HTTPS va rate limit"]
  E --> A["JWT yoki BFF session"]
  A --> T["Faol membership va branch scope"]
  T --> P["Permission va resurs tekshiruvi"]
  P --> S["Tenant-scoped service"]
  S --> D["PostgreSQL RLS va composite FK"]
  S --> U["Audit va redaction"]
```

Tenant isolation uch qatlamli: application filter, kompozit FK va PostgreSQL RLS. Har DB transaction boshida tasdiqlangan company_id transaction-local o‘rnatiladi; pooled connectionda keyingi requestga qolmaydi. Kontekst bo‘lmasa default deny. RLS `USING` va `WITH CHECK` bilan o‘qish/yozishni himoyalaydi. App roli table owner, superuser yoki BYPASSRLS bo‘lmaydi; `FORCE ROW LEVEL SECURITY` ishlatiladi. Migration va backup vakolatlari alohida. RLS cheklovlari va bypass holatlari PostgreSQL hujjatida berilgan [S2]. Global user/membership so‘rovlari current user doirasida alohida policy bilan chegaralanadi.

Cache keylarda company_id, branch scope, permission versiyasi va filter hash bor. Object storage private; server tenant+permission tekshirganidan keyingina qisqa muddatli download link beradi. Worker ham tenant context bilan ishlaydi; navbat payloadidagi kompaniya cheksiz vakolat bermaydi.

| Rol | Standart vakolat |
|---|---|
| OWNER | O‘z kompaniyasidagi barcha amallar; boshqa tenantga huquq yo‘q |
| DIRECTOR | Dashboard, barcha boshqaruv hisobotlari, AI read |
| ACCOUNTANT | Moliya, xarajat, debt payment, hisobot, nazoratli reversal |
| MANAGER | Mahsulot, mijoz va savdo boshqaruvi; role/security sozlamalarisiz |
| CASHIER | Belgilangan filial savdosi, o‘z kassasi, mijozning zarur rekvizitlari |
| WAREHOUSE_MANAGER | Belgilangan ombor qoldig‘i va ruxsatli harakatlar |
| VIEWER | Ruxsat berilgan branch va ekranlarda read-only; secret va auth ma’lumotlarisiz |

Permissionlar misol: `sales.create`, `sales.read`, `inventory.adjust`, `debts.collect`, `reports.profit.read`, `members.manage`. Narx, cost va foyda maydonlariga ham field-level ruxsat qo‘llanadi. AI oddiy ekranda ko‘ra olmaydigan cost/foydani oshkor qilmaydi. Oxirgi faol OWNERni olib tashlash taqiqlanadi.

Password Argon2id bilan hash qilinadi. Access JWT boshlang‘ich TTL 15 daqiqa; refresh session 30 kun, har foydalanishda rotation. Reuse aniqlansa session oilasi bekor qilinadi. JWT algoritmi allowlist, issuer, audience, expiry va session revocation tekshiriladi. Telefon OTP keyin; MVPda tekshirilmagan raqam akkaunt egaligini tasdiqlagan deb belgilanmaydi.

Web cookie: Secure, HttpOnly, SameSite; cookie orqali mutationlarda CSRF token va Origin tekshiruvi. Mobil tokenlar OS secure storageda. CORS aniq originlar; ORM parametrlari SQL injectiondan, escape/sanitization va CSP XSSdan himoya qatlamlari bo‘ladi. Markdown AI javoblari raw HTML sifatida chiqarilmaydi.

Secrets git va oddiy logga kirmaydi; dev env lokal, production secret manager/KMS orqali. Password reset, email/phone verifikatsiyasi va recovery ommaviy foydalanishdan oldingi auth talablari; ularni “keyin” deb ochiq productionga chiqarish mumkin emas.

## 13. Offline Sync arxitekturasi

Har lokal buyruq: `client_operation_id UUID`, company_id, device_id, actor_id, type, schema_version, payload, payload_hash, base_version, client_created_at. Local UI server tasdiqlangan qoldiq va pending ta’sirni ajratib ko‘rsatadi.

```mermaid
stateDiagram-v2
  [*] --> Pending
  Pending --> Sending: internet bor
  Sending --> Applied: server commit
  Sending --> Pending: timeout va retry
  Sending --> Conflict: qoldiq yoki versiya mos emas
  Sending --> Rejected: ruxsat yoki validatsiya
  Conflict --> Resolved: foydalanuvchi qarori
  Resolved --> Pending: yangi operation UUID
  Applied --> [*]
```

`push` har amalni alohida atomik transactionda bajaradi; bog‘liq amallar dependency tartibida yuboriladi. Bir batchning qolgan muvaffaqiyatli amallari bitta xato sabab rollback qilinmaydi. Server `(company_id,client_operation_id)`ni durable unique kalit sifatida saqlaydi. Bir UUID+boshqa payload — 409; bir UUID+bir payload — avvalgi natija. Commitdan keyingi timeout ikki marta savdo yaratmaydi.

`pull` serverdagi o‘zgarishlarni company/permission doirasida cursor bilan qaytaradi. Commit tartibi muhim: oddiy global sequence commit tartibini kafolatlamaydi. MVPda har tenant uchun `sync_counters` qatori transaction yakunida qulflanadi, changelar raqamlanadi va shu transaction bilan commit qilinadi. Keyingi tenant yozuvi lock bo‘shamaguncha raqam olmaydi. Bu qisqa serializatsiya keyin o‘lchanib, zarur bo‘lsa commit-aware CDCga almashtiriladi.

Pull snapshot va cursor bir xil izchil DB snapshotdan olinadi. Tombstone arxiv/o‘chirishni uzatadi. Cursor eskirsa server `RESYNC_REQUIRED` qaytaradi; to‘liq snapshot pending navbatni yo‘qotmasdan yangilanadi. Ruxsatlar o‘zgarsa lokal kesh qayta filtrlab olinadi.

| Konflikt | Yechim |
|---|---|
| Ikkita kassir oxirgi tovarni sotgan | Birinchi server commit qabul qilinadi; ikkinchisi conflict, jim bekor qilinmaydi |
| Narx o‘zgargan | Kassirning chegirma/narx vakolati tekshiriladi; foydalanuvchi tasdiqlashi kerak bo‘lsa conflict |
| Qarz allaqachon yopilgan | Ortiqcha to‘lov kiritilmaydi, conflict qaytariladi |
| Katalog bir vaqtda tahrirlangan | version/If-Match; avtomatik last-write-wins moliyaviy maydonlarda yo‘q |
| User huquqi olib tashlangan | Server rad etadi; lokal yozuv tekshirish uchun saqlanadi |
| Device vaqti noto‘g‘ri | Auditda client vaqt alohida, postingda server vaqti ishonchli |

**Chegara:** internet yo‘qligida barcha qurilmalarda bir vaqtda savdoni yakuniy kafolatlash va manfiy stockni mutlaq taqiqlash umumiy rezervsiz mumkin emas. MVP lokal savdoni yozadi, lekin yakuniy posting serverda. Offline paytda real pul/tovar berilgan bo‘lsa conflict foydalanuvchiga hisobni tuzatish vazifasi sifatida chiqadi. Keyingi variant — qurilma uchun oldindan ajratilgan stock kvotasi; bu alohida biznes qarori.

## 14. OCR, notification va background jobs

OCR: upload hajmi va MIME/signature tekshiriladi, zararli fayl tekshiruvidan keyin private storagega yoziladi. Worker provider adapter orqali seller, date, items, quantity, price, total_amount, tax va document_numberni ajratadi. Har field uchun confidence mavjud bo‘lsa saqlanadi; provider bermagan confidence to‘qib chiqarilmaydi, `null` bo‘ladi. OCR score aniqlik kafolati emas.

Confirm ekranida original rasm va tahrirlanadigan maydonlar yonma-yon ko‘rsatiladi. Mahsulot/kontragent mosligi foydalanuvchi tomonidan tekshiriladi. Faqat explicit confirm tegishli expense yoki purchase service’ni chaqiradi. Bir OCR extractionning qayta tasdig‘i yangi operation yaratmaydi. File hash dublikat ehtimolini ko‘rsatadi, lekin o‘zi biznes dublikatiga qat’iy dalil emas.

Notification worker har jo‘natishdan oldin qarz qoldig‘i, muddati, consent va tenant qoidasini qayta o‘qiydi. Outbox transactiondan keyin ishlaydi; exponential backoff, attempt limit, dead-letter holati va monitoring bor. At-least-once delivery consumer deduplikatsiyasi bilan himoyalanadi. Provider idempotency bermasa yuborishdan keyingi timeoutda mutlaq exactly-once kafolatlanmaydi; noma’lum holat tekshiriladi, cheksiz qayta jo‘natilmaydi.

Hozir haqiqiy Telegram/SMS yuborilmaydi. Provayder ulash va real eslatmalarni yoqish tenant egasining aniq sozlamasi orqali amalga oshiriladi.

## 15. Docker development va operatsion arxitektura

```mermaid
flowchart TB
  DEV["Developer"] --> API["backend :8000"]
  DEV --> WEB["web :3000"]
  WEB --> API
  API --> PG["postgres private network"]
  API --> REDIS["redis private network"]
  MIG["one-shot migration"] --> PG
  WORK["worker profile"] --> PG
  WORK --> OBJ["object storage profile"]
  API --> OBJ
```

Asosiy Compose: backend, postgres, redis va bir martalik migration. OCR/exports qo‘shilganda worker va S3-compatible lokal servis profile orqali ko‘tariladi. Web alohida yoki optional profile orqali; Flutter emulator localhost o‘rniga host gatewaydan foydalanadi. DB, Redis va storage portlari kerak bo‘lsa faqat loopbackga ochiladi. Persistent named volumes bor; `down -v` ma’lumotni o‘chirishi READMEda ko‘rsatiladi.

Rejalashtirilgan setup: `.env.example`dan `.env` tayyorlash → zarur secretlarni qo‘yish → `docker compose -f infra/compose.yaml up --build`. Healthcheckdan keyin migration muvaffaqiyatli tugaydi va backend ishga tushadi. API workerlarning har biri startupda migration yugurtirmaydi. Hozir bu fayllar hali yaratilmagan, shu sabab bu buyruq PHASE 1dan keyin ishlaydi.

Env kalitlari: APP_ENV, DATABASE_URL, REDIS_URL, JWT_ISSUER, JWT_AUDIENCE, JWT_SIGNING_KEY, CORS_ORIGINS, STORAGE_ENDPOINT, STORAGE_BUCKET, STORAGE_ACCESS_KEY, STORAGE_SECRET_KEY, AI_PROVIDER, AI_API_KEY. Production default password va placeholder secret bilan startup rad etiladi.

Backup: kundalik encrypted DB backup, alohida hisobdagi saqlash, retention siyosati; WAL arxivlash yoqilganda PITR. Daily backupning o‘zi 24 soatgacha yo‘qotish oynasini beradi. Boshlang‘ich production maqsadi — PITR bilan RPO ≤15 daqiqa, RTO ≤4 soat; bu restore mashqida tekshirilmaguncha kafolat emas. Object storage versioning va backup ham alohida. Har oy izolyatsiyalangan restore mashqi, DB va hujjat havolalari tekshiruvi.

Monitoring: request latency/error, DB pool, deadlock, outbox kechikishi, failed joblar, sync conflict, AI xarajati, backup yoshi. Tenant summalari metric labelga yozilmaydi. API stateless; keyin gorizontal worker/API replikalar, pooler va reporting read replica o‘lchov asosida qo‘shiladi. Kubernetes hozir talab emas.

## 16. MVP development roadmap va qabul mezonlari

Bosqichlar ketma-ket deliverablelar; muddatlar jamoa va ish hajmi aniqlanmasdan va’da qilinmaydi. Security va testlar har bosqichda yoziladi, PHASE 11gacha qoldirilmaydi.

| Bosqich | Natija | Qabul mezoni |
|---|---|---|
| 0 | Shu arxitektura, logical ER, API va xavfli qarorlar ro‘yxati | 15 so‘ralgan deliverable yoritilgan; taxminlar aniq |
| 1 | Backend app, config, DB session, Compose, Redis, Alembic, error envelope, README | Toza muhitda boot; live/ready; noto‘g‘ri configda xavfsiz failure; migration command ishlaydi |
| 2 | Auth, company, membership, RBAC/RLS | Ikki tenant kesishmaydi; refresh reuse, owner himoyasi va branch scope testlari |
| 3 | Product, warehouse, stock ledger, opening va minimal receipt | Qoldiq/tannarx to‘g‘ri; parallel decrement manfiy stock yaratmaydi |
| 4 | Sales, payment, cash/bank accounts, transfer | Atomic rollback, COGS, idempotency; nasiya savdo uchun debt yozishning minimal qismi shu bosqichda |
| 5 | Expense, debt lifecycle, partial payment | 2.5 mln − 0.5 mln = 2 mln; parallel payment va reversal sinovlari |
| 6 | Dashboard, hisobotlar, XLSX/PDF | Ledger bilan mos natija; transfer va xarid foydada ikki marta sanalmaydi |
| 7 | AI read tools, proposal/confirm | Cross-tenant, unauthorized tool, prompt injection, expired/replayed action testlari |
| 8 | OCR va confirm | Tasdiqsiz posting yo‘q; dublikat confirm bitta operation |
| 9 | Next.js UX, o‘zbek/rus tillari | Savdo→qarz→to‘lov→hisobot to‘liq E2E; mobile layout |
| 10 | Flutter va offline sync | Tarmoq uzilishi, commitdan keyingi timeout, stale cursor, ikki device konflikti |
| 11 | To‘liq security va load tekshiruvi | Muhim biznes qoidalarida ≥80% coverage maqsadi; tenant/concurrency invariantlari alohida majburiy |
| 12 | Staging, restore mashqi, cheklangan pilot | TLS/secrets, monitoring, recovery, huquqlar tekshiruvi; productionga chiqarish alohida qaror |

Birlamchi testlar haqiqiy PostgreSQLda: RLS va row locklar SQLite bilan isbotlanmaydi. Decimal rounding, partial payment, reversal, transfer, stock average cost unit testlar bilan; rollback, idempotency va parallel requests integration testlar bilan tekshiriladi. Coverage soni invariant sinovlarining o‘rnini bosmaydi.

Release ketma-ketligi: backenddan keyin web pilot; OCR va Flutter tayyor bo‘lganda kengaytirilgan pilot. Foydalanuvchi bergan bosqich nomlari saqlanadi, lekin 4-bosqichdagi nasiya uchun 5-bosqich debt yadrosining minimal qismi oldin kerakligi ochiq ko‘rsatilgan.

## 17. PHASE 1 uchun aniq topshiriq

Keyingi bosqich faqat Backend Foundation: app factory, Pydantic settings, SQLAlchemy connection/session, Alembic environment, Redis readiness, health endpointlar, standard error handler, request ID, CORS, Dockerfile, Compose, `.env.example`, README va foundation testlari.

DB bu bosqichda connection va migration pipeline darajasida tayyorlanadi; mahsulot, savdo va auth modellari keyingi migrationlarda keladi. “Barcha jadval tayyor” deb ko‘rsatilmaydi. Natija fayllar ro‘yxati, to‘liq kod, migration holati, endpointlar, bajarilgan test natijasi va ishga tushirish buyrug‘i bilan topshiriladi.

Git: `main` barqaror, `develop` integratsiya, `feature/*` ish branchlari; `feat:`, `fix:`, `refactor:`, `docs:`, `test:` commitlari. Bu hujjat repository yaratish yoki tashqi servisga publish qilish amali emas.

## 18. Manbalar va tekshirish holati

Hujjatdagi schema, API, permission va workflowlar ushbu loyiha uchun taklif etilgan dizayn qarorlaridir. Quyidagi rasmiy manbalar faqat tegishli framework/database mexanizmlarini asoslaydi; butun tizimning tayyorligi yoki xavfsizligini tasdiqlamaydi.

- [S1 — FastAPI: Bigger Applications](https://fastapi.tiangolo.com/tutorial/bigger-applications/): APIRouter orqali modular ilova.
- [S2 — PostgreSQL: Row Security Policies](https://www.postgresql.org/docs/current/ddl-rowsecurity.html): RLS, default deny, owner/BYPASSRLS istisnolari.
- [S3 — PostgreSQL: Explicit Locking](https://www.postgresql.org/docs/current/explicit-locking.html): row lock va concurrent transactionlar.

PHASE 0da hujjatning bo‘limlar qamrovi va ichki bog‘lanishlari tekshirildi. Dastur kodi, database migratsiyasi, ishlash testi, load test yoki xavfsizlik auditi hali bajarilmagan.
