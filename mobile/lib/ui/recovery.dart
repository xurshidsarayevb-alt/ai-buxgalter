import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/controller.dart';
import 'app.dart' show field, errorText;

class RecoveryPage extends StatefulWidget {
  const RecoveryPage(this.c, this.server, this.purpose, {super.key});
  final AppController c;
  final String server, purpose;
  @override
  State<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<RecoveryPage> {
  final identifier = TextEditingController(), code = TextEditingController();
  final password = TextEditingController(),
      confirmation = TextEditingController();
  bool sent = false, busy = false, done = false;
  String? error;
  AppController get c => widget.c;
  @override
  void dispose() {
    for (final controller in [identifier, code, password, confirmation]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit(bool requestCode) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    Api? api;
    try {
      api = c.makeApi(widget.server);
      if (!requestCode &&
          widget.purpose == 'RESET' &&
          (password.text.length < 12 || password.text != confirmation.text)) {
        throw const FormatException('PASSWORD_MISMATCH');
      }
      await api.raw(
        'POST',
        requestCode
            ? '/api/v1/auth/challenges'
            : widget.purpose == 'VERIFY'
            ? '/api/v1/auth/verify'
            : '/api/v1/auth/reset-password',
        body: {
          'identifier': identifier.text.trim(),
          if (requestCode)
            'purpose': widget.purpose
          else
            'code': code.text.trim(),
          if (!requestCode && widget.purpose == 'RESET') ...{
            'password': password.text,
            'password_confirmation': confirmation.text,
          },
        },
      );
      if (mounted) {
        setState(() {
          if (requestCode) {
            sent = true;
          } else {
            done = true;
            password.clear();
            confirmation.clear();
            code.clear();
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = errorText(
            c,
            e is ApiError
                ? e.code
                : e is FormatException
                ? e.message
                : 'CONNECTION_FAILED',
          ),
        );
      }
    } finally {
      await api?.close();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.purpose == 'VERIFY'
            ? c.tr('Hisobni tasdiqlash', 'Подтверждение аккаунта')
            : c.tr('Parolni tiklash', 'Восстановление пароля'),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (done) ...[
          const Icon(
            Icons.check_circle_outline,
            size: 48,
            color: Color(0xff087f72),
          ),
          const SizedBox(height: 20),
          Text(
            c.tr(
              'Bajarildi. Endi hisobingizga kiring.',
              'Готово. Теперь войдите в аккаунт.',
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(c.tr('Kirishga qaytish', 'Вернуться ко входу')),
          ),
        ] else ...[
          if (!sent)
            field(
              identifier,
              c.tr('Email yoki telefon', 'Email или телефон'),
              keyboard: TextInputType.emailAddress,
            )
          else ...[
            Text(
              c.tr(
                'Agar hisob va mos aloqa kanali mavjud bo‘lsa, kod yuboriladi. Kod 10 daqiqa amal qiladi.',
                'Если аккаунт и подходящий канал связи существуют, код будет отправлен. Он действует 10 минут.',
              ),
            ),
            const SizedBox(height: 12),
            Text(identifier.text),
            const SizedBox(height: 20),
            TextField(
              controller: code,
              maxLength: 8,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              decoration: InputDecoration(
                labelText: c.tr('8 xonali kod', 'Код из 8 цифр'),
              ),
            ),
            if (widget.purpose == 'RESET') ...[
              const SizedBox(height: 16),
              TextField(
                controller: password,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: c.tr('Yangi parol', 'Новый пароль'),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: confirmation,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: c.tr(
                    'Yangi parolni takrorlang',
                    'Повторите новый пароль',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                c.tr(
                  'Kamida 12 belgi. Barcha eski sessiyalar bekor qilinadi.',
                  'Не менее 12 символов. Все прежние сеансы будут завершены.',
                ),
              ),
            ],
          ],
          const SizedBox(height: 20),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          FilledButton(
            onPressed: busy ? null : () => submit(!sent),
            child: Text(
              sent
                  ? c.tr('Tasdiqlash', 'Подтвердить')
                  : c.tr('Kod yuborish', 'Отправить код'),
            ),
          ),
          if (sent) ...[
            TextButton(
              onPressed: busy ? null : () => submit(true),
              child: Text(
                c.tr('Kodni qayta yuborish', 'Отправить код повторно'),
              ),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      sent = false;
                      error = null;
                      code.clear();
                    }),
              child: Text(c.tr('Manzilni o‘zgartirish', 'Изменить адрес')),
            ),
          ],
        ],
      ],
    ),
  );
}
