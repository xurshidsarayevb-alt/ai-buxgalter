import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/nas_store.dart';
import 'package:ai_buxgalter/core/store.dart';
import 'package:ai_buxgalter/main.dart';
import 'package:ai_buxgalter/ui/forms.dart';
import 'package:ai_buxgalter/ui/nas_accounting.dart';
import 'package:ai_buxgalter/ui/nas_widgets.dart';

import 'nas_test.dart' as data;

class _NoVault implements TokenVault {
  @override
  Future<Json?> readSession() async => throw StateError('No account');
  @override
  Future<void> writeSession(Json? value) async =>
      throw StateError('No account');
}

class _Controller extends AppController {
  _Controller()
    : super(
        _NoVault(),
        localOnly: true,
        storeOpener: (i) async => OfflineStore(NativeDatabase.memory(), i),
      );
  Future<void>? submission, saving;
  @override
  Future<void> enqueue(
    String kind,
    Json payload, {
    String? resolves,
    String? reason,
  }) => submission = super.enqueue(
    kind,
    payload,
    resolves: resolves,
    reason: reason,
  );
  @override
  Future<void> saveNasPolicy(Json policy) =>
      saving = super.saveNasPolicy(policy);
}

class _TrackingNas extends NasStore {
  _TrackingNas(super.db, super.catalog);
  Future<Json>? quoted, reporting;
  @override
  Future<Json> proposal(String kind, Json payload, {String? id}) =>
      quoted = super.proposal(kind, payload, id: id);
  @override
  Future<Json> reports(String from, String to) =>
      reporting = super.reports(from, to);
}

Finder textField(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Future<void> show(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String label, String value) async {
  final finder = textField(label);
  await show(t, finder);
  await t.enterText(finder, value);
}

Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
  await t.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await t.runAsync(() async {
    final f = File('test-evidence/$name.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<void> _close(_Controller c) async {
  final db = c.store;
  c.store = null;
  await db?.close();
  c.dispose();
}

void main() {
  testWidgets(
    'account-free onboarding saves an explicit national accounting policy',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final c = _Controller();
      await t.pumpWidget(BuxgalterApp(c));
      await t.runAsync(c.restore);
      await t.pumpAndSettle();
      expect(find.text('Kirish'), findsNothing);
      await show(t, find.text('Milliy hisob va hisobotlar'));
      await t.tap(find.text('Milliy hisob va hisobotlar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Hisob siyosati'));
      await t.pumpAndSettle();
      await enter(t, 'Tashkilot nomi', 'Sinov MChJ');
      await show(t, find.text('Soliq rejimi'));
      await t.tap(
        find.ancestor(
          of: find.text('Soliq rejimi'),
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Aylanmadan olinadigan soliq').last);
      await t.pumpAndSettle();
      await show(t, find.text('QQS to‘lovchisi'));
      await t.tap(
        find.ancestor(
          of: find.text('QQS to‘lovchisi'),
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('QQSda ro‘yxatdan o‘tmagan').last);
      await t.pumpAndSettle();
      await enter(t, 'Hisob siyosatini tasdiqlovchi shaxs', 'Rahbar');
      await show(
        t,
        find.text('Korxona rejimi, stavkalar va sanalarni tekshirdim'),
      );
      await t.tap(
        find.text('Korxona rejimi, stavkalar va sanalarni tekshirdim'),
      );
      await t.pumpAndSettle();
      await show(t, find.text('Siyosatni tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Siyosatni tasdiqlash'));
        await c.saving;
      });
      await t.pumpAndSettle();
      expect(c.nasPolicies, hasLength(1));
      expect(c.nasPolicies.single['vat_registered'], isFalse);
      expect(c.nasPolicies.single['regime'], 'TURNOVER');
      expect(find.text('Milliy buxgalteriya hisobi'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(c));
    },
  );
  testWidgets(
    'opening cash preview posts a journal and narrow report tables render',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final c = _Controller();
      await t.pumpWidget(BuxgalterApp(c));
      await t.runAsync(c.restore);
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await c.saveNasPolicy(
          data.policy(year: '2026', vat: false, regime: 'TURNOVER'),
        );
        await c.createCatalog('branches', {'name': 'Filial'});
        await c.createCatalog('financial-accounts', {
          'name': 'Kassa',
          'branch_id': c.rows('branches').single['id'],
          'type': 'CASH',
          'gl_account': '5010',
        });
      });
      final tracking = _TrackingNas(c.store!, c.nas!.catalog);
      c.nas = tracking;
      await t.pumpWidget(MaterialApp(home: OperationForm(c, 'CASH_OPENING')));
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Kassa').last);
      await t.pumpAndSettle();
      await enter(t, 'Summa (UZS)', '100');
      await enter(t, 'Sabab', 'Ochilish hujjati');
      await enter(t, 'Asos hujjati raqami', 'OCH-1');
      await show(t, find.byType(NasAccountButton));
      await t.tap(find.byType(NasAccountButton));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '8330');
      await t.pumpAndSettle();
      await t.tap(find.textContaining('8330 ·').last);
      await t.pumpAndSettle();
      await show(t, find.text('Ko‘rib chiqish va tasdiqlash'));
      await t.runAsync(() async {
        await t.tap(find.text('Ko‘rib chiqish va tasdiqlash'));
        await tracking.quoted;
      });
      await t.pumpAndSettle();
      expect(find.text('Debet (UZS)'), findsOneWidget);
      expect(find.text('5010'), findsOneWidget);
      expect(find.text('8330'), findsOneWidget);
      await show(t, find.text('Ma’lumotlarni tekshirdim'));
      await t.tap(find.text('Ma’lumotlarni tekshirdim'));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(find.text('Tasdiqlash'));
        await c.submission;
      });
      await t.pumpAndSettle();
      expect(c.nasJournal, hasLength(1));
      expect(c.rows('accounts').single['current_balance'], '100.00');
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(home: NasReportPage(c)),
        ),
      );
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(find.text('Hisobotlarni hisoblash'));
        await tracking.reporting;
      });
      await t.pumpAndSettle();
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.textContaining('BHMS / 3567'), findsOneWidget);
      expect(t.takeException(), isNull);
      await capture(t, key, 'nas-balance-360');
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Pul oqimlari').last);
      await t.pumpAndSettle();
      expect(find.text('Kirim'), findsOneWidget);
      expect(find.text('Chiqim'), findsOneWidget);
      expect(t.takeException(), isNull);
      await capture(t, key, 'nas-cash-flow-360');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(c));
    },
  );
}
