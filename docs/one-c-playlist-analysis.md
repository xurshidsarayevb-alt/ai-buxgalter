# 1C darslari: tahlil va 0.14 o‘zgarishlari

Tahlil sanasi: 2026-10-24, Toshkent. Kod asosi: 5fc5fbce8d9981bee34115a867e76c8193f6f991.
Ushbu hujjat funksiyalar kodi o‘zgartirilishidan oldin yozildi.

## Manba va uning chegaralari

Foydalanuvchi yuborgan “Buxgalteriya 1C 8.3 darsliklari” pleylistida
40 ta ochiq video va bitta yashirilgan video aniqlandi. Har bir ochiq havola
avtomatik tasvir/ovoz tahliliga berildi. Natijalar va manbalar xeshlari
[indeksda](one-c-playlist-sources.json). Asl videolar yoki to‘liq transkriptlar
repozitoriyga ko‘chirilmagan.

Bu har bir daqiqa bevosita ko‘rib chiqildi yoki xatosiz transkript olindi
degani emas. YouTube subtitrlarini olish urinishi bo‘sh natija qaytardi;
avtomatik aniqlangan til ayrim joylarda ruminiy/rus tili bo‘lgan. Ayrim
tasvir tahlillarining taxminiy vaqti asl video uzunligidan sezilarli qisqa.
25-dars uchun aloqasiz quloqchin reklamasi chiqdi va bu natija rad etildi.
Shuning uchun muhim hisoblar, yozuv tomoni va iqtisodiy mazmun rasmiy 1C
tavsifi va amaldagi 21-son BHMS bilan solishtirildi. Videodagi 2020-yil
stavkalari, taxminiy summalar va konfiguratsiya subhisoblari avtomatik
qoida sifatida olinmaydi.

Rasmiy tayanchlar: [1C O‘zbekiston funksiyalari](https://v8.1c.ru/static/1s-bukhgalteriya-8-dlya-uzbekistana/),
[buxgalteriya registri](https://v8.1c.ru/platforma/registr-buhgalterii/),
[hujjatlar](https://v8.1c.ru/platforma/dokumenty/),
[3593 / 21-son BHMS](https://lex.uz/docs/-7282737), tekshirilgan tahrir 16.03.2026.
1Cning Rossiya hisoblari yoki darsdagi maxsus subhisoblar milliy katalogga
ko‘r-ko‘rona qo‘shilmaydi.

## O‘rganilgan jarayonlar

| Darslar | Jarayon va ilova uchun xulosa |
|---|---|
| 1–3 | Korxona, davrli hisob siyosati, bo‘limlar, ustav majburiyati va haqiqiy pul tushumi alohida hodisalar. Foyda solig‘i rejimi QQS maqomini o‘z-o‘zidan belgilamaydi. |
| 4–8, 10 | Aktivni xarid qilish, qo‘shimcha xarajat, foydalanishga topshirish va amortizatsiya alohida. Faqat bitta umumiy provodka to‘liq aktiv registri hisoblanmaydi. |
| 9, 11–12 | Valyuta sanasi/kursi, bo‘nak, import hujjati va bojxona xarajatlari alohida. Qo‘shimcha xarajat tovar tannarxiga asosli taqsimlanadi; tarixiy QQS foizi olinmaydi. |
| 13, 15, 18–20, 31, 33–35 | Xodim, bo‘lim, ish jadvali/tabel, hisoblash, ushlash va to‘lash ajratiladi. Ish haqi 2010 yoki 9420ga iqtisodiy mazmuniga qarab boradi. Ta’til/kasallik uchun huquqiy asos va davr kerak. |
| 14, 16–17, 21–24 | Material, tayyor mahsulot va qayta sotiladigan tovarni ajratish; ko‘p qatorli xarid; material sarfi, 2010da xarajat yig‘ilishi va 2810ga tayyor mahsulot qabul qilish. Sotuvda daromad va tannarx hisoblari mahsulot turiga mos bo‘ladi. |
| 26–27 | Terminal/karta tushumi, bankka kelgan sof summa va komissiya alohida. O‘z hisoblari orasidagi pul harakati takroriy tushum emas. Darsdagi 5711/5531 kabi maxsus kodlar rasmiy katalogga avtomatik kiritilmaydi. |
| 28–30, 32 | Komissiyaga olingan begona mulk o‘z ombor aktivi emas; komitent puli va vositachining mukofoti ajratiladi. Qaytarish asl hujjat bilan bog‘lanadi. |
| 36–40 | Kelgusi davr xarajati, berilgan qarz, oy nazoratlari, moliyaviy natija va yil reformatsiyasi ketma-ket. Har bir 58xx subhisob bir xil emas. 9910dagi foyda/zarar va 8710ga yillik o‘tkazish farqlanadi. |

## Kodda tasdiqlangan kamchiliklar va ish doirasi

1. `NasOperationPlanner`da xarid faqat bitta satrni qabul qiladi va barcha
   ombor satrlari 2910ga yoziladi. `CatalogPage` birlikni doim “dona” qiladi.
   Tuzatish: bir hujjatda bir nechta mahsulot; material 1010, tayyor mahsulot
   2810, tovar 2910; hujjat QQSini aniq tiyinda qatorlarga taqsimlash; mos
   sotuv daromadi/tannarxi; birlik kiritish. Eski kartochkalar 2910 sifatida
   davom etadi. Eski qo‘lda kiritilgan material yozuvlari avtomatik miqdoriy
   omborga aylantirilmaydi. Material sotuvini tovar sotuviga jimlik bilan
   tenglashtirishga yo‘l qo‘yilmaydi.
2. `NasJournalPage` hisob filtri bilan xom yozuvlarni ko‘rsatadi; davr,
   analitika va har satrdan keyingi saldo yo‘q. Tuzatish: hisobvaraq kartasi,
   davr va analitika filtrlari, ochilish/aylanma/yopilish D/K qoldiqlari,
   analitika bo‘yicha kengaytirilgan aylanma-saldo, uch formatga eksport.
   Murakkab yozuvda mavjud bo‘lmagan qarshi hisob juftligi taxmin qilinmaydi.
3. `closeYear` bor, alohida oy yopish yo‘q. Tuzatish: yakunlangan oy uchun
   oldindan nazorat; ko‘rib chiqilmagan qoralama va taqsimlanmagan tranzit
   qoldiqlarni bloklash; hisobchi qo‘lda bajariladigan amortizatsiya, ish haqi,
   soliq va xarajat taqsimotini tekshirganini tasdiqlagach 9xxx natija
   hisoblarini 9910ga yopish va davrni qulflash. 8710ga reformatsiya yil
   yopishida qoladi; dekabr uchun mavjud yil yopish amali ishlatiladi.
   O‘zgargan ma’lumot bilan eski tasdiqni bajarish bloklanadi.

Bu bosqich 1Cning to‘liq nusxasi emas. To‘liq ishlab chiqarish retsepti va
tannarx taqsimoti, aktivlar/amortizatsiya registri, payroll/tabel/ta’til,
import-bojxona, bo‘nak va komissiya shartnomalari alohida modullar talab
qiladi. Ularni umumiy provodka shabloni borligi bilan tayyor deb hisoblash
mumkin emas. Soliq yoki real bankka yuborish qo‘shilmaydi.

## Qabul mezonlari

Ko‘p mahsulotli xaridda jami D=K, QQS va to‘lov/qarz aniq mosligi; tiyindagi
qoldiq deterministik taqsimlanishi; xatoda barcha ombor satrlarining qaytishi;
1010/2810/2910 tasnifi va eski ma’lumot mosligi. Hisob kartasida oldingi
saldo, sanalar tartibi, filtr va yakun bir xil manbadan chiqishi. Oy yopishdan
keyin P&L o‘zgarmasligi, 9910 to‘planishi, yil oxirida 8710ga bir marta
o‘tishi, qayta yopish/eskirgan tasdiq bloklanishi, zaxiradan tiklashda davr
va qoldiqlar saqlanishi. Avvalgi 47 test, format/analyze va Android APK
yig‘ish tekshiruvlari saqlanadi.
