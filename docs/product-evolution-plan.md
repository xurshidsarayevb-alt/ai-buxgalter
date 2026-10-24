# Mavjud ilovani saqlab rivojlantirish

Sana: 2026-10-24, Toshkent.
Tayanch: 0.16.0+16, tekshirilgan manba `01be7b039d4c4868f7909070ae169522c79b6a9d`.

## Maqsad va foydalanish tamoyili

Foydalanuvchining talabi: korxonadagi vazifalarni bir ilovada bajarish,
ishlashni sodda va hamma uchun tushunarli qilish, mavjud ilovani saqlab
rivojlantirish. Har bir korxona foydalanadigan modullar uning ishiga qarab
tanlanadi; barcha maxsus jarayonlar bir vaqtda hamma uchun majburiy emas.

Tanish ekranlar va mavjud ish ketma-ketligi saqlanadi. Qo‘shimcha imkoniyat
shu jarayonga ulanadi. Oddiy kundalik amal uchun kerakli maydonlar oldin,
batafsil hisob va tekshirish ma’lumotlari kerak bo‘lganda ko‘rinadi.
Avval kiritilgan mahsulot, tomon va hujjat ma’lumotidan qayta foydalaniladi.
Tasdiqlashdan oldin odam nima saqlanishi va hisobga qanday ta’sir qilishini
tushunishi kerak. Hisobotdagi raqamdan manba hujjatga qaytish mumkin bo‘lsin.

Bu hujjat rivojlantirish tartibini belgilaydi. Undagi kelgusi imkoniyatlar
joriy versiyaga qo‘shilgan funksiya sifatida talqin qilinmaydi.

## Joriy holat

Quyidagi holat repozitoriy, mobil ekranlar va 0.16 hisob tekshiruvi qaydiga tayangan.
Barcha bo‘limlar haqiqiy korxonada ishlatib tekshirilgani da’vo qilinmaydi.

| Yo‘nalish | 0.16dagi holat | Keyingi rivojlantirish doirasi |
|---|---|---|
| Savdo, xarid va ombor | Mahalliy savdo/ombor, kirim chegirmasi va shu hujjatdagi xarajat taqsimoti, QQS/tannarx/yalpi foyda izohi mavjud | Buyurtma, yetkazish, qaytarish va hujjatlar orasidagi bog‘lanishlarni to‘liq jarayonga birlashtirish |
| Pul, xarajat va qarz | Mahalliy pul, to‘lov, xarajat va qarz mavjud; tarixiy qarz hamda asl valyuta miqdori tekshiriladi | Muddati kelgan ishlarni topish, solishtirish va kerakli hujjatga o‘tishni soddalashtirish |
| Hisob va hisobot | BHMS jurnal, analitika, hisobotlar; yil yopish tekshiruvlari va yangi AOSning 9820 tasnifi tuzatilgan | Kundalik amalni tushuntirish, hisobot va hujjat orasida qulay o‘tish, korxona ehtiyojiga mos qo‘shimcha hisob jarayonlari |
| Tahrirlash, tarix va fayllar | O‘z operatsiya turi, kartochka/hujjat tahriri, faoliyat tarixi, PDF/Word/Excel va v3 zaxira mavjud | Takroriy hujjatlar, qidiruv va foydalanuvchiga tushunarli tekshirishlarni yaxshilash |
| Xodimlar va ish haqi | Ish haqi yo‘nalishlari uchun andozalar bor; to‘liq HR/payroll hisoblash jarayoni amalga oshirilmagan | Xodim kartochkasi, qabul/ta’til/bo‘shatish, tabel, tekshirilgan ish haqi va bog‘liq hujjatlar |
| Ishlab chiqarish | To‘liq ishlab chiqarish buyurtmasi va tannarx jarayoni amalga oshirilmagan | Retseptura, material sarfi, ishlab chiqarish topshirig‘i, tayyor mahsulot va tannarx |
| Asosiy vositalar va shartnomalar | To‘liq boshqaruv jarayoni bu bosqichda tasdiqlanmagan; mavjud hisob yordamchilari bilan alohida ko‘riladi | Kartochkalar, hujjat muddatlari, harakatlar va hisobga bog‘lanishni mavjud funksiyalar bilan solishtirib to‘ldirish |
| Bank, EHF, soliq, 1C va mehnat tizimlari | Haqiqiy tashqi ulanishlar va avtomatik topshirish yakunlanmagan | Rasmiy API/format, kirish huquqi, takroriy yuborishdan himoya va natijani tekshirish asosida ulash |
| AI/OCR va ko‘p foydalanuvchi | Veb/backend qismlari bor; mahalliy mobil rejim bilan bir xil tayyorlik darajasi emas | Amaldagi infratuzilma va tekshirilgan xizmat bilan alohida ulash, foydalanuvchi tasdig‘i va ruxsatlarni saqlash |
| Tarqatish | 0.16 debug APK saqlangan; 97 ta sinov, mustaqil hisob va Android CI o‘tgan | Haqiqiy qurilma sinovi, barqaror imzolash, yangilash/tiklash hamda zarur server xizmatlarini ishga tushirish |

## Rivojlantirish ketma-ketligi

Barcha quyidagi bandlar **rejalashtirilgan**. O‘zgarishlar tugallangan
jarayon va tekshiruv dalili bo‘lgandan keyin bajarildi deb belgilanadi.

### 1. Kundalik ishlarni yengillashtirish

- Takroriy savdo, xarid va xarajat uchun asl hujjatdan yangi nusxa yoki
  andoza yaratish. Sana/raqam, tarixiy narx va qarz havolalari alohida
  tekshirilsin; nusxa avtomatik tasdiqlanmasin.
- Mavjud mahsulot, tomon va hujjatni tez topish, tegishli forma ichidan
  yetishmagan ma’lumotnomani yaratish imkoniyatlarini izchil qilish.
- Muddati kelgan qarz, tugallanmagan hujjat va tekshirish kerak bo‘lgan
  amaldan uning manbasiga o‘tish. Eski sanadan qoldiq emas, tegishli sanadagi
  haqiqiy hisob ma’lumoti ko‘rsatilsin.
- Tasdiqlash va xato xabarida sabab hamda keyingi foydali qadamni oddiy
  tilda tushuntirish.

Qabul mezoni: odam mavjud ekranlar orqali ishni yakunlay oladi, qayta
kiritish kamayadi, asl hujjat va hisob qoldiqlari xatoli o‘zgarmaydi.

### 2. Savdo, xarid va xizmat hujjatlarini bog‘lash

Buyurtma → kirim/yetkazish → hisob-kitob/to‘lov → qaytarish yoki yopish.
Har bosqich alohida holatga ega bo‘ladi; hisobga o‘tkazish va oddiy buyurtma
yaratish farqlanadi. Mavjud ombor va pul amallari shu jarayonda qayta
ishlatiladi. Bir hujjat ikki marta qoldiqni o‘zgartirmasligi shart.

Qabul mezoni: hujjatdan uning bog‘langan hujjati, qarzi va to‘loviga o‘tish;
qisman bajarish va bekor qilishni nazorat qilish; hisobot bilan moslik.

### 3. Xodimlar va rahbarning kundalik vazifalari

Xodim kartochkasi, ishga qabul, ta’til, ish vaqti, ish haqi, bajaruvchi va
muddatli topshiriqlar. Ish haqi hisoblash uchun amaldagi qoidalar va amal
qilish sanalari alohida o‘rganiladi. Oddiy topshiriq moliyaviy provodka
yaratishi faqat shu biznes jarayon talab qilganda mumkin.

Qabul mezoni: xodim bo‘yicha hujjatlar va tasdiqlar ko‘rinadi; hisoblash
asoslari tushunarli; ruxsat, tarix, hisobot va tiklash tekshirilgan.

### 4. Korxona faoliyatiga mos maxsus jarayonlar

Ishlab chiqarish uchun retseptura, buyurtma, xomashyo sarfi, tayyor mahsulot
va tannarx. Asosiy vositalar va shartnomalar bo‘yicha mavjud imkoniyatlar
avval inventarizatsiya qilinib, yetishmagan to‘liq ish jarayoni qo‘shiladi.
Transport yoki boshqa soha vazifalari korxona ehtiyojiga qarab kengaytiriladi.

Qabul mezoni: miqdor va qiymat harakati asos hujjatdan hisobotgacha kuzatiladi;
sarflar qayta sanalmaydi; yopilgan davr va bog‘langan hujjatlar himoyalangan.

### 5. Tashqi xizmatlar va jamoaviy ish

Bank/EHF/soliq/1C/mehnat tizimlari amaldagi rasmiy integratsiya imkoniyatlari
tekshirilgach ulanadi. Ulanishsiz mavjud mahalliy ish davom etadi.
Jamoaviy ishda backenddagi kompaniya/filial va ruxsat mexanizmlari haqiqiy
xizmat bilan tekshiriladi. Tashqi yuborishning holati, javobi, xatosi va
qayta urinish nazorati bo‘ladi. AI/OCR taklifi foydalanuvchi tekshiruvidan
keyin hisobga o‘tkaziladi.

Qabul mezoni: haqiqiy test muhiti yoki xizmat bilan boshidan oxirigacha
tasdiqlangan natija; takroriy yuborish, ruxsat va uzilishdan tiklanish
tekshirilgan. Ulanmagan xizmat uchun ishlayapti degan belgi qo‘yilmaydi.

## Har bir funksiyani yakunlash mezoni

1. Oddiy odam bajaradigan amaliy vazifa va uning yakuniy natijasi aniq.
2. Mavjud imkoniyatlar va tanish foydalanish oqimi saqlangan.
3. Kiritish, tekshirish, tasdiqlash va xatodan chiqish ishlaydi.
4. Moliyaviy ta’sir bo‘lsa jurnal, ombor, pul va qarz hisobotlari mos.
5. Saqlangan o‘zgarish, manba hujjat va tegishli tarixga o‘tish ishlaydi.
6. Yangi ma’lumot zaxiralanadi va tiklanganda bir xil natija beradi.
7. Zarur avtomatik va qurilma tekshiruvlari alohida qayd etilgan.
8. Natija va cheklovlar o‘zbekcha tushuntirilgan, reja bajarilgan ishga
   aralashtirilmagan.

0.16 hisob tekshiruvida 97 ta sinov va Android yig‘ilishi o‘tdi. Bu natija
rejalashtirilgan to‘liq HR, ishlab chiqarish yoki tashqi integratsiyalar
tayyorligini bildirmaydi. Haqiqiy Android qurilmada o‘rnatish hali
tekshirilmagan; mavjud ilova va zaxira saqlanishi kerak.

## Tayanch hujjatlar

- [0.16 hisob tekshiruvi va foydalanish](accounting-audit-016.md)
- [0.16 sinov va APK dalili](accounting-audit-016-verification.json)

- [0.15dagi 1C qo‘llanmasi tahlili](manual-history-editing-analysis.md)
- [0.15 foydalanish qo‘llanmasi](manual-history-editing-handoff.md)
- [0.15 sinov va APK dalili](manual-history-editing-verification.json)
- [Serverni ishga tushirishdagi amaldagi ishlar](phase-12-deployment.md)
