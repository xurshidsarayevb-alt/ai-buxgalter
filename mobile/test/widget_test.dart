import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/main.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/store.dart';
import 'package:ai_buxgalter/ui/forms.dart';

import 'offline_test.dart' show MemoryVault;

class OfflineController extends AppController {
  OfflineController() : super(MemoryVault());
  @override
  Future<void> sync() async {}
}

Future<void> loadRealFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) {
    throw StateError('FLUTTER_ROOT is required for screenshot verification');
  }
  for (final entry in {
    'Roboto': 'Roboto-Regular.ttf',
    'MaterialIcons': 'MaterialIcons-Regular.otf',
  }.entries) {
    final file = File(
      '$root/bin/cache/artifacts/material_fonts/${entry.value}',
    );
    final loader = FontLoader(entry.key);
    loader.addFont(
      Future.value(ByteData.sublistView(await file.readAsBytes())),
    );
    await loader.load();
  }
}

void main() {
  setUpAll(loadRealFonts);
  testWidgets(
    'Uzbek and Russian login: password visibility, small display and screenshots',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = AppController(MemoryVault());
      addTearDown(c.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: BuxgalterApp(c)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kirish'), findsOneWidget);
      expect(find.text('Email yoki telefon'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField).last, 'Test-password-123');
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isTrue,
      );
      await tester.tap(find.byTooltip('Parolni ko‘rsatish'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse,
      );
      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('test-evidence');
          await dir.create(recursive: true);
          await File('${dir.path}/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.enterText(find.byType(TextField).last, '');
      await tester.pumpAndSettle();
      await capture('login-uz');
      await tester.tap(find.text('UZ'));
      await tester.pumpAndSettle();
      expect(find.text('Войти'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture('login-ru');
    },
  );
  testWidgets(
    'sale preview requires confirmation, persists command, conflict replacement keeps history and scope changes close forms',
    (tester) async {
      tester.view.physicalSize = const Size(420, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = OfflineController();
      const identity = Identity('https://api.example.test', 'user', 'company');
      final db = OfflineStore(NativeDatabase.memory(), identity);
      await tester.runAsync(db.initialize);
      c.store = db;
      c.deviceId = 'device';
      c.api = Api(
        identity.server,
        c.vault,
        session: {
          'access_token': 'access',
          'refresh_token': 'refresh',
          'user': {'id': 'user'},
          'verified_at': DateTime.now().toUtc().toIso8601String(),
        },
      );
      final resources = <String, List<Json>>{
        'company': [
          {
            'id': 'company',
            'name': 'Sinov savdo',
            'permissions': ['sales.create', 'sales.discount', 'inventory.read'],
          },
        ],
        'products': [
          {
            'id': 'product',
            'name': 'Choy',
            'sku': 'CH-1',
            'unit': 'dona',
            'sale_price': '20.00',
            'version': 3,
          },
        ],
        'warehouses': [
          {'id': 'warehouse', 'name': 'Asosiy ombor'},
        ],
        'customers': [
          {'id': 'customer', 'name': 'Ali'},
        ],
        'accounts': [
          {'id': 'account', 'name': 'Kassa', 'current_balance': '0.00'},
        ],
      };
      await tester.runAsync(() async {
        var i = 0;
        for (final entry in resources.entries) {
          await db.stagePage({
            'mode': 'SNAPSHOT',
            'resource': entry.key,
            'records': entry.value,
            'sequence': '1',
            'scope_hash': 'owner',
            'reset': i == 0,
            'complete': i == resources.length - 1,
            'checkpoint': 'checkpoint',
            'server_time': '2026-10-13T12:00:00Z',
          });
          i++;
        }
        await c.reload();
      });
      await tester.pumpWidget(BuxgalterApp(c));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi savdo'));
      await tester.pumpAndSettle();
      Future<void> choose(String label, String value) async {
        final dropdown = find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              w.decoration.labelText == label,
        );
        await tester.ensureVisible(dropdown);
        await tester.tap(dropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }

      await choose('Ombor', 'Asosiy ombor');
      await choose('Mijoz (qarzga savdoda majburiy)', 'Ali');
      await choose('Mahsulot', 'Choy');
      final review = find.text('Ko‘rib chiqish va tasdiqlash');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Jami: 20 UZS'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Tasdiqlash'),
            )
            .onPressed,
        isNull,
      );
      expect(await tester.runAsync(db.pending), isEmpty);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      final commands = (await tester.runAsync(db.pending))!;
      expect(commands, hasLength(1));
      expect(
        commands.single['payload']['items'][0]['expected_product_version'],
        3,
      );
      expect(commands.single['payload']['customer_id'], 'customer');
      await tester.runAsync(() async {
        await db.markSending(commands);
        await db.applyResults(commands, [
          {
            'client_operation_id': commands.single['client_operation_id'],
            'status': 'CONFLICT',
            'error_code': 'VERSION_CONFLICT',
          },
        ]);
        await c.reload();
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navbat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ko‘rib chiqish'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Tuzatish sababi'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Narx tekshirildi',
      );
      await tester.tap(find.text('OK'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      final all = (await tester.runAsync(db.outbox))!;
      expect(all, hasLength(2));
      expect(all.last['status'], 'RESOLVED');
      expect(all.last['resolution'], 'Narx tekshirildi');
      expect(all.first['id'], isNot(all.last['id']));
      await tester.tap(find.text('Bosh sahifa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi savdo'));
      await tester.pumpAndSettle();
      expect(find.byType(OperationForm), findsOneWidget);
      await tester.runAsync(() async {
        await db.purgeCache();
        await c.reload();
      });
      await tester.pumpAndSettle();
      expect(find.byType(OperationForm), findsNothing);
      expect(c.permissions, isEmpty);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    },
  );
}
