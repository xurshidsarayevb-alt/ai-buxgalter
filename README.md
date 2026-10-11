# AI Buxgalter — PHASE 9

Versiya **0.9.0**, 11.10.2026. O‘zbek va rus tilidagi veb ilova, FastAPI backend, kompaniya/filial/RBAC, mahsulot/ombor, savdo/kassa, xarajat, qarz, hisobot, AI va OCR oqimlari tayyor.

[Backend CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38145773054): **294 test**, **53 haqiqiy HTTP tekshiruvi**, line coverage **96.13%**, branch coverage **88.51%**. [Web CI](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38146152327): **9 unit test va 5 kompleks brauzer ssenariysi**; 0 failed/skipped/flaky. Savdo→tarmoq uzilishi→ayni kalit bilan qayta tekshirish→qarz to‘lovi→hisobot oqimi haqiqiy PostgreSQL/Redis bilan o‘tdi.

## Ishga tushirish

Python 3.12+ va Docker Compose v2:

```bash
python scripts/setup_env.py
docker compose --env-file .env -f infra/compose.yaml up --build -d
```

Web: http://localhost:3000/uz/dashboard, ruscha `/ru/dashboard`. API: http://localhost:8000/docs. Avval ro‘yxatdan o‘ting, kompaniya, filial, ombor, mahsulot va kassa yarating. Namuna parol yoki haqiqiy biznesga aralashadigan demo ma’lumot yo‘q.

Mavjud `.env`ni almashtirmang: 9-bosqichdagi `APP_ORIGIN`, `WEB_REDIS_URL` va mustaqil `BFF_SESSION_KEY`ni qo‘shing; [qo‘llanma](docs/phase-9-handoff.md). DB migratsiya `0007_documents_ocr`; 9-bosqich DDL qo‘shmaydi. Mavjud bazani yangilashdan oldin backup oling. `docker compose --env-file .env -f infra/compose.yaml down` servislarni to‘xtatadi; `-v` ma’lumotni o‘chiradi.

## Sinov

```bash
python scripts/verify.py
cd web
npm ci
npm run typecheck
npm test
npm run build
```

`Web verification` workflow toza test bazasi, Redis, API, production Next va Chromiumni ko‘tarib tekshiradi. Test hisoblari va OCR rasmi sun’iy. Moliyaviy qiymatlar decimal string; hisob-kitob va yakuniy posting serverda. Vebda access/refresh token brauzerga berilmaydi; HttpOnly cookie, shifrlangan server sessiyasi va CSRF bor.

## Qo‘llanmalar

- [9-bosqich: veb, API o‘zgarishi, sessiya, preview/retry, ishga tushirish](docs/phase-9-handoff.md)
- [9-bosqich tekshirish dalillari](docs/phase-9-verification.json), [joriy test qaydi](docs/test-results.txt)
- [8-bosqich: OCR, private storage va tasdiqlash](docs/phase-8-handoff.md)
- [7-bosqich: AI, maxfiylik va provayder](docs/phase-7-handoff.md), [AI API misollari](docs/phase-7-api-examples.md)
- [6-bosqich: hisobotlar va eksport](docs/phase-6-handoff.md)
- [5-bosqich: xarajat/qarz va to‘lovlar](docs/phase-5-handoff.md)
- [Savdo/kassa](docs/phase-4-readme.md), [ombor](docs/phase-3-readme.md), [auth/kompaniya](docs/phase-2-readme.md)
- [OpenAPI](docs/openapi.json), [barcha fayllar](docs/files.md)

Keyingi bosqichlar: **Flutter/offline sync → hisobni tasdiqlash va tiklash, yakuniy xavfsizlik → deployment**. Hozir public productionga joylashtirilmagan. Vebdagi sessionStorage navbati to‘liq offline rejim emas; tab yopilganda yo‘qolishi mumkin. Savdo qaytarishi, xarajat reversali, fiskal/soliq va real bank integratsiyasi hali yoqilmagan.
