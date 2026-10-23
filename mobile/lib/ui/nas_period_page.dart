import 'package:flutter/material.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import '../core/nas_export.dart';
import 'app.dart';
import 'nas_widgets.dart';

class NasPeriodPage extends StatefulWidget {
  const NasPeriodPage(this.c, {super.key});
  final AppController c;
  @override
  State<NasPeriodPage> createState() => _NasPeriodPageState();
}

class _NasPeriodPageState extends State<NasPeriodPage> {
  AppController get c => widget.c;
  final month = TextEditingController(
    text: DateTime(
      DateTime.now().year,
      DateTime.now().month,
      0,
    ).toIso8601String().substring(0, 7),
  );
  final document = TextEditingController(), reason = TextEditingController();
  bool busy = false, reviewed = false;
  Json? preview;
  @override
  void initState() {
    super.initState();
    month.addListener(invalidate);
  }

  void invalidate() {
    if (mounted) {
      setState(() {
        preview = null;
        reviewed = false;
      });
    }
  }

  @override
  void dispose() {
    month.removeListener(invalidate);
    month.dispose();
    document.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> check() async {
    setState(() {
      busy = true;
      preview = null;
      reviewed = false;
    });
    try {
      final value = await c.nas!.periodClosePreview(month.text.trim());
      if (mounted) setState(() => preview = value);
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Oyni tekshirish va yopish')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Hozirgi yopilgan davr: ${c.nasLockedThrough ?? 'yo‘q'}'),
        const Text(
          'Oyni yopish 9xxx natija hisoblarini 9910ga o‘tkazadi va shu sanagacha yozuvlarni qulflaydi. 8710ga o‘tkazish yil yopishida bajariladi. Dekabr uchun Yakunlangan yilni yopish amalini tanlang.',
        ),
        field(month, 'Tugagan oy (YYYY-MM)'),
        FilledButton(
          onPressed: busy ? null : check,
          child: const Text('Oyni tekshirish'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (preview != null) ...[
          const SizedBox(height: 16),
          Text('${preview!['from']} — ${preview!['to']}'),
          for (final e in (preview!['checks'] as Json).entries)
            Text(
              '${nasCheckNames[e.key] ?? e.key}: ${decimalText(BigInt.parse(e.value as String))} UZS',
            ),
          Text('Ko‘rib chiqilmagan qoralamalar: ${preview!['pending']}'),
          for (final code in preview!['blockers'] as List)
            Text(
              nasErrorText(code as String),
              style: const TextStyle(color: Colors.red),
            ),
          ExpansionTile(
            title: const Text('Izohlar va nazorat eslatmalari'),
            children: [
              for (final warning in preview!['warnings'] as List)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(warning as String),
                ),
            ],
          ),
          const Text('Yopishda beriladigan provodkalar'),
          if (entryLines(preview!['entry'] as Json).isEmpty)
            const Text('Yopiladigan natija qoldig‘i yo‘q; davr qulflanadi.')
          else
            nasJournalLines(entryLines(preview!['entry'] as Json)),
          const Text(
            'Amortizatsiya, ish haqi, soliqlar va ishlab chiqarish xarajatlari ushbu tugma bilan avtomatik hisoblanmaydi. Avval tegishli yozuvlarni tayyorlang.',
          ),
          field(document, 'Yopish hujjati raqami'),
          field(reason, 'Yopish asosi / izoh'),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Amortizatsiya, ish haqi, soliq va xarajat taqsimoti yozuvlari tekshirildi yoki ushbu oyga tatbiq etilmaydi.',
            ),
            value: reviewed,
            onChanged: busy ? null : (v) => setState(() => reviewed = v!),
          ),
          FilledButton(
            onPressed:
                busy || !reviewed || (preview!['blockers'] as List).isNotEmpty
                ? null
                : close,
            child: const Text('Yopishni tasdiqlash'),
          ),
        ],
      ],
    ),
  );
  Future<void> close() async {
    final selected = preview!;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Oyni yopish'),
        content: Text(
          '${selected['to']} sanasigacha davr qulflanadi. Yopilgan davrdagi yozuvni tahrirlash yoki teskari yozish bloklanadi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yopish'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try {
      await c.closeNasMonth(
        selected['month'] as String,
        document.text.trim(),
        reason.text.trim(),
        selected['seal'] as String,
        reviewed,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Oy yopildi. Jurnal va qoldiqlar yangilandi.'),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => preview = null);
        showError(context, c, e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
