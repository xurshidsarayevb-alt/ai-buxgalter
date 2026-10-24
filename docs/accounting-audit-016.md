# Tannarx, narx va buxgalteriya hisobini tekshirish

2026-10-24, Toshkent. Asos: `96063d7b3ff70ea730bf1dadbb6e81a0a4d4d2bc`.
Tekshiruv amaldagi mahalliy BHMS rejimi, uning jurnal/proyeksiyalari,
formalari, hisobotlari va zaxira/tiklashiga qaratilgan. Serverdagi narx,
ombor va boshqaruv hisobotlari kodlari ham ko‘rildi; ular mahalliy BHMS
jurnali bilan bir xil tizim emas.

## O‘zgartirishdan oldingi dalil

Amaldagi 79 ta test o‘tdi. Alohida yetti regressiya misoli esa avvalgi
kodda muvaffaqiyatsiz tugadi: ikkita qarz sanasi holati, valyuta miqdori,
valyutaning nol miqdorida qoladigan so‘m qiymati, bosh kitobdagi material
qoldig‘ini miqdoriy omborga aralashtirish, xarid chegirmasi/qo‘shimcha
xarajat va aylanmadan olinadigan soliqning tasnifi.

## Tekshiruv mezoni va manbalar

- [4-son BHMS, 3259](https://lex.uz/docs/-4890446): xarid qiymati, qabul
  kunidagi chegirma, qoplanadigan soliqlar va bevosita xarid xarajatlari
  ajratiladi. Bank komissiyasi/qarz foizlari shu standartga ko‘ra alohida
  xarajat; keyin olingan chegirma dastlabki tannarxga yashirin qo‘shilmaydi.
  22-bandda transport-tayyorlov xarajatlari, 56–57 va 60-bandlarda sof
  realizatsiya qiymati va uning tiklanishi tartibi ko‘rildi.
- [21-son BHMS, 3593](https://lex.uz/docs/-7282737): hisobvaraqlar, ish haqi
  yo‘nalishlari, pul va hisob-kitoblar hamda 9800 guruhidagi soliqlar.
- [Hisobotlar nizomi, 3567](https://lex.uz/docs/-7194594): balans, moliyaviy
  natija, kapital va pul oqimi shakllari bilan bog‘lanish.

Qiymatni tiklashda 9110/9120 kreditidan foydalanish gumon sifatida
tekshirildi: 4-son BHMSning 60-bandi tannarxni kamaytirishni nazarda tutadi.
Ushbu mavjud mexanizm xato deb almashtirilmaydi.

## Tuzatiladigan holatlar

1. Qarz to‘lovi faqat yakuniy qarz bilan tekshirilgan; oldingi sana kesimida
   manfiy 4010/6010 qoldig‘i qolishi mumkin. Kun oxiridagi tarix tekshiriladi.
   Mavjud eski jurnal qayta yozilmaydi; eski xatoni ko‘paytirishga yo‘l
   qo‘yilmaydi, saqlangan nusxa o‘z tarixi bilan tiklanadi.
2. Chet el pul hisobida faqat so‘m qoldig‘i nazorat qilingan. Asl valyuta
   miqdori ham nazorat qilinadi; valyuta nol bo‘lganda qolgan so‘m qiymati
   kurs farqi bilan mos ravishda yopilishi kerak.
3. Faqat bosh kitobda yuritilgan 1010/2810 qoldig‘i ustiga yangi miqdoriy
   omborni qo‘shish farq yaratgan. Yangi aralashtirish bloklanadi. Eski
   bosh kitob yozuvlari va ularni tiklash saqlanadi.
4. Xarid hujjatida qabul paytidagi chegirma va shu yetkazib beruvchining
   shu hujjatidagi, birlik narxiga kiritilmagan bevosita xarid xarajatlari
   alohida hisoblanadi. Summalar QQS va tannarxga tiyingacha taqsimlanadi.
   Boshqa yetkazib beruvchining keyin kelgan hujjati yoki sotilgan zaxira
   ulushini qayta hisoblash ushbu maydonning doirasiga kirmaydi.
5. Aylanmadan olinadigan soliqning yangi hisoblanishlari 9820 orqali,
   moliyaviy natijada 260-satrda ko‘rsatiladi. Oldingi 9430 yozuvlari
   yashirin qayta yozilmaydi; tekshirish uchun ko‘rsatiladi.
6. Yil yopishda ham oy yopishdagi tugallanmagan hujjat va taqsimlanmagan
   hisoblar nazorati qo‘llanadi.
7. Umumiy nomli ish haqi andozasi boshqaruvga yozardi. Nomi aniqlashtirilib,
   ishlab chiqarish, sex va sotish ish haqi uchun alohida andozalar beriladi.
8. To‘langan xarid tahrirga ochilganda summa va pul hisobi boshqa maydon
   nomiga yuklanardi. Endi eski to‘lov saqlanadi: miqdor o‘zgarganda kassa
   qayta oshib qolmaydi va qarz yangi hujjat qiymati bo‘yicha yangilanadi.

## Hisoblash doirasi

Ombor qiymati asosiy manba: birlik o‘rtacha narxining ko‘rsatilgan yaxlit
qiymatidan qayta ko‘paytirilmaydi. AVECO har bir kirimdan keyin, mahsulot
va ombor kesimida ishlaydi. Sotuv narxi alohida kiritiladi; undan chegirma
va QQS ajratiladi. Yalpi foyda — QQSsiz tushum minus sotilgan zaxira qiymati;
bu ko‘rsatkich korxonaning barcha davr xarajatlaridan keyingi sof foyda emas.

To‘liq ishlab chiqarish kalkulyatsiyasi, xodimlar kesimidagi avtomatik ish
haqi, asosiy vositalar registri va tashqi deklaratsiya topshirish hozircha
to‘liq tugallangan modul sifatida tasdiqlanmaydi. Amaliy korxona hujjatlari
va haqiqiy telefon ushbu kod sinovlarining o‘rnini bosmaydi.

## Tekshiruv natijasi

Yuqoridagi tuzatishlar kodga kiritildi. Avvalgi 79 ta sinovga 15 ta hisob
va 3 ta ekran sinovi qo‘shildi: **97 ta sinov o‘tdi**. Qat’iy format va
statik tahlil tekshirildi; mustaqil BHMS hisob ssenariysi ham o‘tdi.

Mustaqil sonli ssenariy: 3 dona va 2 dona turli narxda kirim, 1.5 dona
sotuv, yana 0.5 dona kirim va qoldiqni 0.000001 donagacha chiqarish.
Yakuniy miqdor/qiymat nol, QQSsiz tushum 110.11, jami tannarx 85.00,
yalpi foyda 25.11 so‘m; QQS hisobga olingach budjet qarzi 3.01 so‘m.
Balans, ombor, pul va kapital nazoratlari nol farq bilan chiqdi. Zaxira
tiklanganda jurnal va ombor aynan saqlandi.

Xarid misoli: 336.00 so‘m tovar − 33.60 chegirma + 67.20 bevosita xarid
xarajati = 369.60 so‘mlik hujjat. QQSni chegirish huquqi bo‘lganda
39.60 so‘m QQS ajratilib, 330.00 so‘m zaxira tannarxi qoladi. Tovarlar
orasida 110.00 va 220.00 qilib taqsimlanadi. QQS chegirilmasa, butun
369.60 tannarxda qoladi. Alohida yetkazib beruvchining kech kelgan hujjati
ushbu sodda qo‘shimcha xarajat maydonida aks ettirilmaydi.

Eski noto‘g‘ri sanali qarz v1 zaxiradan asl holida tiklanishi, hisobotda
ko‘rinishi, yangi tasniflash yozuvlari bilan tuzatilishi va avvalgi yozuvlar
o‘zgarmas qolishi ham sinovdan o‘tdi. Eski AOSning 9430dagi tasnifi bo‘yicha
ogohlantirish beriladi; oldingi hisobot yoki yopilgan davr o‘z-o‘zidan qayta
tasniflanmaydi.

360×800 ekranlarda xarid tannarxi, sotuv yalpi foydasi va to‘langan
xaridni tahrirlash oqimlari tekshirildi. PDF/Word/Excel eksportlari va
avvalgi zaxira sinovlari ham umumiy to‘plamda saqlangan.

[Sinov va APK dalili](accounting-audit-016-verification.json).

## 0.16dan foydalanish

**Ombor amali → Ombor kirimi**: mahsulotlar va narxni odatdagidek kiriting.
Zarur bo‘lsa **Xarid chegirmasi va qo‘shimcha xarajat**ni oching. Tovarlar
bilan bir QQS rejimiga ega, shu yetkazib beruvchining shu hujjatidagi
xarajatni kiriting; birlik narxida allaqachon bor summani takrorlamang.
Tasdiqlash oynasi va saqlangan hujjatdagi **Tannarx va narx hisob-kitobi**
orqali natijani ko‘ring. Sotuvda yalpi foyda davr xarajatlari va daromad
soliqlaridan oldingi ko‘rsatkich sifatida alohida yozilgan.

Ish haqi andozalarida boshqaruv, asosiy ishlab chiqarish, sexga xizmat
ko‘rsatish va sotish yo‘nalishlari ajratilgan. Bu avtomatik tabel yoki to‘liq
ish haqi hisoblash moduli degani emas; tekshirilgan vedomost summasi
kiritiladi.

Paket `.nas16`, nomi **AI Buxgalter BHMS 0.16**. Eski ilovani o‘chirmang:
0.14/0.15dan portativ `.aib` yoki JSON zaxira olib, 0.16da **Milliy hisob va
hisobotlar → Zaxira va tiklash** orqali tiklang. Bu debug/sinov APK;
haqiqiy telefonda o‘rnatish va fayl provayderi hali tekshirilmagan.

## Android yig‘ilmasi va topshirish dalili

[CI tekshiruvi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/40089884336) muvaffaqiyatli tugadi: format, statik tahlil,
97 ta test, mustaqil hisob ssenariysi va APK yig‘ilishi o‘tdi. Tekshirilgan
manba `01be7b039d4c4868f7909070ae169522c79b6a9d`, mobil daraxt `f8c9967bcfba6c348e41ae2b57082eeacc06233c`.
21 ta manba fayli qo‘shilgan/o‘zgargan, 396 ta boshqa blob saqlangan;
backend va veb manbasi bu o‘zgarishda almashtirilmagan.

[0.16 APK sahifasi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-e6b07757f69faf99d4a3) — private draft,
Android 7+, 174 989 129 bayt. APK fayli alohida ham saqlandi.
SHA-256: `4593a09707be920fe0537fa60b5466328f190c0c69196547b843879f2ff55e1f`.
APK versiya/paket/nomi, uchta arxitektura uchun Flutter va shifrlangan
SQLite kutubxonalari, katalog va shriftlarning aynanligi tekshirildi.
[Saqlash tekshiruvi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/40110650058) mavjud artefaktni qayta yig‘masdan,
ZIP va APK hajmi/SHA qiymatlarini solishtirib private draftga saqladi;
release va asset metama’lumotlari mustaqil ravishda yana tekshirildi.
Bu avtomatik dalillar haqiqiy Android qurilmada o‘rnatish sinovini
bildirmaydi. Portativ zaxirani tiklab, qoldiqlarni tekshirmaguncha eski
ilovani o‘chirmang.
