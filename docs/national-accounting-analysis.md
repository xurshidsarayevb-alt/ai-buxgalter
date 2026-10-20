# Milliy standartlar asosida qayta ishlash: manbalar va qarorlar

Tahlil sanasi: 2026-10-20. Dastur kodi o‘zgartirilishidan oldin tayyorlandi.
Maqsad: oddiy xo‘jalik yurituvchi tashkilotning BHMS bo‘yicha hisobini yuritish;
bank, sug‘urta, budjet tashkiloti, konsolidatsiya yoki MHXS rejimini avtomatik qo‘llash emas.

## 1. Kelgan materiallar va tekshirish usuli

To‘qqizta asl faylning SHA-256 xeshlari `national-accounting-sources.json`da.
Barcha PDF sahifalaridan matn olindi; sahifa va mavzu indeksi tuzildi.
DOCXdagi barcha jadvallar, hisobvaraqlar va debet/kredit ustunlari ajratildi.
XLSdagi barcha varaqlar, to‘ldirilgan kataklar, birlashgan kataklar va BIFF
formula yozuvlari tekshirildi. Kitoblarni faqat nomiga qarab amaldagi qonun deb qabul qilish mumkin emas.

| Manba | Hajm | Hisob dasturi uchun o‘rganilgan mazmun |
|---|---:|---|
| 3000 ta buxgalteriya o‘tkazmasi | 89 jadval, 3676 jadval qatori, 1262 matn paragrafi | 1-jadvaldagi reja; 2–89-jadvallardagi aktiv, material, ishlab chiqarish, hisob-kitob, pul, majburiyat, kapital, daromad/xarajat va balansdan tashqari yozuvlar |
| G‘ulomova, 2013 | 145 PDF sahifa | Ikkiyoqlama yozuv, balans va registrlar; pul, ish haqi, zaxira, asosiy vosita, nomoddiy aktiv, ishlab chiqarish, davr xarajatlari, savdo, kapital, moliyaviy natija va soliqlar |
| Jo‘rayev, Soliq ma’murchiligi | 274 PDF sahifa | Soliq to‘lovchi/obyektni hisobga olish, shaxsiy hisob va soliq majburiyati, hisobot, nazorat, tekshiruv, qarzdorlik va dalillar |
| Jo‘rayev, Soliq nazariyasi | 241 PDF sahifa | Subyekt, obyekt, baza, stavka, imtiyoz, davr; soliq siyosati va huquqlar; nazariy misolni amaldagi stavkadan ajratish |
| Xudoyqulov, 2020 | 147 PDF sahifa, ikki betli yoyilmalar | Soliq statistikasi, axborot sifati, soliq tushumi va prognoz, model va ssenariylar; davlat budjeti prognozi korxona soliq qarzi emas |
| Balans, 1-shakl | 4 varaq | Asosiy shakl, rekvizitlar va muddati o‘tgan debitor/kreditorlar izohi |
| Moliyaviy natija, 2-shakl | 3 varaq | Daromad/xarajat, oldingi/joriy taqqoslash, eski budjet to‘lovlari ilovasi |
| “Pul oqimi” deb nomlangan fayl | 3 varaq | Ichida yana 2-shakl bor; pul oqimi shakli sifatida ishlatib bo‘lmaydi |
| Xususiy kapital | 2 varaq | Kapital tarkiblari, harakat sababi, ochilish/yopilish, aksiyalar bo‘yicha miqdoriy izohlar |

Bu o‘quv adabiyotlarining tarixiy stavkalari va ma’muriy muddatlarini dastur
uchun amaldagi normativ qoida deb olmaymiz. Matnni ajratish barcha sahifalarni
qamradi; dasturga ta’sir qiladigan bo‘limlar va misollar alohida tahlil qilindi.
PDFdagi kam matnli sahifalarning bir qismi bo‘lim ajratgichi/yakuniy bo‘sh sahifa.
G‘ulomovaning savdo/tannarx sahifasi vizual ko‘rilib, matndagi 9120/2910 va 9910
yozuvlari bilan solishtirildi. OCRdagi ayrim belgilar xatosi sabab hisob kodlari
rasmiy reja bilan qayta tekshiriladi.

## 2. Materiallardan chiqarilgan hisob talablari

G‘ulomova PDF 14–34: A/P hisobvaraqlar, debet-kredit va registrlar bir-biridan
ajralmas. Har bir tasdiqlangan hujjatda debet va kredit teng; aylanmalar tengligi
va aktiv = majburiyat + kapital nazorati mustaqil tekshirilishi kerak.

PDF 34–61: kassa/bank va ish haqi hisobida hisoblash bilan to‘lov boshqa-boshqa
hodisa. Xodimga hisoblangan haq 6710 majburiyati; pul berilishi uni so‘ndiradi.
Eski ish haqi soliq shkalalari va ijtimoiy ajratmalar joriy me’yor emas.

PDF 62–72: zaxiralar miqdor va qiymat bo‘yicha yuritiladi; kirim tannarxi, chiqim
bahosi va inventarizatsiya dalolatnomasi kerak. Xarid QQSini qaytarish huquqi
bo‘lmagan holatda uni avtomatik 4410ga ajratish xato. Dastur savdo zaxirasiga
uzluksiz o‘rtacha tortilgan qiymatni qo‘llaydi; oxirgi chiqim qoldiq qiymatni
to‘liq oladi. Manfiy zaxira va nol miqdorda qolgan qiymatga yo‘l qo‘yilmaydi.

PDF 73–90: asosiy vosita va nomoddiy aktivning boshlang‘ich qiymati bilan
amortizatsiyasi alohida hisobvaraqlarda. Eskirish kapitalni yoki pulni har oy
kamaytirish emas. Xizmat muddati, tugatish qiymati, usul va obyekt hujjati zarur;
2013-yildagi soliq amortizatsiya jadvali moliyaviy hisob siyosatining o‘rnini bosmaydi.

PDF 91–107: ishlab chiqarish tannarxi (2010, 2310, 2510), tayyor mahsulot
(2810) va davr xarajatlari (9410–9430) ajratiladi. Tovar sotilishi uchun daromad
va tannarx ikki alohida yozuv: 4010/9020 va 9120/2910. Tushumga qarab
foyda chiqarish qarzga sotilgan mahsulot va uning tannarxini yo‘qotadi.

PDF 108–111: kapital ulushi, ta’sischining qarzi va haqiqiy pul kelishi farqli.
Boshlang‘ich pul/tovar qoldig‘ining kreditini hech qanday hujjatsiz 8330 deb
taxmin qilish mumkin emas. Qarshi hisobvaraq va asos hujjatini foydalanuvchi tanlaydi.
Daromad/xarajatlar yopiladi, natija 9910 orqali 8710ga o‘tkaziladi; yopish
yozuvlari davrning daromadini yana bir marta kamaytirmasligi kerak.

PDF 112–137: moliyaviy foyda, soliqqa tortiladigan foyda, hisoblangan soliq va
to‘langan soliq alohida ko‘rsatkich. Kitobdagi QQS, foyda, yagona soliq va eski
obodonlashtirish yig‘imlarini bugungi hisob-kitobga ko‘chirish mumkin emas.

DOCXdagi 2936 qatorning debet yoki kredit ustunida aniqlanadigan kod bor.
285 xil kod ishlatilgan; 20 tasi joriy rasmiy rejada aynan nomlangan kod sifatida
uchramaydi: 0131, 0210, 0450, 0650, 2200, 2210, 2311, 4390, 4411, 4412,
4413, 4690, 5120, 5540, 5590, 5820, 6231, 7231, 8200, 9440.
Bu ro‘yxatdagi ayrim kodlar korxonaning analitik bo‘linishi bo‘lishi mumkin;
ularni shunchaki “barchasi taqiqlangan” yoki barchasini avtomatik hisobvaraqqa
aylantirish to‘g‘ri emas. Guruh kodiga provodka berilmaydi. Dastur rasmiy
hisobvaraq va uning analitikasini alohida saqlaydi; eski kodni o‘zboshimchalik bilan almashtirmaydi.

Ma’murchilik kitobi PDF 75–131 va 132–207: hisobga olish, soliq majburiyati,
shaxsiy kartochka, tekshiruv va dalillar bir-biriga bog‘liq. Dasturga hujjat
raqami/sanasi, kontragent, soliq turi, soliq davri va tahrir tarixi kerak.
Ma’murchilik vakolatlarini yoki soliq organining tekshiruv mexanizmini korxona
hisob-kitobi deb tatbiq qilmaymiz. Kitobdagi eski 5 yillik qayta hisoblash
muddatini yoki tekshiruv muddatlarini amaldagi norma sifatida qotirib qo‘ymaymiz.

Nazariya PDF 57–65 va 101–107: obyekt/baza/stavka/davr/huquqiy asos to‘liq
bo‘lmasa soliq summasi ishonchli emas. Bir stavkani barcha korxonalarga va
barcha operatsiyalarga qo‘llash noto‘g‘ri. Hisob siyosati sanadan boshlab amal
qiladi; stavka o‘zgarsa oldin tasdiqlangan hujjat qayta hisoblanmaydi.

Prognoz kitobi PDF 11–27, 28–74, 75–137: soliq to‘lovchi va bazaning sifatli
hisobi prognozdan oldin keladi; regressiya, ekstrapolatsiya va makrokoeffitsiyent
korxonaning tan olingan soliq majburiyati emas. Prognoz hisobotga tasdiqlangan
provodka yoki budjetga real to‘lov sifatida kiritilmaydi.

## 3. Amaldagi rasmiy tayanchlar

Tekshiruv 2026-10-20 holatiga LexUZning amaldagi matni bo‘yicha.

| Hujjat | Asos | Dasturga ta’siri |
|---|---|---|
| [21-son BHMS, 3593](https://lex.uz/docs/-7282737) | 2025-01-01dan; 2025-09-24 va 2026-03-16 tahrirlari | Rasmiy hisobvaraqlar; A/P/KA/KP/T/BT; ishchi reja va analitika |
| [1-son BHMS, 3544](https://lex.uz/uz/acts/-7050497) | 2025-yildan; 2027-01-01dagi o‘tish alohida | Hisoblash usuli, taqqoslash, hisob siyosati va izohlar |
| [Hisobot nizomi, 3567](https://lex.uz/docs/-7194594) | 2025-01-01dan | 1–4-ilovalar BHMS shakllari, ming so‘m; mikrofirma/kichik korxona uchun tarkib alohida |
| [4-son BHMS, 3259](https://lex.uz/uz/acts/-4890446) | Joriy zaxira standarti | Tan olish, tannarx, sof realizatsiya qiymati, baholash usuli |
| [5-son BHMS, 3546](https://lex.uz/uz/acts/-7058293) | 2025-yildan, keyingi o‘zgarishlar bilan | Asosiy vositalar va amortizatsiya; eski 1299ni asos qilib olmaslik |
| [22-son BHMS, 3587](https://lex.uz/uz/acts/-7270343) | 2025-yildan | Valyuta va kurs farqi; UZS summasi bilan asl valyuta harakati alohida |
| [Soliq kodeksi](https://lex.uz/docs/-4674902) | Amaldagi konsolidatsiyalangan matn | Soliq turi, rejimi, obyekt/baza, imtiyoz, amal sanasi |

258-modda: umumiy QQS 12%, ammo nol stavka va boshqa holatlar alohida.
337-modda: qolgan soliq to‘lovchilar uchun umumiy foyda solig‘i 15%, ammo
maxsus toifalar mavjud. 467-modda: umumiy aylanma solig‘i 4%, biroq hudud,
faoliyat va toifa bo‘yicha boshqa stavkalar bor; 2026-yil YTT/o‘zini o‘zi band
qilganlar toifasi alohida. Bular tanlash uchun ma’lumot, korxonaning rejimini
avtomatik aniqlash yoki hammaga bir xil soliq hisoblashga asos emas.
Soliq majburiyati hisob-kitobi foydalanuvchi tasdiqlagan baza va hujjatga bog‘lanadi.

2027-yil uchun yangi standartni 2026-yilga tatbiq qilmaymiz. Qo‘llab-quvvatlangan
normativ davrdan tashqari hisobotni joriy shakl deb jimlik bilan chiqarish o‘rniga
versiya qayta tekshirilishi zarurligi ko‘rsatiladi.

## 4. Shakllar bo‘yicha aniq farqlar

Yuklangan XLSlar 2002-yil 140-buyruq / 2003-yil 1209-ro‘yxatga tayangan.
Balansda 2014, qolgan asosiy shakllarda 2015 namunaviy yil ko‘rsatilgan.
To‘rtta XLS faylida BIFF FORMULA yozuvlari soni **0**. Satrlar formulalari
katakda hisoblanmaydi, matndagi izoh sifatida yozilgan.

| Shakl | Tatbiq etiladigan qoida |
|---|---|
| Balans | 010−011=012; 020−021=022; 130+390=400; 480+770=780; 400=780. 230/510/620 ichki bo‘linma qatorlarini jami summaga ikkinchi marta qo‘shmaslik; 2980/4910/8600 kontr-hisoblar yo‘nalishini saqlash |
| Moliyaviy natija | Amaldagi 040=050+060+070, eski **080 yo‘q**. 270=240−250−260. Oldingi yilning shu davri alohida; yopish yozuvlari operatsion aylanmadan ajratiladi |
| Xususiy kapital | 010 ochilish + sabablar bo‘yicha o‘zgarish = 110 yopilish. 8600 kapitalni kamaytiradi. Sof foyda, dividend va rezervga ajratish alohida. Aksiya sonini UZS summasidan taxmin qilmaslik |
| Pul oqimi | Yuklangan nomi xato fayl o‘rniga 3567ning 4-ilovasi. Faqat haqiqiy pul harakati; ichki kassa/bank o‘tkazmasi kirim/chiqimni sun’iy oshirmaydi. 230+220+221=240; valyuta izohi 250–290 alohida |
| Izohlar | Hisob siyosati, muddati o‘tgan qarzlar, cheklangan pul/valyuta va aksiya ma’lumotlari to‘liq bo‘lmaguncha yakuniy topshirishga tayyor deb belgilamaslik |

Eski 2-shakldagi budjet to‘lovlari ilovasini bugungi soliq deklaratsiyasi sifatida
chiqarmaymiz. To‘rtta moliyaviy shakl soliq deklaratsiyasi yoki EHF emas.
BHMS bo‘yicha umumiy yillik taqdim muddati keyingi yilning 1-martigacha;
MHXS uchun boshqa qoida bor. Yangi tashkilotning ilk hisob davri uchun 3567
6-bandida maxsus qoida bor; oddiy yil bilan almashtirib yubormaslik kerak.

## 5. Amalga oshirish uchun qabul qilingan model

1. Hisobsiz mahalliy rejim saqlanadi. Tasdiqlangan mahalliy operatsiya shu
   qurilmada atomar ravishda jurnal va tegishli ombor/pul/qarz qoldiqlarini o‘zgartiradi.
   Eski PENDING navbat jimlik bilan avtomatik o‘tkazilmaydi.
2. Rasmiy hisobvaraqlar katalogi, guruh/posting farqi, analitika, UZSda aniq
   tiyin hisoblari; miqdor va birlik tannarxi alohida aniqlikda.
3. Jurnal hujjat sanasi/raqami/izohi, manba amali, analitik satrlar va tekshirilgan
   debet-kredit yig‘indisiga ega. Tasdiqlangan yozuvni o‘chirish/tahrirlash yo‘q;
   tuzatish teskari yozuv bilan, sabab va asl yozuvga havola bilan.
4. Boshlang‘ich qoldiq, kirim, savdo, tannarx, to‘lov, xarajat va inventarizatsiya
   tanlangan hisob siyosatiga muvofiq. Qarshi hisob, QQS holati va hujjat kerak.
5. Ish haqi, amortizatsiya, ishlab chiqarish, aktiv chiqishi va boshqa murakkab
   holatlar uchun tekshiriladigan ko‘p satrli qo‘lda provodka mavjud; ularni
   ma’lumotsiz avtomatik hisoblash va barcha maxsus hisoblarni tayyor deb e’lon qilish yo‘q.
6. Aylanma-saldo, bosh kitob va barcha moliyaviy shakllar bitta jurnalga tayangan.
   Qoplangan qarz va ichki pul o‘tkazmalari daromad deb qayta tan olinmaydi.
7. Soliq siyosati sanadan amal qiladi. QQSli/nol/ozod/QQSsiz farqi saqlanadi.
   Foyda va aylanma solig‘i uchun baza alohida; avtomatik davlatga yuborish yo‘q.
8. Davrni yopish, 9xxx hisoblarni 9910/8710ga o‘tkazish va yopilgan davrga
   qayta yozishni bloklash. Hisobotda yopishlar sabab daromad nolga aylanmaydi.
9. Hisobot nazoratlari, birlik va davr versiyasi aniq ko‘rsatiladi. Balans yoki
   pul oqimi mos kelmasa farq yashirilmaydi. Izohlar va yetishmayotgan analitika ko‘rinadi.
10. Mahalliy jurnalni eksport qilish ma’lumotning qurilmadan mustaqil nusxasini
    olishga xizmat qiladi. Eski ilova ma’lumotlari majburan tozalanmaydi.

## 6. Qabul sinovlari

Mustaqil kutilgan summali ssenariy: kapital/ta’sischi ulushi, bankka pul, qarzga
tovar xaridi, qisman to‘langan QQSli savdo, tannarx, qarz to‘lovi, davr xarajati,
soliq hisoblash/to‘lash, teskari yozuv va yil yopish. Har bosqichda debet=kredit,
ombor qiymati=2910 analitikasi, pul qoldig‘i=5000/5100, hisobot foydasi va kapital
o‘zgarishi muvofiqligi tekshiriladi. Bo‘sh reja, guruh kodlari, noteng yozuv,
takroriy tasdiqlash, noto‘g‘ri sana, yopilgan davr, ortiqcha to‘lov, yetishmagan
zaxira va kasr tiyin chegaralari alohida tekshiriladi.

Mobil forma → ko‘rish → tasdiqlash → qayta ochish → jurnal/hisobot tekshiruvlari,
eski online/offline regressiya sinovlari, statik tahlil va o‘rnatiladigan Android
APK yig‘ilishi yakuniy tekshiruv tarkibiga kiradi. Natijalar alohida qayd etiladi;
ushbu hujjatning o‘zi sinovlar o‘tdi yoki soliq organi sertifikati bor degani emas.
