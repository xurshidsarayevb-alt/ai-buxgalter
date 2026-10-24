import 'dart:async';

import 'package:flutter/material.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas_backup.dart';
import '../core/nas_files.dart';
import '../core/nas_recovery.dart';
import 'app.dart';

class NasBackupPanel extends StatefulWidget {
  const NasBackupPanel(this.c, {super.key});
  final AppController c;
  @override
  State<NasBackupPanel> createState() => _NasBackupPanelState();
}

class _NasBackupPanelState extends State<NasBackupPanel> {
  AppController get c => widget.c;
  bool busy = false, reviewing = false;
  List<Json> copies = [];
  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    final rows = await c.backups?.list() ?? <Json>[];
    if (mounted) setState(() => copies = rows);
  }

  String time(String? value) => value == null
      ? 'hali yo‘q'
      : DateTime.tryParse(value)?.toLocal().toString().split('.').first ??
            value;
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      await refresh();
    } catch (error) {
      if (mounted) showError(context, c, nasFileError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<T?> review<T>(WidgetBuilder builder) async {
    if (!mounted) return null;
    setState(() => reviewing = true);
    try {
      return await showDialog<T>(context: context, builder: builder);
    } finally {
      if (mounted) setState(() => reviewing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'To‘liq zaxira jurnal, hisob siyosati, ma’lumotnomalar, operatsiya tarixi va yopilgan davrlarni saqlaydi. PDF, Word va Excel fayllari tiklash uchun zaxira emas.',
        ),
        const SizedBox(height: 12),
        if (busy && !reviewing) const LinearProgressIndicator(),
        Text('Oxirgi ichki nusxa: ${time(c.backups?.lastLocal)}'),
        Text('Oxirgi tashqi nusxa: ${time(c.backups?.lastExternal)}'),
        Text('Oxirgi qo‘lda saqlash: ${time(c.backups?.lastExport)}'),
        if (c.backupWarning != null || c.backups?.lastError != null)
          const Text(
            'Avtomatik nusxa yaratilmadi. Alohida faylga nusxa saqlang va qayta urinib ko‘ring.',
            style: TextStyle(color: Colors.red),
          ),
        if (c.backups?.externalError != null)
          const Text(
            'Tashqi jildga yozib bo‘lmadi. Jildni qayta tanlang; ichki nusxa alohida saqlanadi.',
            style: TextStyle(color: Colors.red),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy || c.nas == null
              ? null
              : () => run(() => export(encrypted: true)),
          icon: const Icon(Icons.lock_outline),
          label: const Text('Parolli zaxirani faylga saqlash'),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(open),
          icon: const Icon(Icons.restore),
          label: const Text('Zaxira faylidan tiklash'),
        ),
        const Text(
          'Ilova ma’lumotlari o‘chirilgan yoki ilova qayta o‘rnatilgan bo‘lsa, oldin alohida jildga saqlangan faylni tanlang. Parolli nusxa uchun o‘sha parol kerak.',
        ),
        ExpansionTile(
          title: const Text('Avtomatik nusxalar'),
          children: [
            const Text(
              'Ilova ishlayotganida o‘zgarishlardan keyin qurilmada 14 ta shifrlangan nusxa saqlanadi. Ilova xotirasi tozalansa bu ichki nusxalar ham o‘chadi.',
            ),
            OutlinedButton(
              onPressed: busy || c.backups == null || c.nas == null
                  ? null
                  : () => run(() async {
                      await c.backups!.capture(force: true);
                      if (c.backups!.lastError != null) {
                        throw const FormatException('NAS_BACKUP_IO');
                      }
                      await c.recordNasActivity(
                        'BACKUP',
                        'backup',
                        'copies',
                        'Qo‘lda ichki zaxira yaratildi',
                      );
                      message(
                        c.backups!.externalError == null
                            ? 'Nusxa tekshirildi va saqlandi.'
                            : 'Ichki nusxa saqlandi; tashqi jildga yozilmadi.',
                      );
                    }),
              child: const Text('Hozir avtomatik nusxa yaratish'),
            ),
            for (final row in copies)
              ListTile(
                title: Text(time(row['created_at'] as String)),
                subtitle: Text(
                  '${((row['bytes'] as int) / 1024).toStringAsFixed(1)} KiB · ichki shifrlangan nusxa',
                ),
                trailing: const Icon(Icons.restore),
                onTap: busy
                    ? null
                    : () => run(
                        () async => restore(
                          await c.backups!.read(row['name'] as String),
                        ),
                      ),
              ),
            if (copies.isEmpty) const Text('Hozircha ichki nusxa yo‘q.'),
          ],
        ),
        ExpansionTile(
          title: const Text('Tashqi jildga kunlik zaxira'),
          subtitle: Text(
            c.backups?.externalEnabled == true
                ? 'Yoqilgan'
                : 'Jild tanlanmagan',
          ),
          children: [
            const Text(
              'Jild tanlansa, ilova ishlayotgan paytda kuniga bir marta parolli nusxa yoziladi. Ilova yopiq paytda fon xizmati ishlamaydi. Tashqi fayllar avtomatik o‘chirilmaydi. Parolni eslab qoling.',
            ),
            OutlinedButton.icon(
              onPressed: busy || c.nas == null || c.backups == null
                  ? null
                  : () => run(configure),
              icon: const Icon(Icons.folder_open),
              label: const Text('Tashqi jild va parolni tanlash'),
            ),
            if (c.backups?.externalEnabled == true)
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await c.backups!.disableExternal();
                        await c.recordNasActivity(
                          'BACKUP',
                          'backup',
                          'external',
                          'Tashqi nusxalash o‘chirildi',
                        );
                        message(
                          'Kelgusi tashqi nusxalash o‘chirildi. Oldingi fayllar saqlandi.',
                        );
                      }),
                child: const Text('Tashqi nusxalashni o‘chirish'),
              ),
          ],
        ),
        ExpansionTile(
          title: const Text('JSON va oldingi ish joyi'),
          children: [
            const Text(
              'Parolsiz JSON nusxada moliyaviy ma’lumotlar ochiq matnda bo‘ladi. Uni ehtiyot saqlang. Eski 0.12 JSON nusxalari ham tiklanadi. Fayl chegarasi 64 MiB.',
            ),
            OutlinedButton(
              onPressed: busy || c.nas == null
                  ? null
                  : () => run(() => export(encrypted: false)),
              child: const Text('JSON nusxani saqlash (parolsiz)'),
            ),
            if (c.hasPreviousWorkspace)
              OutlinedButton(
                onPressed: busy ? null : () => run(previous),
                child: const Text('Oldingi ish joyiga qaytish'),
              ),
          ],
        ),
      ],
    ),
  );
  Future<void> export({required bool encrypted}) async {
    String? password;
    if (encrypted) {
      password = await review<String>(
        (_) => const _BackupPasswordDialog(create: true),
      );
      if (password == null || !mounted) return;
    }
    final snapshot = await c.nas!.exportSnapshot();
    final secret = password;
    final bytes = await NasBackupCodec.encodeIsolated(
      snapshot,
      password: secret,
    );
    if (!mounted) return;
    final date = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '-');
    final saved = await const NasFiles().save(
      'AI-Buxgalter-$date.${encrypted ? 'aib' : 'json'}',
      encrypted ? 'application/octet-stream' : 'application/json',
      bytes,
    );
    if (saved) {
      await c.backups?.exported();
      await c.recordNasActivity(
        'BACKUP',
        'backup',
        'export',
        'To‘liq zaxira faylga saqlandi',
        after: {'format': encrypted ? 'aib' : 'json'},
      );
      message('To‘liq zaxira faylga saqlandi.');
    } else {
      message('Saqlash bekor qilindi.');
    }
  }

  Future<void> open() async {
    final bytes = await const NasFiles().open();
    if (bytes == null || !mounted) return;
    String? password;
    if (NasBackupCodec.needsPassword(bytes)) {
      password = await review<String>(
        (_) => const _BackupPasswordDialog(create: false),
      );
      if (password == null || !mounted) return;
    }
    final secret = password;
    final snapshot = await NasBackupCodec.decodeIsolated(
      bytes,
      password: secret,
    );
    await restore(snapshot);
  }

  Future<void> restore(Json snapshot) async {
    NasRestoreCandidate? candidate;
    try {
      candidate = await c.prepareNasRestore(snapshot);
      if (!mounted) return;
      final info = candidate.summary;
      final accepted = await review<bool>(
        (ctx) => AlertDialog(
          title: const Text('Tekshirilgan zaxirani tiklash'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${info['organization']}\nNusxa sanasi: ${info['created_at']}\nJurnal: ${info['journal']}\nSiyosat: ${info['policies']}\nMahsulot: ${info['products']}\nPul hisobi: ${info['accounts']}\nOperatsiya tarixi: ${info['history']}\nBalansdan tashqari: ${info['offbalance']}\nYopilgan davr: ${info['closed_through'] ?? 'yo‘q'}',
                ),
                const SizedBox(height: 12),
                for (final balance in info['cash_balances'] as List)
                  Text(balance as String),
                const SizedBox(height: 12),
                const Text(
                  'Fayl, hisoblar, jurnal zanjiri va qayta hisoblangan qoldiqlar tekshirildi. Nusxa yangi ish joyiga yoziladi. Joriy hisob alohida saqlanadi; keyin oldingi ish joyiga qaytish mumkin.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Bekor'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yangi ish joyiga tiklash'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      await c.activateNasRestore(candidate);
      message('Zaxira tekshirildi va tiklandi.');
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } finally {
      if (candidate != null && !candidate.activated) {
        await c.cancelNasRestore(candidate);
      }
    }
  }

  Future<void> configure() async {
    final folder = await const NasFiles().chooseFolder();
    if (folder == null || !mounted) return;
    final password = await review<String>(
      (_) => const _BackupPasswordDialog(create: true),
    );
    if (password == null || !mounted) return;
    await c.backups!.configureExternal(folder, password);
    if (c.backups!.externalError != null) {
      throw const FormatException('NAS_BACKUP_EXTERNAL');
    }
    await c.recordNasActivity(
      'BACKUP',
      'backup',
      'external',
      'Tashqi nusxalash yoqildi',
    );
    message('Tashqi jildga parolli nusxalash yoqildi.');
  }

  Future<void> previous() async {
    final ok = await review<bool>(
      (ctx) => AlertDialog(
        title: const Text('Oldingi ish joyi'),
        content: const Text(
          'Oldingi ma’lumotlar ochiladi. Hozirgi ish joyi ham alohida saqlanadi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Qaytish'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await c.previousNasWorkspace();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.create});
  final bool create;
  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final password = TextEditingController(),
      confirmation = TextEditingController();
  bool visible = false;
  String? error;
  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  void submit() {
    if (password.text.runes.length < 8) {
      setState(() => error = 'Kamida 8 belgi kiriting.');
      return;
    }
    if (widget.create && password.text != confirmation.text) {
      setState(() => error = 'Parollar bir xil emas.');
      return;
    }
    Navigator.pop(context, password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.create ? 'Zaxira fayli paroli' : 'Zaxirani ochish paroli',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Bu faqat zaxira fayli uchun. Ilova login yoki server talab qilmaydi.',
          ),
          TextField(
            controller: password,
            autofocus: true,
            obscureText: !visible,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Zaxira paroli',
              errorText: error,
              suffixIcon: IconButton(
                tooltip: 'Parolni ko‘rsatish',
                onPressed: () => setState(() => visible = !visible),
                icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
              ),
            ),
          ),
          if (widget.create)
            TextField(
              controller: confirmation,
              obscureText: !visible,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Parolni takrorlang',
              ),
            ),
          if (widget.create)
            const Text(
              'Parolni xavfsiz joyda saqlang. Uni unutganda parolli faylni tiklab bo‘lmaydi.',
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Bekor'),
      ),
      FilledButton(onPressed: submit, child: const Text('Davom etish')),
    ],
  );
}
