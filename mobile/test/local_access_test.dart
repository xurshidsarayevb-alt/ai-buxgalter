import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/store.dart';
import 'package:ai_buxgalter/main.dart';

class NoAccountVault implements TokenVault {
  @override
  Future<Json?> readSession() async => throw StateError('No account needed');
  @override
  Future<void> writeSession(Json? value) async =>
      throw StateError('No account needed');
}

class LocalController extends AppController {
  LocalController(StoreOpener opener)
    : super(NoAccountVault(), localOnly: true, storeOpener: opener);
  Future<void>? creation;
  @override
  Future<void> createCatalog(String type, Json data) =>
      creation = super.createCatalog(type, data);
}

Future<void> closeLocal(AppController c) async {
  final db = c.store;
  c.store = null;
  await db?.close();
  c.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'account-free encrypted workspace and posted BHMS commands survive restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('aib-local-');
      final file = File('${dir.path}/local.sqlite');
      final key = List.filled(32, '7c').join();
      Future<OfflineStore> open(Identity identity) async =>
          OfflineStore.encrypted(file, key, identity);
      final c = LocalController(open);
      await c.restore();
      expect(c.signedIn, isTrue);
      expect(c.api, isNull);
      expect(c.engine, isNull);
      expect(c.status, isEmpty);
      expect(c.online, isFalse);
      expect(c.permissions, contains('sales.create'));
      expect(c.store!.identity.server, 'local://device');
      await c.createCatalog('branches', {'name': 'Asosiy filial'});
      final branch = c.rows('branches').single['id'];
      await c.createCatalog('financial-accounts', {
        'name': 'Kassa',
        'branch_id': branch,
        'type': 'CASH',
      });
      await c.createCatalog('products', {
        'name': 'Choy',
        'sku': 'CH-1',
        'unit': 'dona',
        'sale_price': '12500.50',
      });
      final account = c.rows('accounts').single['id'];
      await c.saveNasPolicy({
        'effective_from': '2026-01-01',
        'books_start': '2026-01-01',
        'organization': 'Mening biznesim',
        'regime': 'TURNOVER',
        'vat_registered': false,
        'vat_rate': '12',
        'profit_rate': '15',
        'turnover_rate': '4',
        'reporting_class': 'SMALL',
        'inventory_method': 'AVECO',
        'tax_basis': 'Tekshirildi',
        'approved_by': 'Rahbar',
      });
      await c.enqueue('CASH_OPENING', {
        'account_id': account,
        'amount': '10000.25',
        'reason': 'Boshlang‘ich',
        'accounting': {
          'date': '2026-01-01',
          'document': 'OCH-1',
          'counter_account': '8330',
        },
      });
      await c.sync();
      expect(c.queue.single['status'], 'APPLIED');
      expect(c.queue.single['receipt']['local'], isTrue);
      expect(c.rows('accounts').single['current_balance'], '10000.25');
      expect(c.nasJournal, hasLength(1));
      final commandId = c.queue.single['id'];
      final deviceId = c.deviceId;
      await closeLocal(c);

      final reopened = LocalController(open);
      await reopened.restore();
      expect(reopened.signedIn, isTrue);
      expect(reopened.status, isEmpty);
      expect(reopened.rows('company'), hasLength(1));
      expect(reopened.rows('products').single['sale_price'], '12500.50');
      expect(reopened.rows('accounts').single['id'], account);
      expect(reopened.queue.single['id'], commandId);
      expect(reopened.queue.single['status'], 'APPLIED');
      expect(reopened.rows('accounts').single['current_balance'], '10000.25');
      expect(reopened.nasJournal, hasLength(1));
      expect(reopened.deviceId, deviceId);
      expect(reopened.api, isNull);
      await closeLocal(reopened);
      await dir.delete(recursive: true);
    },
  );

  testWidgets(
    'opens without login or server; existing pages and catalog remain usable',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = LocalController(
        (i) async => OfflineStore(NativeDatabase.memory(), i),
      );
      await tester.pumpWidget(BuxgalterApp(c));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.runAsync(c.restore);
      await tester.pumpAndSettle();
      expect(find.text('Biznesingiz nazoratda'), findsOneWidget);
      expect(find.text('Kirish'), findsNothing);
      expect(find.textContaining('Server manzili'), findsNothing);
      expect(find.text('Yangi savdo'), findsOneWidget);
      expect(find.text('Ombor amali'), findsOneWidget);
      await tester.tap(find.text('Ombor').last);
      await tester.pumpAndSettle();
      expect(find.text('Tasdiqlangan ombor qoldiqlari'), findsOneWidget);
      await tester.tap(find.text('Navbat').last);
      await tester.pumpAndSettle();
      expect(find.text('Navbat bo‘sh'), findsOneWidget);
      await tester.tap(find.text('Bosh sahifa').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ma’lumotnomalar'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Ma’lumotnomalar'));
      await tester.tap(find.text('Ma’lumotnomalar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filial').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Mening filialim');
      await tester.runAsync(() async {
        await tester.tap(find.text('Yaratish'));
        await c.creation;
      });
      await tester.pumpAndSettle();
      expect(c.rows('branches').single['name'], 'Mening filialim');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sozlamalar'));
      await tester.pumpAndSettle();
      expect(find.text('Mening biznesim'), findsOneWidget);
      expect(find.text('Chiqish'), findsNothing);
      expect(find.text('Qurilmalarni ko‘rish'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UZ'));
      await tester.pumpAndSettle();
      expect(find.text('Главная'), findsOneWidget);
      expect(find.text('Войти'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => closeLocal(c));
    },
  );
}
