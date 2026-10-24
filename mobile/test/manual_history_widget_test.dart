import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/ui/forms.dart';
import 'package:ai_buxgalter/ui/nas_activity_page.dart';
import 'package:ai_buxgalter/ui/nas_widgets.dart';

import 'nas_test.dart' as data;
import 'nas_widget_test.dart' as view;
import 'nas_documents_backup_test.dart' as backup;
import 'nas_export_recovery_widget_test.dart' as io;
import 'one_c_widget_test.dart' as previous;
import 'manual_history_test.dart' as business;

class HistoryController extends previous.TrackingController {
  HistoryController(super.db);
  Future<Json>? typeSaved;
  Future<void>? edited, corrected;
  @override
  Future<Json> saveNasOperationType(
    Json data, {
    String? id,
    int? expectedVersion,
  }) => typeSaved = super.saveNasOperationType(
    data,
    id: id,
    expectedVersion: expectedVersion,
  );
  @override
  Future<void> updateNasCatalog(
    String resource,
    String id,
    Json data,
    int version,
  ) => edited = super.updateNasCatalog(resource, id, data, version);
  @override
  Future<void> correctNasManual(Json original, Json entry, String reason) =>
      corrected = super.correctNasManual(original, entry, reason);
  @override
  Future<void> correctNasOperation(
    Json original,
    String kind,
    Json payload,
    String reason,
  ) => corrected = super.correctNasOperation(original, kind, payload, reason);
}

Future<HistoryController> ready({
  bool manual = false,
  bool receipt = false,
  bool receiptPaid = false,
  bool receivable = false,
}) async {
  final f = await data.fixture();
  await data.opening(f);
  if (manual) await f.nas.postManual(business.manual('M1', '50'));
  if (receivable) {
    await f.nas.postManual({
      ...business.manual('M1', '50'),
      'lines': [
        {
          'account': '4010',
          'debit': '50',
          'credit': '0',
          'party_id': 'c',
          'due_date': '2025-02-28',
        },
        {'account': '6990', 'debit': '0', 'credit': '50'},
      ],
    });
  }
  if (receipt) {
    await f.command('STOCK_RECEIPT', {
      ...business.receipt('P1'),
      if (receiptPaid) 'paid_amount': '40',
      if (receiptPaid) 'payment_account_id': 'bank',
    });
  }
  final c = HistoryController(f.db);
  await c.restore();
  c.nas = previous.TrackingStore(c.store!, c.nas!.catalog);
  return c;
}

Future<void> launch(WidgetTester t, Widget page, GlobalKey key) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'ManualUzbek'),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => page),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

Future<void> reason(WidgetTester t, HistoryController c) async {
  await t.pumpAndSettle();
  final dialog = find.byType(AlertDialog);
  await t.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    'Asl hujjat bilan tekshirildi',
  );
  await t.runAsync(() async {
    await t.tap(find.text('OK'));
    await Future<void>.delayed(Duration.zero);
    await c.corrected;
  });
  await t.pump(const Duration(seconds: 1));
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final regular = FontLoader('ManualUzbek')
      ..addFont(rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await regular.load();
    await icons.load();
  });
  testWidgets(
    'paid receipt correction keeps the original payment and bank account',
    (t) async {
      final c = (await t.runAsync(
        () => ready(receipt: true, receiptPaid: true),
      ))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(
        t,
        NasDocumentPage(c, c.nasJournal.last['id'] as String),
        key,
      );
      await view.show(t, find.text('Hujjatni tahrirlash'));
      await t.tap(find.text('Hujjatni tahrirlash'));
      await t.pumpAndSettle();
      await view.enter(t, 'Miqdor · 1', '20');
      await view.enter(t, 'Asos hujjati raqami', 'PAID-P2');
      final paid = view.textField('Shu hujjatda to‘langan summa (UZS)');
      await view.show(t, paid);
      expect(t.widget<TextField>(paid).controller!.text, '40');
      await view.show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.pump();
      await io.settleIO(
        t,
        () => find.text('Ma’lumotlarni tekshirdim').evaluate().isNotEmpty,
      );
      await view.show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.tap(find.text('Tasdiqlash'));
      await reason(t, c);
      expect(
        c
            .rows('accounts')
            .firstWhere((a) => a['id'] == 'bank')['current_balance'],
        '960.00',
      );
      expect(c.rows('debts').single['remaining_amount'], '184.00');
      expect(c.rows('stocks').single['quantity'], '20.000000');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'receipt cost components are entered and reviewed on a narrow screen',
    (t) async {
      final c = (await t.runAsync(ready))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(t, OperationForm(c, 'STOCK_RECEIPT'), key);
      await previous.choose(t, 'Ombor', 'Ombor');
      await previous.choose(t, 'Xarid qatori 1', 'Tovar');
      await view.enter(t, 'Miqdor · 1', '10');
      await view.enter(t, 'Birlik narxi (UZS) · 1', '11.2');
      await view.show(t, find.text('Xarid chegirmasi va qo‘shimcha xarajat'));
      await t.tap(find.text('Xarid chegirmasi va qo‘shimcha xarajat'));
      await t.pumpAndSettle();
      await view.enter(t, 'Xarid chegirmasi (UZS)', '11.2');
      await view.enter(t, 'Qo‘shimcha xarid xarajati (UZS)', '22.4');
      await view.enter(t, 'Sabab', 'Shu hujjatdagi transport');
      await view.enter(t, 'Hujjat sanasi (YYYY-MM-DD)', '2025-02-10');
      await view.enter(t, 'Asos hujjati raqami', 'COST-P1');
      await previous.choose(t, 'Yetkazib beruvchi', 'Yetkazuvchi');
      await view.show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
        await (c.nas! as previous.TrackingStore).quoted;
      });
      await t.pumpAndSettle();
      await view.show(t, find.text('Tannarx va narx hisob-kitobi'));
      await t.tap(find.text('Tannarx va narx hisob-kitobi'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Omborga kirgan tannarx: 123.20 UZS'));
      expect(find.text('Omborga kirgan tannarx: 123.20 UZS'), findsOneWidget);
      await view.capture(t, key, 'accounting-audit/purchase-cost');
      await view.show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Tasdiqlash'));
        await c.submitted;
      });
      await t.pumpAndSettle();
      expect(c.rows('stocks').single['value'], '123.20');
      expect(c.rows('debts').single['remaining_amount'], '123.20');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'sale price explanation distinguishes revenue gross profit and net profit',
    (t) async {
      final key = GlobalKey();
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: ThemeData(fontFamily: 'ManualUzbek'),
            home: Scaffold(
              body: ListView(
                children: [
                  NasCostPanel({
                    'origin_kind': 'SALE',
                    'lines': <Json>[
                      {'account': '4010', 'debit': '112', 'credit': '0'},
                      {'account': '9020', 'debit': '0', 'credit': '100'},
                      {
                        'account': '6410',
                        'debit': '0',
                        'credit': '12',
                        'tax_type': 'VAT',
                      },
                      {'account': '9120', 'debit': '70', 'credit': '0'},
                      {'account': '2910', 'debit': '0', 'credit': '70'},
                    ],
                  }),
                ],
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Tannarx va narx hisob-kitobi'));
      await t.pumpAndSettle();
      expect(find.text('Hujjat jami: 112.00 UZS'), findsOneWidget);
      expect(find.text('QQSsiz sof tushum: 100.00 UZS'), findsOneWidget);
      expect(find.text('Sotilgan zaxira tannarxi: 70.00 UZS'), findsOneWidget);
      expect(find.text('Yalpi foyda / zarar: 30.00 UZS'), findsOneWidget);
      await view.capture(t, key, 'accounting-audit/sale-price');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'manual correction can clear an optional due date without retaining old debt metadata',
    (t) async {
      final c = (await t.runAsync(() => ready(receivable: true)))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(t, NasDocumentPage(c, 'M1'), key);
      await view.show(t, find.text('Hujjatni tahrirlash'));
      await t.tap(find.text('Hujjatni tahrirlash'));
      await t.pumpAndSettle();
      await view.enter(t, 'Asos hujjati raqami', 'M2');
      await view.enter(t, 'To‘lov muddati YYYY-MM-DD (ixtiyoriy)', '');
      await view.show(t, find.text('Provodkani ko‘rish'));
      await t.tap(find.text('Provodkani ko‘rish'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.tap(find.text('Tasdiqlash'));
      await reason(t, c);
      expect(c.rows('debts').single['due_date'], isNull);
      expect(c.rows('debts').single['document'], 'M2');
      expect(
        c.nasJournal.firstWhere((e) => e['id'] == 'M1')['lines'][0]['due_date'],
        '2025-02-28',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'custom expense meaning fills the expense field and keeps user-entered wording',
    (t) async {
      final c = (await t.runAsync(ready))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await t.runAsync(
        () => c.saveNasOperationType({
          'name': 'Transport xarajati',
          'description': 'Transport shartnomasi',
          'base_kind': 'EXPENSE',
        }),
      );
      await launch(t, OperationForm(c, 'EXPENSE'), key);
      await previous.choose(
        t,
        'Operatsiya turi (ixtiyoriy)',
        'Transport xarajati',
      );
      await view.show(t, view.textField('Xarajat izohi'));
      expect(
        t.widget<TextField>(view.textField('Xarajat izohi')).controller!.text,
        'Transport shartnomasi',
      );
      await view.enter(t, 'Xarajat izohi', 'O‘zim kiritgan mazmun');
      await t.drag(find.byType(ListView), const Offset(0, 1500));
      await t.pumpAndSettle();
      await previous.choose(t, 'Operatsiya turi (ixtiyoriy)', 'Standart nom');
      await previous.choose(
        t,
        'Operatsiya turi (ixtiyoriy)',
        'Transport xarajati',
      );
      await view.show(t, view.textField('Xarajat izohi'));
      expect(
        t.widget<TextField>(view.textField('Xarajat izohi')).controller!.text,
        'O‘zim kiritgan mazmun',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'create operation type from receipt picker and post named invoice on narrow screen',
    (t) async {
      final c = (await t.runAsync(ready))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(t, OperationForm(c, 'STOCK_RECEIPT'), key);
      await view.show(t, find.text('Operatsiya turi qo‘shish / tahrirlash'));
      await t.tap(find.text('Operatsiya turi qo‘shish / tahrirlash'));
      await t.pumpAndSettle();
      await t.tap(find.text('Yangi operatsiya turi'));
      await t.pumpAndSettle();
      await view.enter(t, 'Operatsiya turi nomi', 'Xomashyo xaridi');
      await view.enter(
        t,
        'Tur mazmuni / odatiy izoh',
        'Shartnoma bo‘yicha xarid',
      );
      await view.show(t, find.text('Turni saqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Turni saqlash'));
        await c.typeSaved;
      });
      await t.pumpAndSettle();
      expect(find.text('Xomashyo xaridi'), findsOneWidget);
      await view.show(t, find.text('Xomashyo xaridi'));
      await view.capture(t, key, 'manual-history/type-picker');
      await previous.choose(t, 'Ombor', 'Ombor');
      await previous.choose(t, 'Xarid qatori 1', 'Tovar');
      await view.enter(t, 'Miqdor · 1', '10');
      await view.enter(t, 'Birlik narxi (UZS) · 1', '11.2');
      await view.enter(t, 'Hujjat sanasi (YYYY-MM-DD)', '2025-02-10');
      await view.enter(t, 'Asos hujjati raqami', 'TYPE-P1');
      await previous.choose(t, 'Yetkazib beruvchi', 'Yetkazuvchi');
      await view.show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
        await (c.nas! as previous.TrackingStore).quoted;
      });
      await t.pumpAndSettle();
      await view.show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Tasdiqlash'));
        await c.submitted;
      });
      await t.pumpAndSettle();
      expect(c.nasJournal.last['operation_type_name'], 'Xomashyo xaridi');
      expect(c.rows('stocks').single['quantity'], '10.000000');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'history opens current catalog record and preserves repeated versions after edits',
    (t) async {
      final c = (await t.runAsync(ready))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await t.runAsync(
        () => c.createCatalog('customers', {
          'name': 'Eski mijoz',
          'phone': '111',
        }),
      );
      await launch(t, NasActivityPage(c), key);
      await t.enterText(view.textField('Tarixdan qidirish'), 'Eski mijoz');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Eski mijoz'));
      await t.pumpAndSettle();
      await view.enter(t, 'Nomi', 'Yangi mijoz');
      await view.enter(t, 'Telefon', '222');
      await view.show(t, find.text('O‘zgarishlarni saqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('O‘zgarishlarni saqlash'));
        await c.edited;
      });
      await t.pumpAndSettle();
      expect(
        c.nasHistory.where((e) => e['resource'] == 'customers'),
        hasLength(2),
      );
      await t.tap(find.widgetWithText(ListTile, 'Eski mijoz'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(view.textField('Nomi')).controller!.text,
        'Yangi mijoz',
      );
      await view.capture(t, key, 'manual-history/catalog-edit');
      await view.enter(t, 'Telefon', '333');
      await view.show(t, find.text('O‘zgarishlarni saqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('O‘zgarishlarni saqlash'));
        await c.edited;
      });
      await t.pumpAndSettle();
      expect(
        c.nasHistory.where((e) => e['resource'] == 'customers'),
        hasLength(3),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'manual document correction is available through history and links both original and replacement',
    (t) async {
      final c = (await t.runAsync(() => ready(manual: true)))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(t, NasActivityPage(c), key);
      await t.enterText(view.textField('Tarixdan qidirish'), 'M1');
      await t.pumpAndSettle();
      await t.tap(find.textContaining('M1 · Boshqaruv xarajati'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Hujjatni tahrirlash'));
      await t.tap(find.text('Hujjatni tahrirlash'));
      await t.pumpAndSettle();
      await view.enter(t, 'Asos hujjati raqami', 'M2');
      final debit = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == 'Debet (UZS)' &&
            w.controller?.text == '50',
      );
      await view.show(t, debit);
      await t.enterText(debit, '90');
      final credit = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == 'Kredit (UZS)' &&
            w.controller?.text == '50',
      );
      await view.show(t, credit);
      await t.enterText(credit, '90');
      await view.show(t, find.text('Provodkani ko‘rish'));
      await t.tap(find.text('Provodkani ko‘rish'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Tasdiqlash'));
      await t.tap(find.text('Tasdiqlash'));
      await reason(t, c);
      expect(c.nasJournal.last['document'], 'M2');
      expect(c.nasJournal.last['correction_of'], 'M1');
      await view.show(t, find.text('Tuzatilgan hujjat: M2'));
      await t.tap(find.text('Tuzatilgan hujjat: M2'));
      await t.pumpAndSettle();
      expect(find.text('Hujjat · M2'), findsOneWidget);
      await view.capture(t, key, 'manual-history/corrected-document');
      await view.show(t, find.text('Tahrirdan oldingi hujjatni ochish'));
      await t.tap(find.text('Tahrirdan oldingi hujjatni ochish'));
      await t.pumpAndSettle();
      expect(find.text('Hujjat · M1'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'receipt can be edited from history after a rollback-only preview',
    (t) async {
      final c = (await t.runAsync(() => ready(receipt: true)))!;
      addTearDown(() => backup.closeController(c));
      final key = GlobalKey();
      await launch(t, NasActivityPage(c), key);
      await t.enterText(view.textField('Tarixdan qidirish'), 'P1');
      await t.pumpAndSettle();
      await t.tap(find.text('P1 · Xarid'));
      await t.pumpAndSettle();
      await view.show(t, find.text('Hujjatni tahrirlash'));
      await t.tap(find.text('Hujjatni tahrirlash'));
      await t.pumpAndSettle();
      await view.enter(t, 'Miqdor · 1', '20');
      await view.enter(t, 'Asos hujjati raqami', 'P2');
      await view.show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.pump();
      await io.settleIO(
        t,
        () => find.text('Ma’lumotlarni tekshirdim').evaluate().isNotEmpty,
      );
      expect(c.rows('stocks').single['quantity'], '10.000000');
      await view.show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tasdiqlash'));
      await reason(t, c);
      expect(c.rows('stocks').single['quantity'], '20.000000');
      expect(c.nasJournal.last['correction_of'], isNotEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
