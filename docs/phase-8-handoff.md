# 8-bosqich — OCR va hujjatlar

Versiya 0.8.0, migratsiya `0007_documents_ocr`.

## Oqim

1. Foydalanuvchi filial va PNG/JPEG/WEBP rasmni tanlaydi.
2. API foydalanuvchi/kompaniya/filial huquqlarini tekshiradi va cheklangan hajmda o‘qiydi.
3. Rasm ochilib tekshiriladi, EXIF va boshqa metadata chiqarib tashlanib PNG ga aylantiriladi.
4. Tesseract matnni o‘qiydi; parser seller, date, document_number, total_amount, tax va aniqlay olgan items ni chiqaradi.
5. Foydalanuvchi natijani ko‘rib, summa, kategoriya, hisob va kontragentni to‘g‘rilaydi.
6. Review faqat muddati cheklangan `EXPENSE` taklifini yaratadi. Xarajat alohida **Tasdiqlash** dan keyin yoziladi.

OCR omborga avtomatik kirim yaratmaydi. Tovar xaridi uchun ombor kirimi alohida
bajariladi; bir xaridni yana oddiy xarajat sifatida kiritish foydani ikki marta
kamaytirishi mumkin. Hozirgi hujjat review oqimi operatsion xarajatlar uchun.
PDF, ko‘p sahifali/animatsiyali rasm va SVG qabul qilinmaydi; sahifalarni alohida
rasm sifatida yuklash mumkin. 1C/EHF/fiskal integratsiya hali yoqilmagan.

## API

| Endpoint | Body / natija |
|---|---|
| POST `/api/v1/documents?branch_id=…&client_upload_id=…` | Raw image bytes, rasmning haqiqiy Content-Type; 201 OCR natijasi |
| GET `/api/v1/documents` | Limit/after; o‘z hujjatlari ro‘yxati |
| GET `/api/v1/documents/{id}` | OCR maydonlari, items, o‘qish bahosi va action holati |
| GET `/api/v1/documents/{id}/file` | Auth talab qiladigan PNG attachment, no-store |
| POST `/api/v1/documents/{id}/review` | `version`, `client_action_id`, typed `expense`; hujjat va AI action preview |
| POST `/api/v1/ai/actions/{id}/confirm` | Alohida `confirmed: true` va preview `payload_hash` |

Bearer access token va `X-Company-ID` hamma endpointda talab qilinadi. Upload
multipart emas: bu parser xotirasiga cheksiz fayl tushishining oldini oladi.
Masalan frontend `fetch(url, {method: 'POST', headers: {..., 'Content-Type':
file.type}, body: file})` yuboradi. Yangi upload uchun UUID yaratiladi; tarmoq
uzilganda ayni UUID/filial/rasm bilan qayta yuboriladi.

Review misoli:

```json
{
  "version": 1,
  "client_action_id": "<new_uuid>",
  "expense": {
    "branch_id": "<document_branch_uuid>",
    "category_id": "<category_uuid>",
    "amount": "125000.00",
    "paid_amount": "125000.00",
    "payment_account_id": "<account_uuid>",
    "description": "Tekshirilgan ofis xarajati"
  }
}
```

Eski taklif o‘rniga yangi review yuborilsa avvalgisi bekor qilinadi. Eskirgan
`version` 409 beradi. Ayni client_action_id/body qayta yuborilganda ayni taklif
qaytadi. Bajarilgan hujjatga ikkinchi xarajat yaratilmaydi. Muddati tugagan yoki
hisob/kontragent o‘zgargan taklifni yangi UUID va joriy document version bilan
qayta ko‘rib chiqish kerak. Sana yozuv yaratilayotgan joriy sana; hujjatning OCR
sanasi alohida saqlanadi va avtomatik backdating qilinmaydi.

## Aniqlik chegaralari

`confidence` — Tesseract so‘z baholaridan olingan 0–1 qiymat, statistik
ehtimollik kafolati emas. `confidence_kind=WORD_SCORE_NOT_PROBABILITY`.
Seller birinchi satrdan taxmin qilinadi va bahosi 0.7 dan yuqori qo‘yilmaydi.
Bir nechta turli jami summa topilsa raqam tanlab olinmaydi: qiymat null va
`AMBIGUOUS_TOTAL_AMOUNT` qaytadi. Aniqlanmagan maydon null. Har doim
`requires_human_review=true`.

Items uchun `nom quantity x price = amount` ko‘rinishi qo‘llanadi. Noto‘g‘ri
arifmetika flag bilan ko‘rsatiladi; tizim sonni yashirincha tuzatmaydi. Murakkab
jadval yoki xira chek uchun qo‘lda tuzatish kerak. OCR natijasidagi matn SQL,
LLM buyrug‘i yoki moliyaviy rozilik sifatida bajarilmaydi.

## Maxfiylik, hajm va saqlash

Documents **FORCE RLS: company_id AND user_id** bilan himoyalangan. API qo‘shimcha
filial scope ni tekshiradi. OWNER ham boshqa foydalanuvchining shaxsiy yuklamasini
o‘qimaydi. Read: OWNER/DIRECTOR/ACCOUNTANT; upload/review: OWNER/ACCOUNTANT.
Source hash, extraction va metadata app DB roli uchun o‘zgarmas; update faqat
action_id/version ustunlariga. Source va normalizatsiyalangan rasm hashlariga
company unique constraint bor: metadata/trailing bytes almashtirib ayni rasmni
ikkinchi hujjat qilish rad etiladi. Boshqa foydalanuvchidagi dublikat faqat
umumiy `DOCUMENT_DUPLICATE` xatosini beradi, uning fayli yoki ID si ochilmaydi.

10 MiB kiruvchi fayl, 12 megapiksel, bitta frame, 16 MiB saqlangan PNG. Upload
20 soniya, Tesseract 25 soniya va 2 MiB output bilan cheklangan. Jarayonda bir
vaqtda 2 upload/OCR, har user/company uchun daqiqasiga default 5 so‘rov. Tesseract
shellsiz, maxfiy environment qiymatlarisiz chaqiriladi. OCR vaqtida DB transaction
ochiq turmaydi. OCR dan so‘ng ruxsatlar qayta tekshiriladi.

Development: `STORAGE_PROVIDER=filesystem`, private `document_data` Docker volume.
Production/staging: faqat S3 adapter, HTTPS, private bucket va scoped credentials.
Object kaliti backend yaratgan `company_uuid/document_uuid.png`; public yoki
presigned URL berilmaydi. S3 PutObject `AES256` server encryption so‘raydi.
Bucket public access ni bloklash operator vazifasi. IAM uchun faqat shu bucketda
GetObject/PutObject/DeleteObject kerak; bucket yaratish yoki boshqa bucketlarga
kirish talab qilinmaydi. S3 endpoint, bucket, region, access/secret key server env da.

PNG qayta kodlanadi; yuklangan faylning baytma-bayt asl nusxasi saqlanmaydi.
Saqlangan fayl yuklab olinganda SHA-256 tekshiriladi. DB yozish/audit muvaffaqiyatsiz
bo‘lsa object kompensatsion o‘chiriladi. Jarayon majburiy to‘xtatilsa orphan object
qolishi mumkin: backup/retention bilan birga DB da yo‘q objectlarni maintenance
vaqtida tekshirish kerak. Faol document keylarini umumiy vaqtga asoslangan lifecycle
bilan o‘chirib yubormang. DB va object storage backup birga rejalashtiriladi.

## Ishga tushirish va dalillar

Docker runtime/test images Tesseract, eng/rus/uzb til paketlari va DejaVu fontini
o‘rnatadi. Local backend uchun shu OS paketlari ham kerak. S3 provayderi botocore
Stubber bilan kontrakt testidan o‘tadi; real tashqi S3 bucket/credentials berilmagan.
Tesseract esa haqiqiy process bilan sinov rasmida ishlatiladi.

`python scripts/verify.py` to‘liq PostgreSQL/Redis gate ni bajaradi, migration
round-trip/check, RLS, dublikat, ko‘rib chiqish/tasdiqlash, xato qaytishi va jonli
Uvicorn → Tesseract → xarajat oqimini tekshiradi. Yakuniy CI dalillari
`phase-8-verification.json` ga yoziladi.

Texnik manbalar: [Tesseract CLI/TSV](https://tesseract-ocr.github.io/tessdoc/Command-Line-Usage.html),
[S3 PutObject](https://docs.aws.amazon.com/boto3/latest/reference/services/s3/client/put_object.html).
