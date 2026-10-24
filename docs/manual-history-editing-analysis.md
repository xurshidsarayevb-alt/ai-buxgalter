# 1C qo‘llanmasi: operatsiya turlari, tahrirlash va tarix

2026-10-24, Toshkent. Kod asosi: `61738481d985fecdbcc25f9bcca6708b313d4a41`.
Dastlabki tahlil ilovaning funksional kodi o‘zgartirilishidan oldin yozildi;
sinovda aniqlangan qo‘shimcha holatlar keyin qayd etildi.

## Manba va talqin

Foydalanuvchi bergan `instrukciya-po-ehkspluatacii-v8.pdf` — 312 betlik,
2020-yilgi 1C:Enterprise 8.3 foydalanuvchi qo‘llanmasi. Tuzilma va tegishli
bo‘limlar o‘rganildi; muhim 75 va 107-betlar tasvirda ham tekshirildi.
Bu O‘zbekiston soliq stavkalari yoki BHMS hisobvaraqlarini belgilovchi
normativ manba emas. Ilovaning amaldagi milliy katalogi va hisoblash
formulalari ushbu bosqichda almashtirilmaydi. Kitobning o‘zi yoki to‘liq
matni repozitoriyga ko‘chirilmaydi.

| Manba bo‘limi / PDF beti | Amaliy xulosa |
|---|---|
| 5.2–5.3.2 / 57–60 | Ro‘yxatda yaratish, nusxa olish, tahrirlash va tanlash ajratilgan. Tanlash oynasidan ham yetishmagan yozuvni yaratish mumkin. |
| 6.3 / 70–71 | Ishlatilgan obyektlarni o‘chirishda havolalar saqlanishi zarur. Hozir foydalanuvchi o‘chirishni so‘ramagan; yangi o‘chirish oqimi kiritilmaydi. |
| 6.6 / 72–73 | Eskirgan oynadan saqlash boshqa o‘zgarishni bosib ketmasligi kerak. Mahalliy ilovada versiya/xesh orqali tekshirish qo‘llanadi. |
| 6.7 / 73–76 | Hujjat turi, sana, holat va hisobga o‘tkazish farqlanadi. Provodka moliyaviy qoldiqni o‘zgartiradi; tahrir hisobga o‘tkazish nazoratidan yana o‘tishi kerak. |
| 7.4 / 86–87 | Qatorni ochish manba obyektiga olib boradi. Tarixdagi havola ham umumiy bosh sahifaga emas, aniq yozuvga olib boradi. |
| 9.1–9.3 / 105–107 | Tarix bazada saqlanadi, yaratilgan/tahrirlangan obyektga qaytish va qidirish mumkin. Kitobdagi kunlik birlashtirish o‘rniga foydalanuvchi so‘ragan har bir o‘zgarish alohida saqlanadi. |
| 15.5 / 172 | Tarix/registr ma’lumotlarini saqlash alohida jarayon. Yangi turlar va tarix zaxira/tiklash bilan birga saqlanishi kerak. |

## Kodda tasdiqlangan kamchiliklar

1. `OperationForm`dagi amal turi oldindan belgilangan. `NasManualPage`dagi
   `NORMAL/OPENING` esa texnik yozuv holati; foydalanuvchining iqtisodiy
   operatsiya nomlari ro‘yxati mavjud emas.
2. `CatalogPage` faqat yangi yozuv yaratadi. Mavjud kartochkani ochib,
   narx, nom, aloqa yoki boshqa rekvizitlarini tahrirlash oqimi yo‘q.
3. Tasdiqlangan jurnal o‘zgarmas; teskari yozuv bor, ammo to‘liq bog‘langan
   tahrir/almashtirish oqimi yo‘q. Qatorni SQL orqali almashtirish jurnal
   xesh zanjirini, ombor va qarz nazoratini buzadi.
4. `outbox` faqat operatsiya buyruqlarini saqlaydi; ma’lumotnoma tahrirlari,
   operatsiya turi, siyosat, davr yopish kabi amallar uchun umumiy tarix yo‘q.
   Tarixdan aniq kartochka/hujjatga o‘tish ham yo‘q.
5. JSON v2 zaxirasida yangi operatsiya turlari va o‘zgarish tarixi yo‘q.
6. Tahrir sababini kiritish oynasida controller vaqt bo‘yicha bo‘shatilardi.
   Sekin animatsiyada maydon hali ochiq bo‘lganda controller ishlamay qolishi
   mumkin edi; endi uning umri dialogning o‘z holati bilan boshqariladi.
7. Qo‘lda provodkani tahrirlashda ixtiyoriy to‘lov muddati tozalanganda
   asl analitikadan qayta olinishi mumkin edi. Forma boshqaradigan maydonlar
   endi joriy qiymatdan qayta yig‘iladi; yangi qarzning hujjat identifikatori
   asl hujjatdan ajratiladi. Asl va teskari qarz yozuvlari o‘zaro yopiladi.

## Yechim va doira

- Foydalanuvchi nomi, mazmuni va mavjud hisoblash mexanizmiga bog‘langan
  operatsiya turi yaratadi/tahrirlaydi. Maxsus nom buxgalteriya qoidalarini
  chetlab o‘tmaydi. Tanlangan tur nomining hujjatdagi nusxasi tarixiy holatda
  saqlanadi; tur nomi keyin o‘zgarsa eski hujjat qayta nomlanmaydi.
- Ma’lumotnoma rekvizitlari versiya tekshiruvi bilan tahrirlanadi. Ishlatilgan
  mahsulotning birligi/ombor hisobi va pul hisobining valyuta/GL turi kabi
  eski qoldiqni boshqa ma’noga aylantiruvchi o‘zgarishlar bloklanadi.
- Tasdiqlangan oddiy hujjatni tahrirlash asl yozuvni saqlab, teskari yozuv va
  yangi hujjatni bitta tranzaksiyada yaratadi. Yopilgan davr, keyingi ombor
  harakati, kassa yetishmovchiligi yoki noto‘g‘ri tahrirda hammasi qaytadi.
  Oylik/yillik yopish va hisob siyosati oddiy hujjatdek qayta yozilmaydi.
- Shifrlangan bazada o‘zgarmas, xesh bilan tekshiriladigan faoliyat tarixi:
  yaratish, tahrirlash, provodka, bekor qilish, davr va siyosat amallari.
  Yozuvlar vaqt, tur va qidiruv bo‘yicha topiladi; bosilganda aniq obyekt va
  uning tarixiy qiymatlari ko‘rinadi. Parol va qurilma kaliti tarixga yozilmaydi.
- Zaxira v3 yangi tarix va turlarni qamraydi; v1/v2ni tiklash saqlanadi.
  Eski jurnal va buyruqlar ham tarixda manba sifatida ochiladi.

## Qabul mezonlari

Avvalgi 61 test o‘tishi; yangi tur tanlash va undan haqiqiy provodka yaratish;
nom tahririda tarixiy nom saqlanishi; eski kartochka tahriri va eskirgan
versiyaning rad etilishi; bir nechta tahrir izlari; muvaffaqiyatsiz
almashtirishning jurnal/kassa/ombor/tarixga qisman ta’sir qilmasligi;
tarixdan asl va yangi hujjatga hamda kartochkaga o‘tish; v3 bilan tiklashda
tarix/turlar/qoldiqlar bir xil qolishi; v1/v2 bilan moslik; kichik ekranda
asosiy oqimlar; qat’iy format/analyze, mustaqil BHMS ssenariysi va APK yig‘ish.
