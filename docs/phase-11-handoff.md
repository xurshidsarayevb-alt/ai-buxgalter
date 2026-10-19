# 11-bosqich — hisobni tasdiqlash, tiklash va xavfsizlik

14.10.2026 dagi tekshirilgan dastur: `affd1424accfc76a88df87bf4948e6297c2b8e3c`.
[Backend sinovi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38539313662): 324 test, 53 haqiqiy HTTP tekshiruvi, 95.62% line va 86.92% branch coverage.
[Veb sinovi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38539313678): 9 unit test va 6 brauzer ssenariysi.
[Android sinovi](https://github.com/xurshidsarayevb-alt/ai-buxgalter/actions/runs/38539313634): format/analyze, 14 test va debug APK yig‘ilishi o‘tdi.

## Foydalanuvchi oqimi

O‘zbekcha va ruscha kirish ekranlarida hisobni tasdiqlash hamda parolni tiklash mavjud. Ro‘yxatdan o‘tgandan keyin foydalanuvchi telefon yoki emailiga kod so‘raydi. Productionda tasdiqlanmagan hisob tizimga kirmaydi. Parolni tiklash uchun aynan shu aloqa kanali oldindan tasdiqlangan bo‘lishi kerak. Tiklash tugagach qayta kiriladi; eski sessiyalar bekor qilinadi. Mobil ilovada ham shu oqim ishlaydi.

## API va migratsiya

`0009_auth_recovery` migratsiyasi foydalanuvchining alohida email/telefon tasdig‘ini, bir martalik kodlarni va auth audit hodisalarini qo‘shadi. Oldin yaratilgan hisoblar ham productionga kirishdan oldin tasdiqlanadi. API prefiksi `/api/v1`:

| So‘rov | Vazifa |
| --- | --- |
| `POST /auth/challenges` | `identifier`, `purpose: VERIFY yoki RESET`; 202 javob |
| `POST /auth/verify` | `identifier`, `code`; kanalni tasdiqlash |
| `POST /auth/reset-password` | `identifier`, `code`, `password`, `password_confirmation`; parolni yangilash |

8 raqamli kod 10 daqiqa amal qiladi, ko‘pi bilan 5 marta tekshiriladi. Bazada kodning HMAC xeshi saqlanadi. Qayta so‘rash oralig‘i kamida 60 soniya, bir identifier uchun soatiga 5 so‘rov. IP va identifier bo‘yicha umumiy auth cheklovi ham ishlaydi. Mavjud bo‘lmagan hisob uchun ham bir xil 202 javob qaytadi. Kod, parol, token va provayder javobi logga yozilmaydi.

Reset 12–128 belgili, ikki marta bir xil kiritilgan parolni talab qiladi. Barcha sessiyalar va qolgan kodlar bitta tranzaksiyada bekor qilinadi. Tasdiqlangan kanallarga parol o‘zgargani haqida xabar yuboriladi. Kod bilan avtomatik login bo‘lmaydi. Audit append-only va FORCE RLS bilan himoyalangan. Login/refresh/reset bir xil user lock tartibidan foydalanadi.

## Xabar yetkazish adapteri

Productionda `AUTH_REQUIRE_VERIFICATION=true`, `AUTH_DELIVERY_PROVIDER=webhook`, qat’iy HTTPS `AUTH_DELIVERY_URL` va alohida 32+ belgili `AUTH_DELIVERY_KEY` kerak. Server adapterga Bearer kalit bilan JSON yuboradi:

```json
{"recipient":"user@example.com","channel":"email","purpose":"VERIFY","code":"12345678","expires_in":600}
```

`channel` email yoki sms; `purpose` VERIFY, RESET yoki PASSWORD_CHANGED. Oxirgi turda `code` va `expires_in` null. Adapter 2xx qaytaradi, autentifikatsiyani tekshiradi va tegishli provayder orqali yetkazadi. Testda faqat sun’iy sender ishlatilgan; haqiqiy email/SMS jo‘natilmagan.

Yetkazish javobdan keyin background vazifa sifatida bajariladi: timeout 5 soniya, redirect va muhit proxy sozlamalari o‘chirilgan. Jarayon qayta ishga tushsa yuborilmagan xabar yo‘qolishi mumkin; foydalanuvchi kodni qayta so‘raydi. Bu navbatli, kafolatli xabar yetkazish xizmati emas. Operatsion kuzatuv `auth_delivery_failed` hodisasini tekshirishi kerak.

## Parallel so‘rov tekshiruvi va chegaralar

CI 8 worker bilan bir moliyaviy operatsiyaning 24 takroriy so‘rovini yubordi: hammasi muvaffaqiyatli, moliyaviy ta’sir aynan bir marta. Shu yugurishda p50 282.78 ms, p95 501.70 ms bo‘ldi. Bu izolyatsiyalangan CI natijasi; haqiqiy server sig‘imini tasdiqlamaydi.

Android fayli test uchun debug APK; release imzosi va iOS tarqatish sertifikati kiritilmagan. Hisobot, AI va OCR ekranlari vebda mavjud. Mobil offline qoldiqlar, tasdiqlangan navbat va sinxronlash chegaralari [mobil qo‘llanmada](../mobile/README.md). Public serverga joylashtirish [12-bosqich qo‘llanmasi](phase-12-deployment.md) bo‘yicha bajariladi.
