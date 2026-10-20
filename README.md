# AI Buxgalter + Mini ERP

O‘zbek va rus tilidagi veb ilova, FastAPI backend va Flutter Android/iOS klient loyihasi. Kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, xarajat, qarz, hisobot, AI, OCR, shifrlangan mobil offline navbat, hisobni tasdiqlash va parolni tiklash mavjud. Server rejimida moliyaviy yozuvlar decimal qiymatlar, idempotency va tranzaksiyalar bilan yakunlanadi.

10–11-bosqichlar amalga oshirilgan; 12-bosqich uchun HTTPS, production Compose, kunlik shifrlangan backup va yangi bazaga tekshirib tiklash paketi tayyor. **Haqiqiy public server hali ishga tushirilmagan.** Server/domen, PostgreSQL/Redis/S3 va email/SMS adapteri ulanishlari kiritilishi kerak. Android uchun test APK yig‘ilgan; release imzosi va iOS tarqatish sertifikati alohida sozlanadi.

**Android BHMS 0.13.0+13:** ilova login, parol va server manzilisiz ochiladi. Murakkab provodkalar izohi, haqiqiy PDF/Word/Excel eksporti, 14 ta avtomatik shifrlangan zaxira, ixtiyoriy tashqi jildga kunlik parolli nusxa va tekshirilgan yangi ish joyiga tiklash qo‘shildi. Boshlash: **Milliy hisob va hisobotlar → Hisob siyosati**. [Yangi 10 ta adabiyot tahlili](docs/literature-exports-backup-analysis.md), [0.13 qo‘llanma](docs/exports-backup-handoff.md), [tekshirish dalili](docs/exports-backup-verification.json). Ushbu BHMS jurnalining backend/veb bilan avtomatik sinxronlashuvi yo‘q.

[0.13 APKni yuklab olish](https://github.com/xurshidsarayevb-alt/ai-buxgalter/releases/tag/untagged-472763ab71ea807fc474). **Assets**dan `AI-Buxgalter-BHMS-0.13.0-test.apk`ni tanlang; private loyihani egasi yoki hamkor hisobidan oching. Paket `.nas13` bilan eski ilova yoniga o‘rnatiladi; eski ilovani o‘chirmang. Android ilova ma’lumotida **0.13.0** versiyasini tekshiring. 0.12 JSON zaxirasini yangi ilovada tiklash mumkin. [Yig‘ish dalili va SHA-256](docs/exports-backup-verification.json).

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

Backend gate izolyatsiyalangan PostgreSQL 17/Redis, RLS/grant/triggerlar, parallel so‘rov, haqiqiy HTTP, age backup va yangi bazaga restore’ni tekshiradi. Web gate real API bilan production Next va Chromium oqimlarini sinaydi. Mobile gate strict analyze/format, 47 ta test, mustaqil BHMS hisob ssenariysi va Android debug APKni tekshiradi. Dependency audit va production image yig‘ilishi alohida workflow’larda. Natijalar va cheklovlar [12-bosqich tekshirish qaydida](docs/phase-12-verification.json).

## Qo‘llanmalar

- [Production: server, HTTPS, xabar adapteri, backup/restore va monitoring](docs/phase-12-deployment.md)
- [Hisobni tasdiqlash, parol tiklash, xavfsizlik va testlar](docs/phase-11-handoff.md)
- [Flutter, offline navbat, konflikt va sinxronlash](docs/phase-10-handoff.md), [mobil yig‘ish va imzolash](mobile/README.md)
- [Veb sessiya va CSRF](docs/phase-9-handoff.md)
- [OCR va private hujjatlar](docs/phase-8-handoff.md), [AI takliflari](docs/phase-7-handoff.md)
- [Hisobotlar](docs/phase-6-handoff.md), [xarajat/qarz](docs/phase-5-handoff.md), [savdo/kassa](docs/phase-4-readme.md), [ombor](docs/phase-3-readme.md)
- [Joriy OpenAPI](docs/openapi.json), [fayllar ro‘yxati](docs/files.md)

Mobil klientning mahalliy BHMS rejimida jurnal va moliyaviy hisobotlar mavjud. AI va OCR ekranlari vebda. Vebning sessionStorage navbati to‘liq offline rejim emas. Mahalliy soliq hisoblash moduli foydalanuvchi tekshirgan bazaga tayanadi. Soliq deklaratsiyasini yuborish, EHF/real bank integratsiyasi, to‘liq payroll/HR va fiskal topshirish amalga oshirilmagan. Default AI provider `rules`; LLM uchun tekshirilgan model va mustaqil API credentiali kerak.
