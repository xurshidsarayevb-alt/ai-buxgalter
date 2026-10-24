# AI Buxgalter + Mini ERP

**Rivojlantirish talabi:** mavjud ekran va ish tartibini saqlab, korxona vazifalarini sodda va tushunarli tarzda bosqichma-bosqich kengaytirish. [Loyiha qoidalari](AGENTS.md), [joriy holat va rivojlantirish ketma-ketligi](docs/product-evolution-plan.md).

O‘zbek va rus tilidagi veb ilova, FastAPI backend va Flutter Android/iOS klient loyihasi. Kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, xarajat, qarz, hisobot, AI, OCR, shifrlangan mobil offline navbat, hisobni tasdiqlash va parolni tiklash mavjud. Server rejimida moliyaviy yozuvlar decimal qiymatlar, idempotency va tranzaksiyalar bilan yakunlanadi.

10–11-bosqichlar amalga oshirilgan; 12-bosqich uchun HTTPS, production Compose, kunlik shifrlangan backup va yangi bazaga tekshirib tiklash paketi tayyor. **Haqiqiy public server hali ishga tushirilmagan.** Server/domen, PostgreSQL/Redis/S3 va email/SMS adapteri ulanishlari kiritilishi kerak. Android uchun test APK yig‘ilgan; release imzosi va iOS tarqatish sertifikati alohida sozlanadi.

**Android BHMS 0.16.0+16:** tannarx va narx hisobi tekshirildi. Xarid chegirmasi va shu hujjatdagi bevosita xarajatni tannarxga taqsimlash, QQS va yalpi foyda izohi, tarixiy qarz/valyuta nazorati, 9820 orqali aylanma soliq, yil yopish nazorati va to‘langan xarid tahriri tuzatildi. 97 ta sinov o‘tgan. [Hisob tekshiruvi](docs/accounting-audit-016.md), [tekshirish dalili](docs/accounting-audit-016-verification.json).

**Tekshirilgan 0.16 APK:** [Yuklab olish sahifasi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-e6b07757f69faf99d4a3) — private draft, Android 7+, 175 MB. [97 ta test va Android yig‘ilishi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/40089884336) o‘tgan. SHA-256: `4593a09707be920fe0537fa60b5466328f190c0c69196547b843879f2ff55e1f`. Paket `.nas16`; eski ilovani o‘chirmasdan, 0.14/0.15dan portativ `.aib` yoki JSON zaxirani 0.16da tiklang. To‘liq avtomatik payroll/ishlab chiqarish kalkulyatsiyasi va haqiqiy telefonda o‘rnatish hali tasdiqlanmagan.

**Oldingi Android BHMS 0.15.0+15:** login va serversiz mahalliy hisob. 1C foydalanuvchi qo‘llanmasi tahlilidan so‘ng o‘z operatsiya turlarini yaratish/tahrirlash, ma’lumotnoma kartochkalarini tahrirlash, tasdiqlangan oddiy hujjatni atomik almashtirish va aniq yozuvga olib boradigan faoliyat tarixi qo‘shildi. v3 zaxira yangi turlar va tarixni saqlaydi; v1/v2 bilan tiklash mavjud. [Qo‘llanma tahlili](docs/manual-history-editing-analysis.md), [0.15 qo‘llanma](docs/manual-history-editing-handoff.md), [tekshirish dalili](docs/manual-history-editing-verification.json).

**Oldingi tekshirilgan 0.15 APK:** [Yuklab olish sahifasi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-5c07d6c839ab578ae06e) — private draft, Android 7+, 175 MB. 79 ta sinov va Android yig‘ilishi o‘tgan. SHA-256: `8f6f311f0752eb5a0aac98c27d75c59ab8190ff109f7fac4977f64163990d291`.

0.15 bo‘yicha tarixiy qayd: 0.14dagi ko‘p qatorli xarid, 1010/2810/2910 ombor, analitika, oy yopish va PDF/Word/Excel saqlangan. Paket `.nas15` eski ilova yoniga o‘rnatiladi. Eski ilovani o‘chirmang: avval portativ `.aib` yoki JSON zaxira olib, 0.15da tiklang. Mahalliy jurnal backend/veb bilan avtomatik sinxronlashmaydi.

## Lokal ishga tushirish

Python 3.12+ va Docker Compose v2 bilan:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build -d
```

Veb: `http://localhost:3000/uz/dashboard`, ruscha `/ru/dashboard`. API: `http://localhost:8000/docs`. Avval ro‘yxatdan o‘ting, kompaniya, filial, ombor, mahsulot va kassa yarating. Demo biznes ma’lumoti yoki umumiy namunaviy parol yo‘q. Lokal muhitda xabar yetkazish o‘chirilgan; productionda tasdiqlash va HTTPS adapteri majburiy.

Mavjud `.env`ni almashtirmang; yangilangan `.env.example`dagi yangi qiymatlarni qo‘shing. Joriy migratsiya `0009_auth_recovery`. Eski bazani yangilashdan oldin backup oling va tiklashni tekshiring. `docker compose ... down` servislarni to‘xtatadi; `-v` ma’lumotni o‘chiradi.

## Sinovlar

```bash
python scripts/verify.py
cd web
npm ci
npm run typecheck
npm test
npm run build
```

Backend gate izolyatsiyalangan PostgreSQL 17/Redis, RLS/grant/triggerlar, parallel so‘rov, haqiqiy HTTP, age backup va yangi bazaga restore’ni tekshiradi. Web gate real API bilan production Next va Chromium oqimlarini sinaydi. Mobile gate strict analyze/format, 97 ta test, mustaqil BHMS hisob ssenariysi va Android debug APKni tekshiradi. Dependency audit va production image yig‘ilishi alohida workflow’larda. Natijalar va cheklovlar [12-bosqich tekshirish qaydida](docs/phase-12-verification.json).

## Qo‘llanmalar

- [Production: server, HTTPS, xabar adapteri, backup/restore va monitoring](docs/phase-12-deployment.md)
- [Hisobni tasdiqlash, parol tiklash, xavfsizlik va testlar](docs/phase-11-handoff.md)
- [Flutter, offline navbat, konflikt va sinxronlash](docs/phase-10-handoff.md), [mobil yig‘ish va imzolash](mobile/README.md)
- [Veb sessiya va CSRF](docs/phase-9-handoff.md)
- [OCR va private hujjatlar](docs/phase-8-handoff.md), [AI takliflari](docs/phase-7-handoff.md)
- [Hisobotlar](docs/phase-6-handoff.md), [xarajat/qarz](docs/phase-5-handoff.md), [savdo/kassa](docs/phase-4-readme.md), [ombor](docs/phase-3-readme.md)
- [Joriy OpenAPI](docs/openapi.json), [fayllar ro‘yxati](docs/files.md)

Mobil klientning mahalliy BHMS rejimida jurnal va moliyaviy hisobotlar mavjud. AI va OCR ekranlari vebda. Vebning sessionStorage navbati to‘liq offline rejim emas. Mahalliy soliq hisoblash moduli foydalanuvchi tekshirgan bazaga tayanadi. Soliq deklaratsiyasini yuborish, EHF/real bank integratsiyasi, to‘liq payroll/HR va fiskal topshirish amalga oshirilmagan. Default AI provider `rules`; LLM uchun tekshirilgan model va mustaqil API credentiali kerak.
