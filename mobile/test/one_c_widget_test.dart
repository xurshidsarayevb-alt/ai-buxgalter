import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/nas_store.dart';
import 'package:ai_buxgalter/core/store.dart';
import 'package:ai_buxgalter/ui/forms.dart';
import 'package:ai_buxgalter/ui/nas_analysis_page.dart';
import 'package:ai_buxgalter/ui/nas_period_page.dart';

import 'nas_test.dart' as data;
import 'nas_documents_backup_test.dart' as backup;
import 'nas_widget_test.dart' as view;
import 'one_c_workflows_test.dart' as workflows;

class TrackingStore extends NasStore {
  TrackingStore(super.db, super.catalog);
  Future<Json>? quoted, checking;
  @override
  Future<Json> proposal(String kind, Json payload, {String? id}) =>
      quoted = super.proposal(kind, payload, id: id);
  @override
  Future<Json> periodClosePreview(String month) =>
      checking = super.periodClosePreview(month);
}

class TrackingController extends AppController {
  TrackingController(OfflineStore db)
    : super(backup.NoAccount(), localOnly: true, storeOpener: (_) async => db);
  Future<void>? submitted, closed;
  @override
  Future<void> enqueue(
    String kind,
    Json payload, {
    String? resolves,
    String? reason,
  }) => submitted = super.enqueue(
    kind,
    payload,
    resolves: resolves,
    reason: reason,
  );
  @override
  Future<void> closeNasMonth(
    String month,
    String document,
    String reason,
    String expectedSeal,
    bool reviewed,
  ) => closed = super.closeNasMonth(
    month,
    document,
    reason,
    expectedSeal,
    reviewed,
  );
}

Future<TrackingController> ready({bool sale = false}) async {
  final f = await data.fixture();
  await data.opening(f);
  await workflows.extraProducts(f);
  if (sale) {
    await data.purchase(f);
    await data.sale(f);
  }
  final c = TrackingController(f.db);
  await c.restore();
  c.nas = TrackingStore(c.store!, c.nas!.catalog);
  return c;
}

Future<void> launch(WidgetTester t, Widget page) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

Future<void> choose(WidgetTester t, String label, String value) async {
  final finder = find.ancestor(
    of: find.text(label),
    matching: find.byType(DropdownButtonFormField<String>),
  );
  await view.show(t, finder);
  await t.tap(finder);
  await t.pumpAndSettle();
  await t.tap(find.text(value).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'multi-line receipt UI posts exact VAT stocks and supplier debt on narrow screen',
    (t) async {
      final c = (await t.runAsync(ready))!;
      addTearDown(() => backup.closeController(c));
      await launch(t, OperationForm(c, 'STOCK_RECEIPT'));
      await choose(t, 'Ombor', 'Ombor');
      await choose(t, 'Xarid qatori 1', 'm');
      await view.enter(t, 'Miqdor · 1', '2');
      await view.enter(t, 'Birlik narxi (UZS) · 1', '5.6');
      await view.show(t, find.text('Xarid qatori qo‘shish'));
      await t.tap(find.text('Xarid qatori qo‘shish'));
      await t.pumpAndSettle();
      await choose(t, 'Xarid qatori 2', 'Tovar');
      await view.enter(t, 'Miqdor · 2', '1');
      await view.enter(t, 'Birlik narxi (UZS) · 2', '11.2');
      await view.enter(t, 'Sabab', 'Ikki turdagi xarid');
      await view.enter(t, 'Hujjat sanasi (YYYY-MM-DD)', '2025-02-10');
      await view.enter(t, 'Asos hujjati raqami', 'UI-MIX');
      await choose(
        t,
        'Xariddagi QQSni hisobga olish',
        'Huquq tekshirildi — 4410ga ajratish',
      );
      await view.enter(
        t,
        'QQS imtiyozi yoki hisobga olishning asosi (zarur bo‘lsa)',
        'EHF tekshirildi',
      );
      await choose(t, 'Yetkazib beruvchi', 'Yetkazuvchi');
      await view.show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
        await (c.nas! as TrackingStore).quoted;
      });
      await t.pumpAndSettle();
      expect(find.text('Hujjat jami: 22.40 UZS'), findsOneWidget);
      await view.show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Tasdiqlash'));
        await c.submitted;
      });
      await t.pumpAndSettle();
      expect(c.nasJournal, hasLength(2));
      expect(c.rows('stocks').map((s) => s['value']), everyElement('10.00'));
      expect(c.rows('debts').single['remaining_amount'], '22.40');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'account card supports grouped party balances and incomplete date edits',
    (t) async {
      final c = (await t.runAsync(() => ready(sale: true)))!;
      addTearDown(() => backup.closeController(c));
      await launch(t, NasAnalysisPage(c, account: '4010'));
      await view.enter(t, 'Davr oxiri (YYYY-MM-DD)', 'bad');
      await choose(t, 'Analitika turi', 'Kontragent');
      expect(t.takeException(), isNull);
      await view.enter(t, 'Davr boshi (YYYY-MM-DD)', '2025-02-01');
      await view.enter(t, 'Davr oxiri (YYYY-MM-DD)', '2025-02-28');
      await view.show(t, find.text('Analitika bo‘yicha aylanma-saldo'));
      await t.tap(find.text('Analitika bo‘yicha aylanma-saldo'));
      await view.show(t, find.text('Kartani hisoblash'));
      await t.tap(find.text('Kartani hisoblash'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Mijoz · c'));
      expect(find.text('Mijoz · c'), findsOneWidget);
      expect(find.text('360.00'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reviewed month closing UI locks period after concrete confirmation',
    (t) async {
      final c = (await t.runAsync(() => ready(sale: true)))!;
      addTearDown(() => backup.closeController(c));
      await launch(t, NasPeriodPage(c));
      await view.enter(t, 'Tugagan oy (YYYY-MM)', '2025-02');
      await t.runAsync(() async {
        await t.tap(find.text('Oyni tekshirish'));
        await (c.nas! as TrackingStore).checking;
      });
      await t.pumpAndSettle();
      await view.enter(t, 'Yopish hujjati raqami', 'UI-CLOSE');
      await view.enter(
        t,
        'Yopish asosi / izoh',
        'Oy hisoblari ko‘rib chiqildi',
      );
      await view.show(t, find.text('Yopishni tasdiqlash'));
      final confirm = find.ancestor(
        of: find.text('Yopishni tasdiqlash'),
        matching: find.byType(FilledButton),
      );
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      await view.show(t, find.byType(CheckboxListTile));
      await t.tap(find.byType(CheckboxListTile));
      await t.pumpAndSettle();
      await view.show(t, confirm);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(find.text('Oyni yopish'), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.text('Yopish'));
        await Future<void>.delayed(Duration.zero);
        await c.closed;
      });
      await t.pumpAndSettle();
      expect(c.nasLockedThrough, '2025-02-28');
      expect(c.nasJournal.last['origin_kind'], 'MONTH_CLOSE');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
