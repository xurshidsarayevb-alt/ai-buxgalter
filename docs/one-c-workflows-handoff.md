# BHMS 0.14: 1C darslari asosida hujjat, analitika va oy yopish

Versiya 0.14.0+14, Android 7+. Ilova nomi **AI Buxgalter BHMS 0.14**,
paket `uz.aibuxgalter.ai_buxgalter.nas14`. Login, parol yoki server so‘ralmaydi.
[0.14 APKni yuklab olish](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-de5e22208775d6090507). **Assets**dan `AI-Buxgalter-BHMS-0.14.0-test.apk`ni tanlang. APK CI orqali yig‘ildi va tekshirildi. Yangi paket eski ilova yoniga o‘rnatiladi; eski ilovani o‘chirmang.
0.13dagi **Zaxira va tiklash**dan tashqi `.aib` nusxa yoki JSON saqlang va
0.14da tekshirib tiklang. Portativ parolli nusxa parolini saqlab qo‘ying;
faqat eski qurilma kalitiga bog‘langan avtomatik nusxa yangi paketda ochilmaydi.

## Ko‘p mahsulotli xarid va ombor turi

Mahsulot yaratishda birlik (kg, litr, dona va boshqalar) hamda ombor hisobini
tanlang: material **1010**, tayyor mahsulot **2810**, qayta sotish tovari
**2910**. Eski kartochkalar avvalgidek 2910 hisoblanadi.

**Ombor → Ombor kirimi**da bitta ombor va yetkazib beruvchini tanlab, **Xarid qatori
qo‘shish** orqali 100tagacha turli mahsulot kiriting. Har qatorga miqdor va
birlik narxi, hujjatga sana/raqam/asos, QQS holati, hisobga olish huquqi,
to‘lov yoki qarz shartlarini kiriting. Bitta mahsulot takrorlanmasin.
Ko‘rib chiqishda hujjat jami, QQS, ombor debetlari va yetkazib beruvchi
qarzini tekshiring, keyin tasdiqlang. Bir qator xato bo‘lsa butun hujjat
qaytadi; qisman ombor yoki qarz yozuvi qolmaydi. Tiyindagi qoldiq hujjat
QQSini o‘zgartirmasdan qatorlarga aniq taqsimlanadi.

Tayyor mahsulot sotilganda daromad 9010, tannarx 9110; tovar uchun
9020/9120 ishlatiladi. Materialni oddiy tovar savdosi orqali chiqarish
bloklanadi: u uchun boshqa aktivni realizatsiya qilish asosi va alohida
jarayon kerak. Ushbu bosqich materialdan tayyor mahsulot ishlab chiqarishni
auto hisoblamaydi.

Eski qo‘lda kiritilgan 1010/2810 jurnal qoldiqlari saqlanadi va ulardan
miqdor o‘ylab topilmaydi. Shu hisob uchun miqdoriy ombor ishga tushirilsa,
eski GL qoldig‘i bilan omborni moslashtirishni hisobchi alohida tekshirishi
kerak. Farq nazoratda ko‘rinadi va oy yopishni bloklaydi. Miqdoriy ombori
bor hisobga to‘g‘ridan to‘g‘ri qo‘lda yozish bloklanadi.

## Hisobvaraq kartasi va analitika

**Milliy hisob va hisobotlar → Hisobvaraq kartasi va analitika**.
Hisobvaraq, davr va kerak bo‘lsa kontragent, hisob-kitob hujjati, mahsulot,
ombor, bo‘lim, pul hisobi yoki boshqa analitikani tanlang. **Kartani hisoblash**
bilan ochilish, davr debeti/krediti, yakun va har jurnal satridan keyingi
saldo chiqadi. **Analitika bo‘yicha aylanma-saldo** tanlansa qarzdor va
kreditor analitikalar D/K bo‘yicha alohida saqlanadi. Bo‘sh analitika alohida
ko‘rsatiladi. Manba satrini bosib to‘liq provodkani ko‘ring.

Eksport menyusi haqiqiy PDF, Word `.docx`, Excel `.xlsx` beradi. Ekranda
har sahifada 100 qator ko‘rsatiladi, eksport barcha hisoblangan qatorlarni
oladi. Murakkab hujjat uchun mavjud bo‘lmagan debet/kredit juftliklari
taxmin qilinmaydi. Hisoblangan kartani ma’lumot o‘zgargach qayta hisoblang.

## Oyni tekshirish va yopish

Avval amortizatsiya, ish haqi, soliq, ishlab chiqarish tannarxi va xarajat
taqsimoti yozuvlarini hisobchi tayyorlaydi. **Milliy hisob va hisobotlar →
Oyni tekshirish va yopish**da tugagan oyni `YYYY-MM` shaklida kiriting.
**Oyni tekshirish** nazoratlar, ko‘rib chiqilmagan qoralamalar va taklif
qilinayotgan provodkani ko‘rsatadi. Qoralama/konflikt, hisob farqi yoki
2510/2610/9210/9220da taqsimlanmagan qoldiq bo‘lsa yopish bloklanadi.

Hisobchi qo‘lda bajariladigan jarayonlarni tekshirganini belgilang, yopish
hujjati raqami va sababini kiriting, keyingi oynada aniq sanagacha
qulflashni tasdiqlang. 9xxx natija hisoblari 9910ga yopiladi; shu sanagacha
yangi yoki teskari yozuv kiritib bo‘lmaydi. Oldindan tekshirishdan keyin
hisob o‘zgarsa eski tasdiq rad etiladi, qayta tekshirish kerak.

Dekabr uchun **Zaxira va tiklash → Yakunlangan yilni yopish** ishlatiladi:
9910dagi yillik natija 8710ga o‘tkaziladi. Oyni yopishning o‘zi
amortizatsiya, payroll yoki soliqni hisoblamaydi.

## Tahlil va cheklovlar

[40 ta ochiq dars bo‘yicha tahlil](one-c-playlist-analysis.md) va
[manbalar indeksi](one-c-playlist-sources.json). Tahlil avtomatik;
barcha video daqiqalari tasdiqlangan transkript bilan qoplanmagan.
Noto‘g‘ri natija bergan 25-dars chiqarib tashlangan. Muhim hisob mantiqi
rasmiy 1C tavsifi va amaldagi 21-son BHMS bilan tekshirilgan.

To‘liq retsept/tannarx ishlab chiqarishi, aktiv/amortizatsiya registri,
ish jadvali/ta’til/ish haqi, import/bojxona va komissiya shartnomalari
hali to‘liq modullar emas. APK sinov uchun debug yig‘ilma;
jismoniy Android qurilmada o‘rnatish va fayl provayderi ushbu muhitda
sinovdan o‘tkazilmagan. Soliq deklaratsiyasi avtomatik yuborilmaydi.

[Sinov va yig‘ish dalili](one-c-workflows-verification.json).
