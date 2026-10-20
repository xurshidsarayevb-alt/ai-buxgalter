# BHMS 0.13: eksport, provodka izohi va tiklash

Android uchun mahalliy, login va server talab qilmaydigan hisob rejimi.
Versiya 0.13.0+13; Android 7+; sinov APK nomi **AI Buxgalter BHMS**.
Android ilova ma’lumotida versiya **0.13.0** ekanini tekshiring.
Paket `uz.aibuxgalter.ai_buxgalter.nas13` eski ilova yoniga o‘rnatiladi.
Eski ilovani o‘chirmang: uning ichidagi ma’lumotlar avtomatik ko‘chmaydi.
0.12 ilovada JSON zaxira saqlab, 0.13 ilovada shu faylni tiklang.

## Adabiyotlar asosida kiritilgan o‘zgarishlar

[10 ta yangi manba tahlili](literature-exports-backup-analysis.md) va
[asl fayllar xeshlari](literature-20261021-sources.json) alohida qayd etilgan.
Banklar uchun 5 xonali hisoblar korxonaning 21-son BHMS hisoblariga
aralashtirilmaydi. Kitoblardagi tarixiy stavka va shakllar amaldagi qoida
sifatida avtomatik olinmaydi. 3593 hisob rejasi va 3567 hisobot asosi saqlangan.

Provodka ko‘rinishida hisob nomi, turi, normal tomoni, debet/kreditning
ta’siri va jami D=K ko‘rsatiladi. 1 D / ko‘p K, ko‘p D / 1 K va ikki tomoni
ham ko‘p satrli yozuvlar farqlanadi. Oxirgi holatda hujjatda bo‘lmagan
debet/kredit juftliklari taxmin qilinmaydi. Material xarajatini taqsimlash,
ish haqini xarajat markazlari bo‘yicha hisoblash, ushlanmalar, asosiy qarz
va oldin hisoblangan foizni to‘lash uchun murakkab shablonlar qo‘shilgan.
Shablonni ishlatishdan oldin hisoblar, summalar va hujjatni tekshiring.
Bu to‘liq avtomatik payroll yoki ishlab chiqarish moduli emas.

Pul oqimi barg qatorlarida yalpi kirim va chiqim alohida saqlanadi.
Teskari yozuv asl ustunni bekor qiladi. Jami qatorlar sof oqimni ko‘rsatadi.

## PDF, Word va Excel olish

1. **Milliy hisob va hisobotlar**ni oching. Hisobotlarda davrni belgilang,
   **Hisobotlarni hisoblash**ni bosing.
2. Umumiy to‘plam yoki kerakli shakl yonidagi **Yuklab olish · PDF / Word /
   Excel**ni tanlang. Jurnal, bosh kitob va operatsion ma’lumotlarda ham
   shu menyu mavjud.
3. PDF, Word (.docx) yoki Excel (.xlsx)ni tanlab, Android tizim oynasida
   saqlanadigan joyni belgilang. Bekor qilish fayl saqlandi deb ko‘rsatilmaydi.

Bular haqiqiy fayl formatlari. Word tahrirlanadi; Excel alohida varaqlar
va sonli kataklar bilan yaratiladi. Boshlang‘ich nol kodlar matn sifatida,
15 xonadan katta aniq qiymatlar aniqlik yo‘qolmasligi uchun matn sifatida
saqlanadi. Foydalanuvchi matni Excel formulasi sifatida bajarilmaydi.
Davr, tashkilot, birlik, qoralama belgisi, nazorat farqlari va yetishmayotgan
izohlar ham eksport qilinadi. Oldingi davr yo‘qligi `—`, cheklangan ustun `x`.

PDF/Word/Excel hisobot nusxasi bo‘lib, to‘liq ma’lumotni tiklash fayli emas.
Hisobotlar tekshirish uchun loyiha; deklaratsiya avtomatik topshirilmaydi.

## Ma’lumotlarni zaxiralash

**Milliy hisob va hisobotlar → Zaxira va tiklash**ni oching.

- **Parolli zaxirani faylga saqlash** — kamida 8 belgili parolni ikki marta
  kiriting, `.aib` faylni alohida jildga saqlang. Shu fayl va parol bilan
  boshqa qurilmada ham tiklash mumkin. Parolni xavfsiz joyda saqlang.
- **Avtomatik nusxalar** — o‘zgarishlardan keyin qurilmada 14 ta shifrlangan
  nusxa saqlanadi. Yangi nusxa yozilib qayta o‘qib tekshirilgach eski nusxa
  aylanish tartibida o‘chiriladi. **Hozir avtomatik nusxa yaratish** ham bor.
- **Tashqi jildga kunlik zaxira** — tizim oynasida jild va zaxira parolini
  tanlang. Ilova ishlayotgan paytda kuniga bir marta parolli fayl yoziladi.
  Ilova yopiq paytdagi fon xizmati mavjud emas. Tashqi fayllar avtomatik
  o‘chirilmaydi. Joy yetishmasligi yoki ruxsat xatosi ekranda ko‘rsatiladi.
- **JSON va oldingi ish joyi** — zarur bo‘lsa parolsiz JSON eksporti mavjud;
  moliyaviy ma’lumotlar unda ochiq matn bo‘ladi.

Ilova xotirasi tozalansa yoki ilova o‘chirilsa ichki baza, qurilma kaliti va
ichki nusxalar yo‘qolishi mumkin. Bunday vaziyat uchun **oldin tashqi jildga
saqlangan `.aib` va uning paroli**, yoki parolsiz JSON kerak. Android
zaxirasi bu fayllarni almashtirmaydi. Saqlangan tashqi nusxani vaqti-vaqti
bilan boshqa joyga ham ko‘chiring.

To‘liq nusxa jurnal, siyosatlar, mahsulot/pul hisoblari, operatsiya tarixi,
eski qoralamalar, balansdan tashqari yozuvlar va yopilgan davrlarni saqlaydi.
Qoldiqlar tiklashda jurnal asosida qayta hisoblanadi.

## Zaxiradan tiklash

1. **Zaxira faylidan tiklash**ni bosing va `.aib` yoki JSONni tanlang.
   Baza ochilmasa ham boshlang‘ich ekranda shu tugma mavjud.
2. Parolli fayl uchun parolni kiriting. Chegara: fayl 64 MiB, ochilgan
   snapshot 48 MiB. Eski 0.12 v1 JSON ham qo‘llab-quvvatlanadi.
3. Fayl tuzilishi, versiya, hisob kodlari, jurnal zanjiri, davrlar va qayta
   hisoblangan qoldiqlar **yangi shifrlangan bazada** tekshiriladi.
4. Ko‘rsatilgan tashkilot, sana, jurnal soni, mahsulotlar va qoldiqlarni
   tekshiring. **Yangi ish joyiga tiklash**ni bosing yoki **Bekor**ni tanlang.
5. Tiklangandan keyin zarur bo‘lsa **JSON va oldingi ish joyi → Oldingi ish
   joyiga qaytish** orqali oldingi bazaga qayting. Ish joylari birlashtirilmaydi.

Noto‘g‘ri parol, buzilgan jurnal yoki bekor qilish joriy bazani almashtirmaydi.
Faol baza ko‘rsatkichi faqat tekshirilgan tiklash tasdiqlangach almashadi;
oldingi baza alohida saqlanadi. Qurilmaga bog‘langan ichki nusxalar boshqa
qurilmaga ko‘chirish uchun emas; ko‘chirishda parolli tashqi fayldan foydalaning.

## Tekshirish va tarqatish

[Dalillar](exports-backup-verification.json): 47 avtomatik test, statik tahlil,
format, mustaqil hisob ssenariysi, haqiqiy hujjatlarni qayta ochish/ko‘rish
va CI Android yig‘ish natijalari. Android fayl tanlash/saqlash, ko‘p oqimli
Kotlin va platforma integratsiyasi CI da kompilyatsiya qilinadi; haqiqiy
telefonda o‘rnatish va SAF tanlash alohida qurilma tekshiruvini talab qiladi.
APK sinov/debug imzosi bilan; production tarqatish uchun doimiy shaxsiy
imzolash kaliti kerak. Backend/veb va mavjud server rejimi bu ishda o‘zgarmadi.
