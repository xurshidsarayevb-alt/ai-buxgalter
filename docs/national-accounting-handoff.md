# AI Buxgalter BHMS 0.12.0 — foydalanish va topshirish

2026-10-20. Ushbu versiya Android ilovasining hisobsiz mahalliy rejimiga BHMS
bo‘yicha jurnal va hisobot yadrosini qo‘shadi. Manbalar dasturlashdan oldin
[tahlil qilingan](national-accounting-analysis.md); asl fayllar xeshlari
[manba ro‘yxatida](national-accounting-sources.json).

## APKni olish

[APKni yuklab olish sahifasi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-e8c96e674b5c8d99f5c8). **Assets** bo‘limidan `AI-Buxgalter-BHMS-0.12.0-test.apk`ni tanlang. Bu private loyihadagi tayyor sinov nusxasi; GitHubda loyiha egasi yoki hamkor hisobidan ochiladi.

## Boshlash

1. Android 7 yoki yangi tizimga test APKni o‘rnating. Ilova nomi
   **AI Buxgalter BHMS**, versiya **0.12.0+12**,
   paket `uz.aibuxgalter.ai_buxgalter.nas`.
   U avvalgi ilova yoniga alohida o‘rnatiladi; eski qurilma ma’lumotlari
   avtomatik ko‘chirilmaydi. Eski ilovani o‘chirish talab qilinmaydi.
2. Login, parol va server manzilisiz ish maydoni ochiladi.
   **Milliy hisob va hisobotlar → Hisob siyosati**ni oching.
3. Tashkilot rekvizitlari, amal sanasi, soliq rejimi, QQS holati, tegishli
   stavkalar va tasdiqlovchi shaxsni asos hujjatiga muvofiq kiriting.
   Soliq rejimini dastur korxona nomidan o‘zi tanlamaydi.
4. Kassa/bank, ombor, mahsulot va kontragentlarni yarating.
   Boshlang‘ich qoldiq uchun sana, hujjat va qarshi hisobvaraqni tanlang.
   Kredit hisobvarag‘i avtomatik ravishda 8330 deb olinmaydi.
5. Operatsiya formasini to‘ldiring, provodka ko‘rinishini tekshiring va
   tasdiqlang. Tasdiqlangan mahalliy hujjat jurnal va pul/ombor/qarz
   qoldiqlariga bitta tranzaksiyada yoziladi.
6. **Hisobotlar va aylanma-saldo**da davrni tanlang. Nazorat farqlari va
   yetishmayotgan izohlarni ko‘rib chiqing. JSON/CSV faylni Androidning
   tizim fayl oynasi orqali saqlash mumkin.

Eski navbatdagi PENDING hujjatlar o‘z-o‘zidan jurnalga o‘tmaydi.
Ular alohida ko‘rib chiqiladi; eski qoralamani qayta kiritishda takror yozuv
yaratmaslik uchun hujjatlarni solishtiring.

## Amalga oshirilgan hisob

| Bo‘lim | Natija |
|---|---|
| Hisobvaraqlar | 21-son BHMSning versiyalangan katalogi: 338 kod, 74 guruh, 264 yozuv hisobi, jumladan 16 balansdan tashqari hisob. Guruhga provodka berilmaydi. |
| Jurnal | Aniq o‘nlik summalar, hujjat/sana/raqam/analitika, debet=kredit tekshiruvi, idempotency va o‘zgarmas tarix. |
| Tovar | AVECO bo‘yicha kirim/chiqim, savdo tannarxi, inventarizatsiya, sof realizatsiya qiymatigacha kamaytirish va tannarx bilan cheklangan tiklash. |
| Pul va hisob-kitob | Kassa/bank, ichki o‘tkazma, qarzga yoki qisman to‘langan savdo/xarid, xarajat, debitor/kreditorni so‘ndirish. |
| QQS | Oddiy/nol/ozod/QQSsiz holatlar, hujjat bilan tasdiqlangan chegirma, EHFdagi kichik yaxlitlash tafovuti, QQS hisobga olish va to‘lov. |
| Foyda va aylanma solig‘i | Foydalanuvchi tekshirgan baza va siyosat asosida hisoblash; jamlanma davrda oldingi hisoblashdan farq, avans, ortiqcha to‘lov va hisobga olish alohida. |
| Registr va shakllar | Bosh kitob, aylanma-saldo, balans, moliyaviy natija, xususiy kapital, pul oqimi va valyuta izohi. |
| Davr va tuzatish | Sababli teskari yozuv, bog‘langan keyingi operatsiyalar nazorati, 9xxx → 9910 → 8710 orqali yilni yopish va yopilgan davrni bloklash. |
| Boshqa hisoblar | Ish haqi, ushlab qolish, amortizatsiya, ishlab chiqarish va kapital uchun tekshiriladigan qo‘lda ko‘p satrli provodka/shablonlar. |

Pul 2, miqdor 6, birlik tannarxi 8 kasr aniqligida yuritiladi. Nol qiymatli
tovarning fizik harakati alohida miqdor hodisasi bilan saqlanadi; soxta nol
debet/kredit yaratilmaydi. Balansdan tashqari hisoblar asosiy balansdan alohida.

Hisob siyosati sanadan amal qiladi; yangi siyosat eski tasdiqlangan hujjatlarni
qayta hisoblamaydi. Tasdiqlangan yozuv o‘chirilmaydi yoki joyida tahrirlanmaydi.
Soliq teskari yozuvlari to‘langan summalar va 4410/6410 qoldiqlarini ham tekshiradi.

## Hisobot talqini

Amaldagi 3567-son nizomning BHMS shakllari qo‘llanadi: balans 86 qator,
moliyaviy natija 26 qator, kapital 19 qator, pul oqimi 25 qator va valyuta
izohi 12 qator. Moliyaviy natijada oldingi/joriy davrning daromad va xarajat
ustunlari alohida. Eski 080 qatori olib tashlangan. Mavjud bo‘lmagan oldingi
davr nol deb taxmin qilinmaydi. Ichki kassa/bank o‘tkazmalari pul oqimini
sun’iy ko‘paytirmaydi; yil yopish provodkalari operatsion foydani buzmaydi.

Jurnal tengligi, aktiv=majburiyat+kapital, pul, valyuta, kapital va omborning
2910 bilan muvofiqligi nazorat qilinadi. Shakllar **tekshirish uchun loyiha**.
Aksiyalar soni, muddati o‘tgan qarzlar sababi va boshqa izohlar pul summasidan
o‘ylab topilmaydi; yetishmagan ma’lumot ko‘rsatiladi. Yakuniy topshirishdan oldin
korxonaning buxgalteri hujjatlar, soliq bazalari va izohlarni tekshirishi kerak.

## Nusxa va tiklash

Mahalliy hisob qurilmada shifrlangan bazada saqlanadi. JSON nusxa jurnal,
siyosatlar, kataloglar, balansdan tashqari yozuvlar, davrlar va qoralamalarni
qamraydi. Import faqat bo‘sh ish maydoniga, xesh/zanjir/katalog tekshiruvi bilan,
atomar amalga oshiriladi. Android fayl almashinuvida 8 MiB chegarasi bor.
Qurilma xotirasini tozalash yoki ilovani o‘chirishdan oldin nusxani eksport qiling.
Ushbu mahalliy jurnalning avtomatik bulut nusxasi yoki server bilan sinxronlashuvi yo‘q.

## Tekshiruv dalili va cheklovlar

Tasdiqlangan dastur kodi: `423cf26c01fb958bb6eb4f05761569747f825dbf`.
[CI 39406510544](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/39406510544):
format va statik tahlil, **36 ta sinov**, alohida kutilgan summali buxgalteriya
ssenariysi va Android debug APK yig‘ilishi muvaffaqiyatli.
APK xeshi va aniq dalillar [tekshiruv qaydida](national-accounting-verification.json).
Yakuniy hujjatlar dastur kodini o‘zgartirmaydi.

APK manifesti, ZIP yaxlitligi, activity klassi va ichki BHMS katalogi tekshirilgan.
Haqiqiy telefonga o‘rnatib sinash bu tekshiruvda bajarilmagan.
Widget rasmlari test shrifti bilan olingan; ular matn dizayni yoki real qurilma
ko‘rinishi tasdig‘i emas. Bu debug/test APK; production imzolash kaliti yo‘q.

BHMS yadrosi hozir **Androidning mahalliy rejimida**. Mavjud backend/veb va
autentifikatsiyalangan mobil sinxronlash shu jurnalning server nusxasi emas.
To‘liq avtomatik payroll, asosiy vosita kartotekasi/amortizatsiya, ishlab chiqarish
tannarxini taqsimlash, bank/EHF/fiskal integratsiya, barcha maxsus soliq rejimlari,
bank/sug‘urta/budjet hisobi yoki MHXS tatbiqi tayyor deb hisoblanmaydi.
Soliq deklaratsiyalari davlat organiga avtomatik yuborilmaydi.
Normativ katalog 2025–2026 davrini qamraydi; keyingi o‘zgarishlar alohida tekshiriladi.
