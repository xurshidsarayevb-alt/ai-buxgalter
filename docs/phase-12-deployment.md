# 12-bosqich — HTTPS, backup va ishga tushirish

Joylashtirish paketi tayyor. Ushbu repozitoriydan hali haqiqiy public server ishga tushirilmagan. CI sun’iy sozlamalarda backend, web va backup image’larini yig‘adi, Compose hamda Caddy konfiguratsiyasini tekshiradi. Ishlab turgan PostgreSQL/Redis bilan funksional, parallel so‘rov va shifrlangan backup/tiklash sinovlari alohida bajariladi. Aniq yugurishlar [tekshirish qaydida](phase-12-verification.json).

## Zarur ulanishlar

| Resurs | Talab |
| --- | --- |
| Linux server | Docker Engine + Compose v2, Python 3.12 va uv; disk shifrlash; rejalashtirish uchun systemd |
| DNS | serverga yo‘naltirilgan ikkita host: veb va API; ochiq TCP 80/443; ACME email |
| PostgreSQL | 17; tekshiriladigan TLS sertifikati; oldindan yaratilgan alohida baza; DBA, owner, runtime va backup uchun 4 rol |
| Redis | parol va TLS; API hamda web uchun alohida DB yoki instance; sessiyalarni yo‘qotmaslik uchun persistence |
| Hujjatlar | private S3-compatible bucket, HTTPS, cheklangan alohida kalitlar |
| Xabarlar | [tasdiqlash/tiklash adapteri](phase-11-handoff.md), email/SMS provayderi va Bearer kalit |
| Zaxira | alohida AWS S3 bucket, versioning va to‘rtta public-access block; alohida backup kalitlari |
| Shifrlash | age X25519 public recipient; private identity serverdan tashqarida, himoyalangan joyda |

Server o‘lchami real ma’lumot va yuklama asosida tanlanadi. Compose backendga 1 GiB/2 CPU, webga 512 MiB/1 CPU limit qo‘yadi; host, Caddy, backup va yig‘ish uchun qo‘shimcha resurs kerak. Bu yuqori mavjudlik klasteri emas. `172.29.247.0/24` Docker tarmog‘i host/VPN bilan to‘qnashmasin. Keyinchalik konteynerlarni Kubernetesga ko‘chirish mumkin; bu paket Compose uchun tayyorlangan.

## Sozlash va dastlabki ishga tushirish

Repozitoriyni tekshirilgan commitga checkout qilib, loyiha ildizida ishlang. Avval production resurslari tayyorlanadi. Quyidagilar operator bajaradigan buyruqlar; ular bu topshirish davomida real serverda bajarilmagan.

```bash
(cd backend && uv sync --frozen && uv run python -m scripts.production init)
install -d -m 0700 secrets backups restore-work
```

`.env.production` 0600 huquqi bilan yaratiladi; mavjud fayl almashtirilmaydi. Mustaqil JWT/BFF va DB parollari generatsiya qilinadi. Barcha `SET_*` qiymatlarni haqiqiy resurslarga almashtiring, `RELEASE_ID`ga tekshirilgan to‘liq 40 belgili commit SHA yozing. URL parollarida maxsus belgilar percent-encode qilinadi. Faylni shell orqali `source` qilmang; `$` interpolatsiyasi qabul qilinmaydi. Secretlarni Gitga qo‘shmang.

Ishonchli CA to‘plamini `secrets/ca-bundle.pem`ga joylang. U public CA’lar hamda PostgreSQL/Redis provayderi CA’larini qamrasin, non-root konteynerlar o‘qiy olsin. DB URL’larida `sslmode=verify-full&sslrootcert=/run/certs/ca-bundle.pem`; Redisda `rediss://`, TLSni pasaytiruvchi query parametrlarsiz. Owner va runtime URL parollari tegishli `DB_OWNER_PASSWORD`/`DB_APP_PASSWORD` bilan bir xil bo‘lsin.

```bash
(cd backend && uv run python -m scripts.production check)
docker compose --env-file .env.production -f infra/compose.production.yaml --profile ops config --quiet
docker compose --env-file .env.production -f infra/compose.production.yaml --profile ops build backend web backup
docker compose --env-file .env.production -f infra/compose.production.yaml --profile ops run --rm -T bootstrap
docker compose --env-file .env.production -f infra/compose.production.yaml --profile ops run --rm -T migrate
```

`check` qiymatlar va CA faylini offline tekshiradi. U provayder ulanishini tasdiqlamaydi. Bootstrap owner va runtime rollarini ajratadi. Migrate `0009_auth_recovery`gacha yangilaydi. DBA mavjud rol parollarini ham o‘zgartirishi sababli bootstrapni ishlab turgan tizimda rejasiz takrorlamang. Mavjud bazani yangilashdan oldin backup va yangi bazaga tiklash sinovi kerak.

Migratsiyadan keyin DBA `infra/provision-backup.sql`ni psql orqali bajaradi. `\password` so‘rovi uchun interaktiv terminal kerak. `ai_buxgalter_backup` roli faqat SELECT va BYPASSRLS oladi; undan runtime foydalanmaydi. Provayder DBA’ga ushbu rolni yaratish huquqini berishi kerak. `BACKUP_DATABASE_URL`da shu rol va uning mustaqil paroli bo‘lsin. API startida cheklangan runtime rol avtomatik tekshiriladi.

```bash
docker compose --env-file .env.production -f infra/compose.production.yaml up -d backend web edge
docker compose --env-file .env.production -f infra/compose.production.yaml ps
```

Caddy domenlar va ochiq portlar orqali HTTPS sertifikatini oladi. API/web portlari hostga chiqarilmaydi; Caddy haqiqiy client IP’ni o‘rnatadi. Backend faqat belgilangan Docker tarmog‘idagi proxyga ishonadi. Runtime root emas, read-only filesystem, cap-drop va cheklangan tmpfs bilan ishlaydi. Runtime konteynerlarga DBA yoki backup credentiallari berilmaydi.

Tashqaridan `https://API_DOMAIN/api/v1/health/ready` va `https://APP_DOMAIN/api/health` 200 qaytarishini tekshiring. Keyin operatorning test hisobi bilan ro‘yxatdan o‘tish → real xabar orqali tasdiqlash → kirish → kompaniya/ombor/mahsulot → savdo → hisobot → parol tiklash oqimini bajaring. APKda API’ning HTTPS originini kiriting; `/api/v1` qo‘shmang. Mobil navbat sinxronlashini ham tekshiring. Ushbu yakuniy live tekshiruvlar credentials bo‘lmagani uchun hali bajarilmagan.

## Har kunlik backup

Backup bitta repeatable-read snapshotdan `pg_dump --format=custom` oladi va oqimni darhol age bilan shifrlaydi. Har bir jadvalning qator soni/xeshi, migratsiya, RLS/FORCE RLS, grant va triggerlar manifestga yozilib, manifest ham shifrlanadi. Lokal fayllar 0600, katalog 0700. API backup private identity’sini olmaydi.

Off-site kalitga faqat alohida bucket metadata’sini tekshirish va `database/` prefiksiga yozish/head qilish huquqlarini bering: `s3:GetBucketVersioning`, `s3:GetBucketPublicAccessBlock`, `s3:PutObject`, `s3:GetObject`; katta fayl multipart uchun kerakli cheklangan huquqlarni ham sozlang. O‘chirish huquqini bermang. Upload SSE-AES256 ishlatadi va masofadagi uzunlik hamda SHA256 metadata’sini tekshiradi. Upload xatosida shifrlangan lokal nusxa saqlanadi va ish muvaffaqiyatsiz tugaydi. Off-site upload haqiqiy bucket bilan hali sinalmagan.

```bash
docker compose --env-file .env.production -f infra/compose.production.yaml --profile ops run --rm -T backup
```

Rejadagi servis `buxgalter` foydalanuvchisi nomidan `/opt/ai-buxgalter`da ishlaydi. Shu foydalanuvchi loyiha, env va `backups` katalogiga ega bo‘lsin. `.env.production`ga uning haqiqiy raqamli UID/GID qiymatlarini `OPS_UID`/`OPS_GID` qilib kiriting. Dockerga kirish hostni boshqarish vakolatidir; bu hisob administrator sifatida himoyalanadi.

```bash
sudo install -m 0644 infra/systemd/ai-buxgalter-backup.service /etc/systemd/system/
sudo install -m 0644 infra/systemd/ai-buxgalter-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ai-buxgalter-backup.timer
systemctl list-timers ai-buxgalter-backup.timer
```

Jadval 02:00 UTC, Toshkentda 07:00, 0–5 daqiqa tasodifiy kechikish bilan. Avval bir qo‘lda backup va tiklash muvaffaqiyatli o‘tsin. Monitoring ish xatosini darhol, oxirgi muvaffaqiyatli nusxa 26 soatdan eski bo‘lsa ham xabar qilsin. Off-site nusxalarni kamida 35 kun saqlash siyosatini sozlang; eski lokal juftliklarni faqat upload va retention tasdiqlangach tozalang. Skript lokal nusxalarni o‘zi o‘chirmaydi; disk to‘lishi kuzatiladi. Hujjat bucket’iga ham versioning/retention va alohida tiklash sinovi kerak: DB dump S3 hujjat baytlarini o‘z ichiga olmaydi.

## Yangi bazaga tiklash

Avval alohida, hech bir ilova ulanmagan, bo‘sh `buxgalter_restore` bazasini yarating. Tiklash jonli bazani ustidan yozmaydi. Boshqa klasterda owner/runtime xavfsiz rollari va dump ACL’larida qatnashgan backup roli ham oldindan mavjud bo‘lsin. Dumpni olgan PostgreSQL major versiyasi bilan mos klient ishlating.

Shifrlangan dump va unga tegishli manifestni ishonchli, versiyasi qayd etilgan backup manbasidan oling. Private age identity 0600; restore work katalogi 0700 va shifrlangan diskda bo‘lsin. Alohida 0600 `secrets/restore.env` faylida faqat `RESTORE_DATABASE_URL`ni yozing; yangi bazaga DBA/BYPASSRLS credentiali va verify-full TLS ishlatiladi. Fayldagi CA yo‘li konteynerdagi `/run/certs/ca-bundle.pem` bo‘ladi. `BACKUP_ENV=test` productionda ishlatilmaydi.

Quyidagi `RELEASE_SHA`, `DUMP_FILE` va `MANIFEST_FILE` o‘rniga aniq image SHA va bir backup juftligining basename’larini yozing. Private identity operator tomonidan `secrets/restore-age.key`ga vaqtincha yetkaziladi.

```bash
docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges \
  --env-file secrets/restore.env \
  -v "$PWD/secrets/ca-bundle.pem:/run/certs/ca-bundle.pem:ro" \
  -v "$PWD/secrets/restore-age.key:/run/age.key:ro" \
  -v "$PWD/backups:/backups:ro" \
  -v "$PWD/restore-work:/restore-work" \
  ai-buxgalter/backup:RELEASE_SHA \
  python3 /app/backup.py restore \
  --archive /backups/DUMP_FILE --manifest /backups/MANIFEST_FILE \
  --identity /run/age.key --expected-database buxgalter_restore \
  --work-dir /restore-work
```

Image default useri UID 1000; operator boshqa UID ishlatsa `--user UID:GID` qo‘shib, work/identity o‘qish huquqini moslang. Restore butun shifrlangan fayllarni autentifikatsiya qilib, archive xeshini tekshiradi; so‘ng bitta tranzaksiyada import qiladi. Barcha jadval xeshlari, RLS/grant/triggerlar va migratsiya taqqoslanadi. Keyin eski sessiyalar va ishlatilmagan kodlar bekor qilinadi. Vaqtinchalik ochiq dump tozalanadi. `restored_and_verified`dan keyin ham yangi bazani ilovaga ulashdan oldin biznes hisobotlari va rollarni tekshiring. Xato bo‘lsa bazani ajratilgan holatda qoldiring. Private identity ish tugagach serverdan olib tashlanadi.

## PITR, kuzatuv va yangilash

Kunlik logical dump uchun rejalashtirilgan maksimal yo‘qotish oynasi 24 soat; amaliy natija oxirgi muvaffaqiyatli backupga bog‘liq. PITR uchun PostgreSQL provayderida physical base backup + uzluksiz WAL arxivini alohida yoqing va vaqt nuqtasiga tiklashni sinang. Logical `pg_dump` fayli bilan WAL replay qilinmaydi. Maqsadli retention/RPO/RTO biznes bilan belgilanadi, tiklash vaqti haqiqiy hajmda o‘lchanadi. PITR bu paket tomonidan provayderda avtomatik yoqilmaydi.

Health endpointlar, 5xx/latency, `auth_delivery_failed`, disk/RAM, DB ulanishlari, Redis persistence, sertifikat muddati va backup yoshini tashqi monitoring bilan kuzating. JSON loglarda request ID, route, status va davomiylik bor; parol/kod/token yo‘q. `docker compose ... logs --tail 100 backend web edge` va `journalctl -u ai-buxgalter-backup.service` orqali tekshiriladi.

Yangilashda oldingi image’larni saqlang, avval backup/tiklashni tekshiring, keyin yangi tasdiqlangan SHA image’larini yig‘ing, migratsiyani bajaring va servislarni almashtiring. Schema mos bo‘lsa eski image SHA bilan qaytish mumkin. Destruktiv migratsiya bo‘lsa database downgrade’ni taxminan ishlatmang; yangi ajratilgan bazaga restore va nazoratli cutover rejasi ishlatiladi. Redis sessiyalari yo‘qolsa qayta login talab qilinadi; moliyaviy ma’lumot PostgreSQLda qoladi.

Rasmiy manbalar: [PostgreSQL 17 pg_dump](https://www.postgresql.org/docs/17/app-pgdump.html), [PITR va WAL](https://www.postgresql.org/docs/17/continuous-archiving.html), [Caddy automatic HTTPS](https://caddyserver.com/docs/automatic-https).
