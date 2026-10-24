# BHMS 0.15: o‘z operatsiya turi, tahrirlash va tarix

0.15.0+15, Android 7+. Ilova nomi **AI Buxgalter BHMS 0.15**,
paket `uz.aibuxgalter.ai_buxgalter.nas15`. Login va server kerak emas.
Eski ilovani o‘chirmang: 0.14da portativ `.aib` yoki JSON zaxira saqlab,
0.15da **Milliy hisob va hisobotlar → Zaxira va tiklash** orqali tiklang.
Yangi v3 zaxira turlar va to‘liq tahrir tarixini ham saqlaydi. v1/v2 JSON
va eski portativ .aib nusxalarni o‘qish saqlangan. 0.15 v3 fayli eski
0.14 ilovaga mo‘ljallanmagan. Qurilma kalitiga bog‘langan ichki nusxa
boshqa paketga ko‘chmaydi; portativ parolli fayl yoki JSON kerak.

## Operatsiya turini o‘zingiz yaratish

**Milliy hisob va hisobotlar → Operatsiya turlari → Yangi operatsiya turi**.
Nom, odatiy mazmun va asosiy amalni tanlab **Turni saqlash**ni bosing.
Masalan, asosiy amal “Xarajat”, nomi “Transport xizmatlari”, mazmuni
“Shartnoma asosidagi tashish” bo‘lishi mumkin. Qo‘lda provodka uchun
asosiy amal “Qo‘lda provodka” tanlanadi.

Ombor, savdo, pul yoki qo‘lda provodka formasida **Operatsiya turi
(ixtiyoriy)**dan o‘z turingizni tanlang. Shu joydagi **Operatsiya turi
qo‘shish / tahrirlash** orqali ham yaratish mumkin. Bo‘sh mazmun maydoni
turning izohi bilan to‘ladi; o‘zingiz yozgan mazmun almashtirilmaydi.
Tur nomini keyin tahrirlash eski hujjatdagi saqlangan nomni o‘zgartirmaydi.
“Standart nom” tanlansa avvalgi standart operatsiya ishlaydi. Ishlatilgan
turning asosiy hisoblash mexanizmi almashtirilmaydi; boshqa tur yarating.

Tur nomi o‘zgaruvchan, buxgalteriya mexanizmi tekshirilgan: yangi nom
balans/QQS/ombor tekshiruvlarini chetlab o‘tmaydi. Bu dasturlash yoki
avtomatik yangi hisoblash algoritmi yaratish oynasi emas.

## Ma’lumotnomani tahrirlash

**Bosh sahifa → Ma’lumotnomalar → Mavjud yozuvlarni ochish va tahrirlash**.
Ro‘yxatdan kerakli mahsulot, mijoz, yetkazib beruvchi, filial, ombor,
pul hisobi yoki xarajat turini tanlang. Qiymatlarni o‘zgartirib
**O‘zgarishlarni saqlash**ni bosing. Narx va aloqa ma’lumotlari tahrirlanadi;
hisobdagi qoldiq qo‘lda almashtirilmaydi. Har tahrir oldingi/yangi
qiymatlari bilan tarixda qoladi. Eskirgan oynadan saqlash bloklanadi;
yozuvni qayta ochish kerak.

Ishlatilgan mahsulotning birligi/ombor hisobi yoki pul hisobining
valyutasi/GL ma’nosini almashtirish uchun yangi kartochka yarating.
Faollik belgisini o‘chirish kartochkani tarixdan yoki eski hujjatdan
olib tashlamaydi.

## Tasdiqlangan hujjatni tahrirlash

**Tarix** yoki **Jurnal va bosh kitob → Hujjat va tahrir tarixini ochish**.
Oddiy hujjatda **Hujjatni tahrirlash**ni tanlang. Qiymatlarni kiriting,
provodkani ko‘rib tasdiqlang va tahrirlash sababini yozing.

Asl hujjat o‘zgarmas qoladi. Teskari yozuv va yangi hujjat bir tranzaksiyada
yaratiladi; xato bo‘lsa jurnal, kassa, ombor, qarz va tarixda qisman
almashtirish qolmaydi. “Tuzatilgan hujjat” va “Tahrirdan oldingi hujjat”
havolalari ikkala tomonga ishlaydi. Bir hujjatni ikki marta bir xil eski
nusxadan tahrirlashga yo‘l qo‘yilmaydi.

Qo‘lda provodkadagi ixtiyoriy to‘lov muddatini tozalash yangi hujjatda
muddatni olib tashlaydi. Eski hujjatning oldingi muddati tarixda qoladi.

Yopilgan davr, keyingi bog‘langan ombor harakati, yetishmagan kassa,
o‘tgan bosqichdagi qarz to‘lovlari kabi holatlar tahrirni bloklashi mumkin.
Boshlang‘ich qoldiq, oy/yil yopish va maxsus soliq hujjatlari umumiy
oddiy tahrir bilan almashtirilmaydi; ularning mavjud maxsus jarayonlari
saqlangan. Hisob siyosati orqaga qarab qayta yozilmaydi.

Sotuvda **Birlik sotuv narxi** aniq saqlanadi. Eski 0.14 sotuvda birlik
narxi alohida saqlanmagan bo‘lsa, asl hujjat bilan narxlarni solishtirib,
maxsus belgi bilan tasdiqlang. Katalog narxining keyingi o‘zgarishi yangi
saqlangan hujjatning eski birlik narxini almashtirmaydi.

## Faoliyat tarixi

Pastki menyudagi **Tarix** yoki milliy hisobdagi **Faoliyat tarixi**.
Qidiruv orqali nom, hujjat raqami yoki ko‘rsatilgan sanani toping.
“Tarix bo‘limi” va “Harakat” filtrlari mavjud. Qatorni bosish aniq
kartochka yoki hujjatni ochadi. “Kartochka tarixi” / “Ushbu hujjat tarixi”
qismida oldingi va saqlangan qiymatlarni yoyib ko‘ring.

Yaratish, tahrirlash, provodka, teskari yozuv, siyosat, davr yopish,
balansdan tashqari, qo‘lda zaxira, eksport va tiklash hodisalari saqlanadi.
Eski jurnal va qoralamalar manba sifatida ochiladi; mavjud bo‘lmagan eski
tahrirlar o‘ylab topilmaydi. Tarix bazada qoladi va v3 zaxirada tiklanadi.
Parol, token va qurilma kaliti tarixga yozilmaydi. Eksport hodisasi fayl
haqidagi ma’lumotni ko‘rsatadi; telefon provayderidagi faylni qayta ochish
shu tarix orqali va’da qilinmaydi. Tarix har bir tugma/klaviatura bosilishini
kuzatadigan xizmat emas; hisobdagi saqlangan amallarni ko‘rsatadi.

[Qo‘llanma tahlili](manual-history-editing-analysis.md),
[manba indeksi](manual-history-editing-sources.json),
[sinov va yig‘ish dalili](manual-history-editing-verification.json).

APK debug/sinov yig‘ilma. Jismoniy Android qurilmada o‘rnatish va fayl
provayderi ushbu muhitda sinovdan o‘tkazilmagan.
