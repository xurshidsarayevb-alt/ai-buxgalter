# AI Buxgalter: loyiha bilan ishlash qoidalari

## Foydalanuvchining asosiy talabi

Maqsad — korxonaning kundalik ishlarini bir joyda bajarishga yordam beradigan,
sodda va tushunarli ilova. Foydalanuvchi 2026-10-24 kuni mavjud ilovani
saqlab, uni rivojlantirish va takomillashtirishni so‘radi.

1. Mavjud ekranlar, menyu, tanish ish ketma-ketligi va ishlayotgan funksiyalarni
   saqlang. Foydalanuvchi alohida so‘ramasa, katta qayta dizayn yoki to‘liq
   qayta yozishni boshlamang. Yangi imkoniyatlarni mavjud jarayonga qo‘shing.
2. Har bosqichda aniq vazifani boshidan oxirigacha yakunlang: ma’lumot
   kiritish, tekshirish, tasdiqlash, natijani ko‘rish, tahrir tarixi va
   zaxiradan tiklash. Faqat menyu yoki namuna ekran qo‘shilgan bo‘lsa,
   modulni ishlayapti deb e’lon qilmang.
3. Kundalik amallarni oddiy o‘zbekcha so‘zlar bilan tushuntiring. Murakkab
   hisob rekvizitlari va batafsil provodka hisobchi uchun ochiq qolsin.
   Odamga texnik identifikator yoki ichki xato kodini izohsiz ko‘rsatmang.
   Mavjud o‘zbekcha/ruscha tarjima usulidan foydalaning.
4. Bir ma’lumotni qayta-qayta kiritishni kamaytiring. Ma’lumotnoma va hujjat
   havolalarini qayta ishlating. Nusxa yoki andoza yangi, foydalanuvchi
   tekshiradigan hujjat yaratishi kerak; tasdiqlangan asl hujjatni yoki uning
   tarixiy narxini yashirincha almashtirmasin.

## Hisob va ma’lumotlarning yaxlitligi

5. Mahalliy rejim login va serversiz ishlashini saqlang. Kompaniya uchun
   hamkorlik yoki tashqi integratsiya qo‘shilsa, mahalliy foydalanish oqimini
   buzmasin. Ma’lumotni avtomatik tashqariga yubormang.
6. Pul va provodkalar uchun amaldagi aniq hisoblash mexanizmlaridan
   foydalaning. Tasdiqlangan jurnalni joyida qayta yozmang. Tahrir asl
   hujjatga bog‘langan teskari va yangi yozuv orqali bajarilsin. Davr
   yopilishi, qoldiq, qarz, valyuta va ma’lumotnoma versiya nazorati saqlansin.
   Xatoli amal jurnal, ombor, kassa va tarixni qisman o‘zgartirmasin.
7. Yangi saqlanadigan ma’lumot uchun eksport, tarix va zaxira/tiklash
   oqimlarini ham tekshiring. Amaldagi PDF, Word, Excel va portativ .aib/JSON
   imkoniyatlarini saqlang. Eski zaxira versiyalari bilan moslikni yo‘qotmang;
   sinov uchun foydalanuvchi bazasini tozalamang.
8. 1C qo‘llanmasini ish jarayoni va foydalanish usullari uchun manba sifatida
   ishlating. U O‘zbekistonning amaldagi soliq yoki mehnat qonunchiligi
   o‘rnini bosmaydi. Yangi hisoblash yoki normativ o‘zgarishda tegishli
   amaldagi rasmiy manbani tekshiring va amal qilish sanasini qayd eting.
   O‘qilgan bo‘limlar bilan butun kitob o‘qilganini farqlang.

## Bosqichlar va tekshirish

9. [Rivojlantirish rejasi](docs/product-evolution-plan.md)dagi holatlarni
   haqiqatga mos yuriting. Rejalashtirilgan HR, ishlab chiqarish yoki
   integratsiyani mavjud tayyor imkoniyat deb ko‘rsatmang. Avtomatik soliq
   topshirish, haqiqiy bank/EHF ulanishi va AI imkoniyatlari tekshirilgan
   ishlaydigan xizmat bilan tasdiqlangandagina tayyor deb belgilanadi.
10. Funksional o‘zgarishni tegishli hisob va foydalanish sinovlari bilan
    tekshiring; amaldagi qat’iy CI tekshiruvlarini susaytirmang. Faqat
    hujjat o‘zgarganda yangi funksiyalar yoki yangi test natijalarini da’vo
    qilmang. APK yig‘ilishi, avtomatik sinov va haqiqiy Android qurilmadagi
    sinovni alohida qayd eting.
